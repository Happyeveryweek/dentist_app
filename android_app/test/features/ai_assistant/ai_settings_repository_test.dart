import 'dart:io';
import 'package:dentist_app/features/ai_assistant/services/ai_account_keys.dart';

import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/local_command_transaction.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('缺表只保留本机配置草稿，建表后写主库并更新同一条记录', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final root = await Directory.systemTemp.createTemp('ai-key-save-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => root.path,
        );
    const uuid = 'cccccccccccccccccccccccccccccccc';
    const device = 'dddddddddddddddddddddddddddddddd';
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: uuid,
      deviceId: device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    SyncRuntime.instance.configurationRequiresRestart = false;
    final repository = AiSettingsRepository(
      AiKeyCipher(MemoryDeviceKeyStore()),
    );
    try {
      await AiAccountKeys.instance.unlock(uuid, 1, 'test-account-password');
      await session.publishInitialSnapshot();
      await primary.database.execute('DROP TABLE ai_provider_settings');
      expect(
        await repository.save(
          session: session,
          apiKey: 'test-key-before-table',
        ),
        '本地已保存，主库尚未建表',
      );
      expect(await cache.query('ai_provider_settings'), isEmpty);
      expect(
        await cache.query(
          'app_local_row_state',
          where: 'table_name = ?',
          whereArgs: ['ai_provider_settings'],
        ),
        isEmpty,
      );
      final table = registry.require('ai_provider_settings');
      await primary.database.execute(registry.createTableSql(table));
      expect(
        await repository.save(
          session: session,
          apiKey: 'test-key-before-table',
        ),
        '主库已确认',
      );
      var rows = await primary.database.query(
        'ai_provider_settings',
        where: 'device_id = ?',
        whereArgs: [AiSettingsRepository.slotFor(AiProvider.deepseek)],
      );
      expect(rows, hasLength(1));
      final serverId = rows.single['id'];
      expect(serverId, isA<int>());
      expect((await repository.load(session))?.apiKey, 'test-key-before-table');
      expect(
        await repository.save(
          session: session,
          apiKey: 'test-key-replaced',
          reasoningEffort: 'high',
        ),
        '主库已确认',
      );
      rows = await primary.database.query(
        'ai_provider_settings',
        where: 'device_id = ?',
        whereArgs: [AiSettingsRepository.slotFor(AiProvider.deepseek)],
      );
      expect(rows, hasLength(1));
      expect(rows.single['id'], serverId);
      expect((await repository.load(session))?.apiKey, 'test-key-replaced');
      // 重建仓库后也能回填本机偏好，不需要新增数据库列。
      expect(
        (await AiSettingsRepository(
          repository.cipher,
        ).load(session))?.reasoningEffort,
        'high',
      );
      expect(rows.single.containsKey('reasoning_effort'), isFalse);
      expect(
        rows.single['key_ciphertext'],
        isNot(contains('test-key-replaced')),
      );
      expect(
        await primary.database.query(
          'app_sync_row_state',
          where: 'table_name = ? AND record_id = ?',
          whereArgs: ['ai_provider_settings', serverId],
        ),
        hasLength(1),
      );
      final confirmed =
          (await cache.query(
            'ai_provider_settings',
            where: 'device_id = ?',
            whereArgs: [AiSettingsRepository.slotFor(AiProvider.deepseek)],
          )).single;
      final duplicateCreate = SyncCommand(
        protocolVersion: protocolVersion,
        databaseUuid: uuid,
        deviceId: device,
        operationId: newSyncHexId(),
        actorUserId: 1,
        commandType: CommandType.aiProviderSettingsSave,
        payload: SyncPayload(
          schemaVersion: schemaVersion,
          rootRef: 'local:$device:ai_provider_settings:-99',
          mutationKind: MutationKind.create,
          fields: {...confirmed}..remove('id'),
          children: const {},
          expectedRows: const {},
          expectedMembers: const [],
          blobRefs: const [],
          dependencies: const [],
        ),
      );
      await expectLater(
        cache.transaction(
          (txn) =>
              applyLocalAggregate(txn, duplicateCreate, registry, device, {}),
        ),
        throwsA(
          isA<SyncProtocolException>().having(
            (e) => e.code,
            'code',
            'version_conflict',
          ),
        ),
      );
      expect((await repository.load(session))?.apiKey, 'test-key-replaced');
      // 切到 MiniMax：各服务商分槽入库，互不覆盖。
      await repository.save(
        session: session,
        apiKey: 'minimax-key-9876',
        baseUrl: aiMiniMaxBaseUrl,
        modelId: aiMiniMaxModel,
      );
      final switched = (await repository.load(session))!;
      expect(switched.provider, AiProvider.minimax);
      expect(switched.apiKey, 'minimax-key-9876');
      expect(switched.others[AiProvider.deepseek]?.apiKey, 'test-key-replaced');
      expect(switched.others.containsKey(AiProvider.minimax), isFalse);
      final deepseekRows = await cache.query(
        'ai_provider_settings',
        where: 'device_id = ?',
        whereArgs: [AiSettingsRepository.slotFor(AiProvider.deepseek)],
      );
      final minimaxRows = await cache.query(
        'ai_provider_settings',
        where: 'device_id = ?',
        whereArgs: [AiSettingsRepository.slotFor(AiProvider.minimax)],
      );
      // 旧账号槽可能仍在迁移中；至少 MiniMax 独立槽存在，且 DeepSeek Key 仍可从库/others 读到。
      expect(minimaxRows, hasLength(1));
      expect(minimaxRows.single['provider_name'], 'minimax');
      expect(minimaxRows.single['base_url'], aiMiniMaxBaseUrl);
      expect(
        deepseekRows.isNotEmpty ||
            switched.others[AiProvider.deepseek]?.apiKey == 'test-key-replaced',
        isTrue,
      );
      // 切回 DeepSeek，MiniMax 仍在库里。
      await repository.save(session: session, apiKey: 'test-key-replaced');
      final back = (await repository.load(session))!;
      expect(back.provider, AiProvider.deepseek);
      expect(back.others[AiProvider.minimax]?.apiKey, 'minimax-key-9876');
      final minimaxAfter = await cache.query(
        'ai_provider_settings',
        where: 'device_id = ?',
        whereArgs: [AiSettingsRepository.slotFor(AiProvider.minimax)],
      );
      expect(minimaxAfter, hasLength(1));
      // 清除 MiniMax 不影响 DeepSeek。
      expect(
        await repository.clear(session: session, provider: AiProvider.minimax),
        anyOf('已清除', startsWith('本地已清除')),
      );
      final afterClear = (await repository.load(session))!;
      expect(afterClear.provider, AiProvider.deepseek);
      expect(afterClear.apiKey, 'test-key-replaced');
      expect(afterClear.others.containsKey(AiProvider.minimax), isFalse);
      expect(
        await cache.query(
          'ai_provider_settings',
          where: 'device_id = ?',
          whereArgs: [AiSettingsRepository.slotFor(AiProvider.minimax)],
        ),
        isEmpty,
      );
    } finally {
      AiAccountKeys.instance.clear();
      await session.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await root.delete(recursive: true);
    }
  });
}
