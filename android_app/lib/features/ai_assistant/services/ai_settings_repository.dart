import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../services/data_sync/sync_protocol.dart';
import '../../../utils/app_paths.dart';
import '../../../utils/atomic_file_writer.dart';
import '../../../utils/datetime_formatter.dart';
import '../ai_rules.dart';
import 'ai_key_cipher.dart';
import 'ai_account_keys.dart';
import 'ai_responses.dart';

class AiProviderConfig {
  const AiProviderConfig({
    required this.baseUrl,
    required this.modelId,
    required this.hint,
    required this.statusLabel,
    required this.apiKey,
    this.others = const {},
    this.reasoningEffort,
  });

  /// 当前选用的服务商（由服务地址判断）。
  AiProvider get provider => aiProviderOf(baseUrl);

  /// 其他服务商已保存的配置（优先来自账号库；本机缓存仅作过渡）。
  final Map<AiProvider, AiSavedProvider> others;
  final String baseUrl;
  final String modelId;

  /// 当前设备的推理偏好；null 沿用服务商默认行为，不更改同步表结构。
  final String? reasoningEffort;
  final String? hint;
  final String statusLabel;
  final String? apiKey;
}

class AiSavedProvider {
  const AiSavedProvider({
    required this.baseUrl,
    required this.modelId,
    required this.hint,
    required this.apiKey,
    this.reasoningEffort,
  });

  final String baseUrl;
  final String modelId;
  final String? reasoningEffort;
  final String? hint;

  /// 解不开时为 null（需要重新输入）。
  final String? apiKey;
}

class AiSettingsRepository {
  AiSettingsRepository(this.cipher);

  final AiKeyCipher cipher;

  /// 各服务商在账号库中的独立槽位（复用 device_id 列，不改表结构）。
  /// 旧版单一账号槽 [aiAccountSettingsSlot] 仍可读，保存时迁到对应服务商槽。
  static String slotFor(AiProvider provider) => switch (provider) {
    AiProvider.deepseek => '00000000000000000000000000000001',
    AiProvider.minimax => '00000000000000000000000000000002',
    AiProvider.doubao => '00000000000000000000000000000003',
    AiProvider.custom => '00000000000000000000000000000004',
  };

  static AiProvider? providerOfSlot(String deviceId) {
    for (final provider in AiProvider.values) {
      if (slotFor(provider) == deviceId) return provider;
    }
    return null;
  }

  Future<AiKeyCipher> _accountCipher(PatientSyncSession session) async {
    final users = await session.cache.query(
      'users',
      columns: ['password'],
      where: 'id = ?',
      whereArgs: [session.actorUserId],
    );
    final verifier = users.isEmpty ? null : users.single['password'];
    if (verifier is! String) {
      throw AiKeyException('当前账号信息不可用，请重新登录。');
    }
    return AiAccountKeys.instance.cipherFor(
      session.databaseUuid,
      session.actorUserId,
      passwordVerifier: verifier,
    );
  }

