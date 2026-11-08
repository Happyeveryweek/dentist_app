import 'dart:io';

import 'package:dentist_app/features/ai_assistant/services/ai_account_keys.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _uuid = 'cccccccccccccccccccccccccccccccc';
const _device = 'dddddddddddddddddddddddddddddddd';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late SqlitePrimaryStore primary;
  late PatientSyncSession session;
  late AiKeyCipher legacy;
  late AiSettingsRepository repository;
  final keys = AiAccountKeys.instance;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = await Directory.systemTemp.createTemp('ai-account-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => root.path,
        );
    primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: _uuid,
    );
    await primary.ensureActor(1);
    final registry = SyncTableRegistry.instance;
    session = PatientSyncSession(
      store: primary,
      cache: await ReplicaDatabaseFactory(
        registry,
      ).createEmpty('${root.path}/a.sqlite'),
      databaseUuid: _uuid,
      deviceId: _device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    SyncRuntime.instance.configurationRequiresRestart = false;
    await session.publishInitialSnapshot();
    legacy = AiKeyCipher(MemoryDeviceKeyStore());
    repository = AiSettingsRepository(legacy);
    await keys.unlock(_uuid, 1, 'account-password');
  });
  tearDown(() async {
    keys.clear();
    await session.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await root.delete(recursive: true);
  });

  test('第二台设备使用独立副本和设备密钥，登录并同步后可直接使用且更新同一配置', () async {
    final derived = await keys.cipherFor(_uuid, 1).store.read();
    expect(
      derived?.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      'cd94b557d9f50469a25835edb1dea9bbab471795be2e9466a1d7dcbfba38630b',
    );
    expect(
      await repository.save(session: session, apiKey: 'fake-provider-key'),
      '主库已确认',
    );
    final registry = SyncTableRegistry.instance;
    final other = PatientSyncSession(
      store: primary,
      cache: await ReplicaDatabaseFactory(
        registry,
      ).createEmpty('${root.path}/b.sqlite'),
      databaseUuid: _uuid,
      deviceId: 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    try {
      keys.clear();
      await keys.unlock(_uuid, 1, 'account-password');
      await other.publishInitialSnapshot();
      final remote = AiSettingsRepository(AiKeyCipher(MemoryDeviceKeyStore()));
      expect((await remote.load(other))?.apiKey, 'fake-provider-key');
      await remote.save(session: other, apiKey: 'fake-updated-key');
      final rows = await primary.database.query('ai_provider_settings');
      expect(rows, hasLength(1));
      expect(
        rows.single['device_id'],
        AiSettingsRepository.slotFor(AiProvider.deepseek),
      );
      expect(rows.single['encryption_version'], aiAccountEncryptionVersion);
      await session.synchronize();
      expect((await repository.load(session))?.apiKey, 'fake-updated-key');
      keys.clear();
      expect((await repository.load(session))?.apiKey, isNull);
      await keys.unlock(_uuid, 1, 'wrong-password');
      expect((await repository.load(session))?.apiKey, isNull);
      await keys.unlock(
        'ffffffffffffffffffffffffffffffff',
        1,
        'account-password',
      );
      expect((await repository.load(session))?.apiKey, isNull);
      session.actorUserId = 2;
      expect(await repository.load(session), isNull);
    } finally {
      await other.cache.close();
    }
  });

  test('本机推理偏好按服务商隔离，模型改变回默认，清除一方不影响另一方', () async {
    await repository.save(
      session: session,
      apiKey: 'fake-deepseek',
      reasoningEffort: 'high',
    );
    await repository.save(
      session: session,
      apiKey: 'fake-minimax',
      baseUrl: aiMiniMaxBaseUrl,
      modelId: aiMiniMaxModel,
      reasoningEffort: 'low',
    );
    var config = await AiSettingsRepository(legacy).load(session);
    expect(config?.reasoningEffort, 'low');
    expect(config?.others[AiProvider.deepseek]?.reasoningEffort, 'high');
    // 其他设备同步改变模型后，旧模型的偏好不能套到新模型。
    await session.cache.update(
      'ai_provider_settings',
      {'model_id': 'another-model'},
      where: 'device_id = ?',
      whereArgs: [AiSettingsRepository.slotFor(AiProvider.minimax)],
    );
    config = await repository.load(session);
    expect(config?.reasoningEffort, isNull);
    await repository.clear(session: session, provider: AiProvider.minimax);
    config = await repository.load(session);
    expect(config?.provider, AiProvider.deepseek);
    expect(config?.reasoningEffort, 'high');
    await repository.save(session: session, apiKey: 'fake-deepseek');
    expect((await repository.load(session))?.reasoningEffort, isNull);
  });

  test('旧设备密文只在原设备转换，另一设备不会覆盖旧配置', () async {
    final seal = await legacy.seal('fake-legacy-key');
    await session.saveAggregate(
      type: CommandType.aiProviderSettingsSave,
      fields: {
        'account_user_id': 1,
        'device_id': _device,
        'database_uuid': _uuid,
        'provider_name': 'deepseek',
        'base_url': 'https://api.deepseek.com',
        'model_id': 'deepseek-flash',
        'key_ciphertext': seal.ciphertext,
        'key_nonce': seal.nonce,
        'encryption_version': 1,
        'key_hint': seal.hint,
        'created_at': '2026-10-22 12:00:00',
        'updated_at': '2026-10-22 12:00:00',
      },
    );
    final foreign = AiSettingsRepository(AiKeyCipher(MemoryDeviceKeyStore()));
    expect((await foreign.load(session))?.apiKey, isNull);
    expect(await primary.database.query('ai_provider_settings'), hasLength(1));
    expect((await repository.load(session))?.apiKey, 'fake-legacy-key');
    final rows = await primary.database.query('ai_provider_settings');
    expect(rows, hasLength(2));
    expect(rows.where((r) => r['encryption_version'] == 2), hasLength(1));
    expect((await foreign.load(session))?.apiKey, 'fake-legacy-key');
  });

  test('密码与重新加密密文作为一个聚合提交，新密码可解密，旧密码失效', () async {
    await repository.save(session: session, apiKey: 'fake-key-for-rotation');
    final next = await AiAccountKeys.derive(_uuid, 1, 'new-account-password');
    final children = await repository.reencryptForPassword(
      session,
      AiKeyCipher(MemoryDeviceKeyStore()..value = next),
    );
    await session.saveAggregate(
      type: CommandType.userSave,
      id: 1,
      fields: {'password': 'test-new-password-verifier'},
      children: children,
    );
    keys.bind(_uuid, 1, next);
    expect((await repository.load(session))?.apiKey, 'fake-key-for-rotation');
    await keys.unlock(_uuid, 1, 'account-password');
    expect((await repository.load(session))?.apiKey, isNull);
    expect(
      (await primary.database.query(
        'users',
        where: 'id = 1',
      )).single['password'],
      'test-new-password-verifier',
    );
  });

  test('密文更新失败时密码和密文同时回滚', () async {
    await repository.save(session: session, apiKey: 'fake-rollback-key');
    final before =
        (await primary.database.query('users', where: 'id = 1')).single;
    final config =
        (await primary.database.query('ai_provider_settings')).single;
    await primary.database.execute('''
      CREATE TRIGGER reject_ai_update BEFORE UPDATE ON ai_provider_settings
      BEGIN SELECT RAISE(ABORT, 'test-reject-ai-update'); END
    ''');
    await expectLater(
      session.saveAggregate(
        type: CommandType.userSave,
        id: 1,
        fields: {'password': 'must-not-be-committed'},
        children: [
          AggregateChildInput(
            table: 'ai_provider_settings',
            id: config['id'] as int,
            mutation: MutationKind.update,
            fields: {'key_ciphertext': 'must-not-be-committed'},
          ),
        ],
      ),
      throwsA(isA<DatabaseException>()),
    );
    expect(
      (await primary.database.query(
        'users',
        where: 'id = 1',
      )).single['password'],
      before['password'],
    );
    expect(
      (await primary.database.query(
        'ai_provider_settings',
      )).single['key_ciphertext'],
      config['key_ciphertext'],
    );
    expect((await repository.load(session))?.apiKey, 'fake-rollback-key');
  });

  test('同步到密码重置后，旧登录会话不能用旧密钥覆盖账号配置', () async {
    final verifier =
        (await session.cache.query(
          'users',
          where: 'id = 1',
        )).single['password'];
    await keys.unlock(
      _uuid,
      1,
      'account-password',
      passwordVerifier: verifier as String,
    );
    await repository.save(session: session, apiKey: 'fake-original-key');
    final before =
        (await primary.database.query('ai_provider_settings')).single;
    await session.saveAggregate(
      type: CommandType.userSave,
      id: 1,
      fields: {'password': 'reset-password-verifier'},
    );
    expect((await repository.load(session))?.apiKey, isNull);
    await expectLater(
      repository.save(session: session, apiKey: 'must-not-save'),
      throwsA(isA<AiKeyException>()),
    );
    expect(
      (await primary.database.query(
        'ai_provider_settings',
      )).single['key_ciphertext'],
      before['key_ciphertext'],
    );
  });

  test('过期离线标记不使配置进入本地队列，实际连接可用时直接写主库', () async {
    session.offline = true;
    await repository.save(session: session, apiKey: 'fake-offline-key');
    expect(await session.pendingTasks(), isEmpty);
    expect(await primary.database.query('ai_provider_settings'), hasLength(1));
    expect((await repository.load(session))?.apiKey, 'fake-offline-key');
    session.offline = false;
    final recovered = await session.recoverAfterAuthentication(1);
    expect(recovered.ok, isTrue);
    expect(await primary.database.query('ai_provider_settings'), hasLength(1));
    final other = AiSettingsRepository(AiKeyCipher(MemoryDeviceKeyStore()));
    expect((await other.load(session))?.apiKey, 'fake-offline-key');
  });
}
