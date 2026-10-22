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
  });

  /// 当前选用的服务商（由服务地址判断）。
  AiProvider get provider => aiProviderOf(baseUrl);

  /// 其他服务商在本机保存过的配置（Key 加密后只存在这台设备，不进数据库）。
  final Map<AiProvider, AiSavedProvider> others;
  final String baseUrl;
  final String modelId;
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
  });

  final String baseUrl;
  final String modelId;
  final String? hint;

  /// 本机解不开时为 null（需要重新输入）。
  final String? apiKey;
}

class AiSettingsRepository {
  AiSettingsRepository(this.cipher);

  final AiKeyCipher cipher;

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
      orderBy: 'encryption_version DESC, updated_at DESC, id DESC',
    );
    if (rows.isEmpty) return null;
    final row = rows.firstWhere(
      (row) => row['encryption_version'] == aiAccountEncryptionVersion,
      orElse:
          () => rows.firstWhere(
            (row) => row['device_id'] == session.deviceId,
            orElse: () => rows.first,
          ),
    );
    final ciphertext = row['key_ciphertext'];
    final nonce = row['key_nonce'];
    if (ciphertext is! String || nonce is! String) return null;
    String? apiKey;
    var label = '旧配置需在原设备打开 AI 助手后同步转换，或重新输入 API Key';
    try {
      final version = row['encryption_version'];
      final reader = switch (version) {
        aiAccountEncryptionVersion => await _accountCipher(session),
        aiEncryptionVersion when row['device_id'] == session.deviceId => cipher,
        _ => throw AiKeyException('当前设备无法解密这份旧配置'),
      };
      apiKey = await reader.open(
        AiKeySeal(ciphertext: ciphertext, nonce: nonce, hint: null),
      );
      label = '账号配置已解锁，同一账号同步后可用';
    } on AiKeyException {
      if (row['encryption_version'] == aiAccountEncryptionVersion) {
        label = '账号配置未解锁，请重新登录；若登录密码被重置，请重新配置 API Key';
      }
      apiKey = null;
    }
    final baseUrl = row['base_url']?.toString() ?? aiDefaultBaseUrl;
    if (apiKey != null && row['encryption_version'] == aiEncryptionVersion) {
      try {
        label = await save(
          session: session,
          apiKey: apiKey,
          baseUrl: baseUrl,
          modelId: row['model_id']?.toString(),
        );
      } on AiKeyException {
        label = '旧配置本机可用，请重新登录后转换为账号配置';
      }
    }
    final others = await _loadOthers(session);
    others.remove(aiProviderOf(baseUrl));
    return AiProviderConfig(
      baseUrl: baseUrl,
      modelId: row['model_id']?.toString() ?? aiDefaultModel,
      hint: row['key_hint']?.toString(),
      statusLabel: label,
      apiKey: apiKey,
      others: others,
    );
  }

  /// 本机的各服务商 Key 缓存：{provider: {baseUrl, modelId, hint, ciphertext, nonce}}。
  /// 只在这台设备，切换回来不用重输；数据库里仍只有当前选用的那一条。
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
      );
    }
    return out;
  }

  Future<void> _rememberLocally(
    PatientSyncSession session, {
    required String baseUrl,
    required String modelId,
    required AiKeySeal seal,
  }) async {
    final raw = await _readOthers(session);
    raw[aiProviderOf(baseUrl).name] = {
      'baseUrl': baseUrl,
      'modelId': modelId,
      'hint': seal.hint,
      'ciphertext': seal.ciphertext,
      'nonce': seal.nonce,
    };
    await AtomicFileWriter.write(await _othersFile(session), jsonEncode(raw));
  }

  Future<String> save({
    required PatientSyncSession session,
    required String apiKey,
    String? baseUrl,
    String? modelId,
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
    await _rememberLocally(
      session,
      baseUrl: url,
      modelId: model,
      seal: await cipher.seal(apiKey.trim()),
    );
    final existing = await session.cache.query(
      'ai_provider_settings',
      where: 'account_user_id = ? AND device_id = ?',
      whereArgs: [session.actorUserId, aiAccountSettingsSlot],
    );
    final fields = <String, Object?>{
      'account_user_id': session.actorUserId,
      'device_id': aiAccountSettingsSlot,
      'database_uuid': session.databaseUuid,
      'provider_name': providerNameFor(url),
      'base_url': url,
      'model_id': model,
      'key_ciphertext': seal.ciphertext,
      'key_nonce': seal.nonce,
      'encryption_version': aiAccountEncryptionVersion,
      'key_hint': seal.hint,
      'updated_at': now,
    };
    if (existing.isEmpty) {
      fields['created_at'] = now;
      await session.cache.insert('ai_provider_settings', fields);
    } else {
      await session.cache.update(
        'ai_provider_settings',
        fields,
        where: 'account_user_id = ? AND device_id = ?',
        whereArgs: [session.actorUserId, aiAccountSettingsSlot],
      );
    }
    final primary = await _primaryReady(session);
    if (primary == false) return '本地已保存，主库尚未建表';
    final operationId = await _operationId(session);
    final capture = SavedOperationCapture();
    final localId = existing.isEmpty ? null : existing.single['id'] as int?;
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
      fields['created_at'] =
          existing.isEmpty ? now : existing.single['created_at'];
    }
    try {
      await session.saveAggregate(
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
      await _clearOperation(session);
    }
    return label == '写入失败' ? '本地已保存，主库保存失败' : label;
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

  Future<String> _operationId(PatientSyncSession session) async {
    final file = await _operationFile(session);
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

  Future<void> _clearOperation(PatientSyncSession session) async {
    final file = await _operationFile(session);
    if (await file.exists()) await file.delete();
  }

  Future<File> _operationFile(PatientSyncSession session) async {
    final app = await AppPaths.appDataPath;
    final file = File(
      path.join(
        app,
        'ai_assistant',
        'settings',
        '${session.actorUserId}',
        '${session.deviceId}.json',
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