  Future<AiProviderConfig?> load(PatientSyncSession session) async {
    final rows = await session.cache.query(
      'ai_provider_settings',
      where: 'account_user_id = ? AND database_uuid = ?',
      whereArgs: [session.actorUserId, session.databaseUuid],
      orderBy: 'updated_at DESC, id DESC',
    );
    final byProvider = <AiProvider, _DecodedRow>{};
    var statusLabel = '账号配置已解锁，同一账号同步后可用';
    var sawLocked = false;
    var sawLegacyLocked = false;

    for (final row in rows) {
      final decoded = await _decodeRow(session, row);
      if (decoded == null) {
        final version = row['encryption_version'];
        if (version == aiAccountEncryptionVersion) {
          sawLocked = true;
        } else {
          sawLegacyLocked = true;
        }
        continue;
      }
      if (decoded.apiKey != null &&
          row['encryption_version'] == aiEncryptionVersion) {
        try {
          statusLabel = await save(
            session: session,
            apiKey: decoded.apiKey!,
            baseUrl: decoded.baseUrl,
            modelId: decoded.modelId,
          );
          final slotRows = await session.cache.query(
            'ai_provider_settings',
            where: 'account_user_id = ? AND device_id = ?',
            whereArgs: [session.actorUserId, slotFor(decoded.provider)],
          );
          final refreshed = await _decodeRow(
            session,
            slotRows.isEmpty ? row : slotRows.first,
          );
          if (refreshed != null) {
            byProvider[refreshed.provider] = refreshed;
          } else {
            byProvider[decoded.provider] = decoded;
          }
          continue;
        } on AiKeyException {
          statusLabel = '旧配置本机可用，请重新登录后转换为账号配置';
        }
      }
      final existing = byProvider[decoded.provider];
      if (existing == null ||
          decoded.updatedAt.compareTo(existing.updatedAt) > 0) {
        byProvider[decoded.provider] = decoded;
      }
    }

    final locals = await _loadOthers(session);
    for (final entry in locals.entries) {
      byProvider.putIfAbsent(
        entry.key,
        () => _DecodedRow(
          provider: entry.key,
          baseUrl:
              entry.value.baseUrl.isEmpty
                  ? aiPresetOf(entry.key).baseUrl
                  : entry.value.baseUrl,
          modelId:
              entry.value.modelId.isEmpty
                  ? aiPresetOf(entry.key).modelId
                  : entry.value.modelId,
          hint: entry.value.hint,
          apiKey: entry.value.apiKey,
          updatedAt: '1970-01-01 00:00:00',
          rowId: null,
          deviceId: slotFor(entry.key),
        ),
      );
    }

    await _promoteLocalsMissingInDb(session, byProvider, locals);

    if (byProvider.isEmpty) {
      if (sawLocked) {
        return const AiProviderConfig(
          baseUrl: aiDefaultBaseUrl,
          modelId: aiDefaultModel,
          hint: null,
          statusLabel: '账号配置未解锁，请重新登录；若登录密码被重置，请重新配置 API Key',
          apiKey: null,
        );
      }
      if (sawLegacyLocked) {
        return const AiProviderConfig(
          baseUrl: aiDefaultBaseUrl,
          modelId: aiDefaultModel,
          hint: null,
          statusLabel: '旧配置需在原设备打开 AI 助手后同步转换，或重新输入 API Key',
          apiKey: null,
        );
      }
      return null;
    }

    if (sawLocked && byProvider.values.every((row) => row.apiKey == null)) {
      statusLabel = '账号配置未解锁，请重新登录；若登录密码被重置，请重新配置 API Key';
    } else if (sawLegacyLocked &&
        byProvider.values.every((row) => row.apiKey == null)) {
      statusLabel = '旧配置需在原设备打开 AI 助手后同步转换，或重新输入 API Key';
    }

    final active = byProvider.values.reduce(
      (a, b) => a.updatedAt.compareTo(b.updatedAt) >= 0 ? a : b,
    );
    String? localEffort(_DecodedRow row) {
      final local = locals[row.provider];
      return local?.baseUrl == row.baseUrl && local?.modelId == row.modelId
          ? local?.reasoningEffort
          : null;
    }

    final others = <AiProvider, AiSavedProvider>{};
    for (final entry in byProvider.entries) {
      if (entry.key == active.provider) continue;
      others[entry.key] = AiSavedProvider(
        baseUrl: entry.value.baseUrl,
        modelId: entry.value.modelId,
        hint: entry.value.hint,
        apiKey: entry.value.apiKey,
        reasoningEffort: localEffort(entry.value),
      );
    }
    return AiProviderConfig(
      baseUrl: active.baseUrl,
      modelId: active.modelId,
      hint: active.hint,
      statusLabel: statusLabel,
      apiKey: active.apiKey,
      others: others,
      reasoningEffort: localEffort(active),
    );
  }

  Future<_DecodedRow?> _decodeRow(
    PatientSyncSession session,
    Map<String, Object?> row,
  ) async {
    final ciphertext = row['key_ciphertext'];
    final nonce = row['key_nonce'];
    if (ciphertext is! String || nonce is! String) return null;
    final baseUrl = row['base_url']?.toString() ?? aiDefaultBaseUrl;
    final deviceId = row['device_id']?.toString() ?? '';
    final provider = providerOfSlot(deviceId) ?? aiProviderOf(baseUrl);
    String? apiKey;
    try {
      final version = row['encryption_version'];
      final AiKeyCipher reader = switch (version) {
        aiAccountEncryptionVersion => await _accountCipher(session),
        aiEncryptionVersion when deviceId == session.deviceId => cipher,
        _ => throw AiKeyException('当前设备无法解密这份旧配置'),
      };
      apiKey = await reader.open(
        AiKeySeal(ciphertext: ciphertext, nonce: nonce, hint: null),
      );
    } on AiKeyException {
      apiKey = null;
    }
    return _DecodedRow(
      provider: provider,
      baseUrl: baseUrl,
      modelId: row['model_id']?.toString() ?? aiDefaultModel,
      hint: row['key_hint']?.toString(),
      apiKey: apiKey,
      updatedAt: row['updated_at']?.toString() ?? '',
      rowId: row['id'] is int ? row['id'] as int : null,
      deviceId: deviceId.isEmpty ? slotFor(provider) : deviceId,
    );
  }

  /// 本机曾保存、库里还没有的服务商：晋升到账号库，便于多设备同步。
  /// updated_at 用较早时间，避免抢占当前选用的服务商。
  Future<void> _promoteLocalsMissingInDb(
    PatientSyncSession session,
    Map<AiProvider, _DecodedRow> byProvider,
    Map<AiProvider, AiSavedProvider> locals,
  ) async {
    for (final entry in locals.entries) {
      final key = entry.value.apiKey?.trim();
      if (key == null || key.isEmpty) continue;
      final existing = await _findRow(session, entry.key);
      if (existing != null) continue;
      try {
        await save(
          session: session,
          apiKey: key,
          baseUrl:
              entry.value.baseUrl.isEmpty
                  ? aiPresetOf(entry.key).baseUrl
                  : entry.value.baseUrl,
          modelId:
              entry.value.modelId.isEmpty
                  ? aiPresetOf(entry.key).modelId
                  : entry.value.modelId,
          touchActive: false,
          reasoningEffort: entry.value.reasoningEffort,
        );
        final row = await _findRow(session, entry.key);
        final decoded = row == null ? null : await _decodeRow(session, row);
        if (decoded != null) {
          byProvider[entry.key] = decoded;
        }
      } on AiKeyException {
        // 账号未解锁时保留本机缓存，下次登录再晋升。
      } catch (_) {
        // 晋升失败不阻断读取；本机缓存仍可用。
      }
    }
  }

  Future<Map<String, Object?>?> _findRow(
    PatientSyncSession session,
    AiProvider provider,
  ) async {
    final slot = slotFor(provider);
    final bySlot = await session.cache.query(
      'ai_provider_settings',
      where: 'account_user_id = ? AND device_id = ?',
      whereArgs: [session.actorUserId, slot],
      orderBy: 'updated_at DESC, id DESC',
      limit: 1,
    );
    if (bySlot.isNotEmpty) return bySlot.single;
    final legacy = await session.cache.query(
      'ai_provider_settings',
      where: 'account_user_id = ? AND device_id = ?',
      whereArgs: [session.actorUserId, aiAccountSettingsSlot],
      orderBy: 'updated_at DESC, id DESC',
      limit: 1,
    );
    if (legacy.isEmpty) return null;
    final row = legacy.single;
    final name = row['provider_name']?.toString();
    final url = row['base_url']?.toString() ?? '';
    final matches = name == provider.name || aiProviderOf(url) == provider;
    return matches ? row : null;
  }

  /// 本机的各服务商 Key 缓存（过渡；库中按服务商分槽后多设备可读）。
  Future<File> _othersFile(PatientSyncSession session) async {
    final app = await AppPaths.appDataPath;
    final file = File(
      path.join(
        app,
        'ai_assistant',
        'settings',
        '${session.actorUserId}',
        '${session.deviceId}.providers.json',
      ),
    );
    await file.parent.create(recursive: true);
    return file;
  }

  Future<Map<String, Object?>> _readOthers(PatientSyncSession session) async {
    final file = await _othersFile(session);
    if (!await file.exists()) return {};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } on FormatException {
      return {};
    }
    return {};
  }

  Future<Map<AiProvider, AiSavedProvider>> _loadOthers(
    PatientSyncSession session,
  ) async {
    final raw = await _readOthers(session);
    final out = <AiProvider, AiSavedProvider>{};
    for (final provider in AiProvider.values) {
      final entry = raw[provider.name];
      if (entry is! Map) continue;
      String? key;
      final ciphertext = entry['ciphertext'];
      final nonce = entry['nonce'];
      if (ciphertext is String && nonce is String) {
        try {
          key = await cipher.open(
            AiKeySeal(ciphertext: ciphertext, nonce: nonce, hint: null),
          );
        } on AiKeyException {
          key = null;
        }
      }
      out[provider] = AiSavedProvider(
        baseUrl: entry['baseUrl']?.toString() ?? '',
        modelId: entry['modelId']?.toString() ?? '',
        hint: entry['hint']?.toString(),
        apiKey: key,
        reasoningEffort:
            entry['reasoningDatabaseUuid'] == session.databaseUuid &&
                    entry['reasoningEffort'] is String &&
                    aiReasoningEffortsFor(
                      provider,
                    ).contains(entry['reasoningEffort'])
                ? entry['reasoningEffort'] as String
                : null,
      );
    }
    return out;
  }

  Future<void> _rememberLocally(
    PatientSyncSession session, {
    required String baseUrl,
    required String modelId,
    required AiKeySeal seal,
    String? reasoningEffort,
  }) async {
    final raw = await _readOthers(session);
    raw[aiProviderOf(baseUrl).name] = {
      'baseUrl': baseUrl,
      'modelId': modelId,
      'hint': seal.hint,
      'ciphertext': seal.ciphertext,
      'nonce': seal.nonce,
      'reasoningEffort': reasoningEffort,
      'reasoningDatabaseUuid': session.databaseUuid,
    };
    await AtomicFileWriter.write(await _othersFile(session), jsonEncode(raw));
  }

  Future<void> _forgetLocally(
    PatientSyncSession session,
    AiProvider provider,
  ) async {
    final raw = await _readOthers(session);
    if (raw.remove(provider.name) == null) return;
    await AtomicFileWriter.write(await _othersFile(session), jsonEncode(raw));
  }

  Future<String> save({
    required PatientSyncSession session,
    required String apiKey,
    String? baseUrl,
    String? modelId,
    bool touchActive = true,
    String? reasoningEffort,
  }) async {
    final seal = await (await _accountCipher(session)).seal(apiKey.trim());
    final now = DateTimeFormatter.toDbString(DateTime.now());
    final url =
        (baseUrl == null || baseUrl.trim().isEmpty)
            ? aiDefaultBaseUrl
            : baseUrl.trim();
    final model =
        (modelId == null || modelId.trim().isEmpty)
            ? aiDefaultModel
            : modelId.trim();
    final provider = aiProviderOf(url);
    validateAiReasoningEffort(provider, reasoningEffort);
    final slot = slotFor(provider);
    var updatedAt = touchActive ? now : '2020-01-01 00:00:00';
    if (touchActive) {
      final siblings = await session.cache.query(
        'ai_provider_settings',
        columns: ['updated_at', 'device_id', 'id'],
        where: 'account_user_id = ? AND database_uuid = ?',
        whereArgs: [session.actorUserId, session.databaseUuid],
      );
      for (final row in siblings) {
        if (row['device_id'] == slot) continue;
        final ts = row['updated_at']?.toString() ?? '';
        if (ts.compareTo(updatedAt) >= 0) {
          updatedAt = DateTimeFormatter.toDbString(
            DateTimeFormatter.fromDbString(ts).add(const Duration(seconds: 1)),
          );
        }
      }
    }
    await _rememberLocally(
      session,
      baseUrl: url,
      modelId: model,
      seal: await cipher.seal(apiKey.trim()),
      reasoningEffort: reasoningEffort,
    );
    final existing = await _findRow(session, provider);
    final fields = <String, Object?>{
      'account_user_id': session.actorUserId,
      'device_id': slot,
      'database_uuid': session.databaseUuid,
      'provider_name': providerNameFor(url),
      'base_url': url,
      'model_id': model,
      'key_ciphertext': seal.ciphertext,
      'key_nonce': seal.nonce,
      'encryption_version': aiAccountEncryptionVersion,
      'key_hint': seal.hint,
      'updated_at': updatedAt,
    };
    if (existing == null) {
      fields['created_at'] = now;
    }
    final primary = await _primaryReady(session);
    if (primary == false) return '本地已保存，主库尚未建表';
    final operationId = await _operationId(session, provider);
    final capture = SavedOperationCapture();
    final localId = existing == null ? null : existing['id'] as int?;
    final versions =
        localId == null
            ? const <Map<String, Object?>>[]
            : await session.cache.query(
              'app_local_row_state',
              where: 'table_name = ? AND record_id = ? AND is_deleted = 0',
              whereArgs: ['ai_provider_settings', localId],
            );
    // 建表前保存的配置只是本机草稿，自增 ID 不代表主库已有记录。
    final id = versions.isEmpty ? null : localId;
    if (id == null) {
      fields['created_at'] = existing == null ? now : existing['created_at'];
    }
    try {
      await session.saveAggregate(
        requireOnline: true,
        type: CommandType.aiProviderSettingsSave,
        id: id,
        fields: replicaFields(session, 'ai_provider_settings', fields),
        operationId: operationId,
        capture: capture,
      );
    } on SyncProtocolException catch (error) {
      if (error.code == 'uncertain') return '结果待核实';
      return '主库保存失败（${error.code}），本地 Key 已保留';
    }
    final outcome = await _receiptOutcome(session.cache, operationId);
    final label = describeSyncResult(
      status: capture.status,
      offline: session.offline,
      receiptOutcome: outcome,
      localApplied: capture.localApplied,
    );
    if (label == '主库已确认' || label == '写入失败') {
      await _clearOperation(session, provider);
    }
    return label == '写入失败' ? '本地已保存，主库保存失败' : label;
  }

  /// 只清除当前服务商的 Key，不影响其他服务商。
  Future<String> clear({
    required PatientSyncSession session,
    required AiProvider provider,
  }) async {
    await _forgetLocally(session, provider);
    final existing = await _findRow(session, provider);
    if (existing == null) return '已清除';
    final localId = existing['id'];
    if (localId is! int) {
      await session.cache.delete(
        'ai_provider_settings',
        where: 'id = ?',
        whereArgs: [existing['id']],
      );
      return '已清除';
    }
    final versions = await session.cache.query(
      'app_local_row_state',
      where: 'table_name = ? AND record_id = ? AND is_deleted = 0',
      whereArgs: ['ai_provider_settings', localId],
    );
    if (versions.isEmpty) {
      await session.cache.delete(
        'ai_provider_settings',
        where: 'id = ?',
        whereArgs: [localId],
      );
      return '已清除';
    }
    final primary = await _primaryReady(session);
    if (primary == false) {
      return '本机 Key 缓存已清除，主库记录尚未清除（主库缺表）';
    }
    final operationId = await _operationId(session, provider);
    final capture = SavedOperationCapture();
    try {
      await session.saveAggregate(
        requireOnline: true,
        type: CommandType.aiProviderSettingsSave,
        id: localId,
        fields: const {},
        mutation: MutationKind.delete,
        operationId: operationId,
        capture: capture,
      );
    } on SyncProtocolException catch (error) {
      if (error.code == 'uncertain') return '清除结果待核实';
      return '主库清除失败（${error.code}），本地已去掉';
    }
    final outcome = await _receiptOutcome(session.cache, operationId);
    final label = describeSyncResult(
      status: capture.status,
      offline: session.offline,
      receiptOutcome: outcome,
      localApplied: capture.localApplied,
    );
    if (label == '主库已确认' || label == '写入失败') {
      await _clearOperation(session, provider);
    }
    return label == '主库已确认' ? '已清除' : '清除结果待核实，本机 Key 缓存已清除';
  }

  Future<bool?> _primaryReady(PatientSyncSession session) async {
    if (session.offline) return null;
    try {
      await session.store.readCommitted(
        (tx) => tx.listRows('ai_provider_settings'),
      );
      return true;
    } catch (error) {
      if (isMissingTableError(error, 'ai_provider_settings')) return false;
      return null;
    }
  }

  /// 与用户密码一起提交，保证重试、冲突或失败时不会只更新一半。
  Future<List<AggregateChildInput>> reencryptForPassword(
    PatientSyncSession session,
    AiKeyCipher nextCipher,
  ) async {
    final rows = await session.cache.query(
      'ai_provider_settings',
      where: 'account_user_id = ? AND database_uuid = ?',
      whereArgs: [session.actorUserId, session.databaseUuid],
    );
    final children = <AggregateChildInput>[];
    for (final row in rows) {
      final version = row['encryption_version'];
      if (version != aiAccountEncryptionVersion) continue;
      final ciphertext = row['key_ciphertext'];
      final nonce = row['key_nonce'];
      final id = row['id'];
      if (ciphertext is! String || nonce is! String || id is! int) {
        throw AiKeyException('AI 配置数据不完整，密码尚未修改。');
      }
      final value = await (await _accountCipher(
        session,
      )).open(AiKeySeal(ciphertext: ciphertext, nonce: nonce, hint: null));
      final next = await nextCipher.seal(value);
      children.add(
        AggregateChildInput(
          table: 'ai_provider_settings',
          id: id,
          mutation: MutationKind.update,
          fields: {
            'key_ciphertext': next.ciphertext,
            'key_nonce': next.nonce,
            'updated_at': DateTimeFormatter.nowDbString(),
          },
        ),
      );
    }
    return children;
  }

  Future<String> _operationId(
    PatientSyncSession session,
    AiProvider provider,
  ) async {
    final file = await _operationFile(session, provider);
    if (await file.exists()) {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map && decoded['operationId'] is String) {
        final stored = decoded['operationId'] as String;
        final previous = await session.findSavedOperation(stored);
        if (previous == null) return stored;
        if (previous.status == 'rejected' && previous.localApplied == 0) {
          await session.releaseRejectedUnapplied(stored);
          return stored;
        }
        if (previous.status == 'pending' ||
            previous.status == 'sending' ||
            previous.status == 'prepared') {
          return stored;
        }
      }
    }
    final created = newSyncHexId();
    await AtomicFileWriter.write(file, jsonEncode({'operationId': created}));
    return created;
  }

  Future<void> _clearOperation(
    PatientSyncSession session,
    AiProvider provider,
  ) async {
    final file = await _operationFile(session, provider);
    if (await file.exists()) await file.delete();
  }

  Future<File> _operationFile(
    PatientSyncSession session,
    AiProvider provider,
  ) async {
    final app = await AppPaths.appDataPath;
    final file = File(
      path.join(
        app,
        'ai_assistant',
        'settings',
        '${session.actorUserId}',
        '${session.deviceId}.${provider.name}.json',
      ),
    );
    await file.parent.create(recursive: true);
    return file;
  }

  Future<String?> _receiptOutcome(Database database, String operationId) async {
    final rows = await database.query(
      'app_local_outbox',
      columns: ['receipt_json'],
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    if (rows.isEmpty) return null;
    final raw = rows.single['receipt_json'];
    if (raw is! String || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final outcome = decoded['outcome'];
    return outcome is String ? outcome : null;
  }
}

class _DecodedRow {
  const _DecodedRow({
    required this.provider,
    required this.baseUrl,
    required this.modelId,
    required this.hint,
    required this.apiKey,
    required this.updatedAt,
    required this.rowId,
    required this.deviceId,
  });

  final AiProvider provider;
  final String baseUrl;
  final String modelId;
  final String? hint;
  final String? apiKey;
  final String updatedAt;
  final int? rowId;
  final String deviceId;
}
