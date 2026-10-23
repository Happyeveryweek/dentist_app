import 'dart:io';

import 'package:dentist_app/services/data_sync/sync_configuration.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const otherUuid = 'dddddddddddddddddddddddddddddddd';
  const device = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  const otherDevice = 'cccccccccccccccccccccccccccccccc';
  late Directory root;
  String cachePath() =>
      path.join(root.path, 'mysql_cache', uuid, 'cache_v1.sqlite');
  Future<String> resolve({String? configured}) => resolveMysqlReplicaDeviceId(
    dataDirectory: root.path,
    databaseUuid: uuid,
    configuredDeviceId: configured,
  );
  Future<Database> fixture({bool identity = true}) async {
    await Directory(path.dirname(cachePath())).create(recursive: true);
    final db = await openDatabase(cachePath(), singleInstance: false);
    await db.execute(
      'CREATE TABLE app_local_sync_state (database_uuid TEXT, device_id TEXT, protocol_version INTEGER, schema_version INTEGER)',
    );
    await db.execute(
      'CREATE TABLE app_local_outbox (device_id TEXT, status TEXT, payload_json TEXT)',
    );
    await db.execute('CREATE TABLE app_local_repairs (phase TEXT)');
    if (identity) {
      await db.insert('app_local_sync_state', {
        'database_uuid': uuid,
        'device_id': device,
        'protocol_version': protocolVersion,
        'schema_version': schemaVersion,
      });
    }
    return db;
  }

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(
    () async => root = await Directory.systemTemp.createTemp('config-device-'),
  );
  tearDown(() async => root.delete(recursive: true));

  test('新库创建新身份但预检不创建副本；已配置但尚无副本时沿用配置身份', () async {
    final fresh = await resolve();
    validateHexId(fresh, 'device_id');
    expect(await File(cachePath()).exists(), isFalse);
    expect(await resolve(configured: device), device);
  });

  test('切回旧库复用副本身份，保留待上传任务和恢复记录', () async {
    final db = await fixture();
    await db.insert('app_local_outbox', {
      'device_id': device,
      'status': 'pending',
      'payload_json': '{"original":true}',
    });
    await db.insert('app_local_repairs', {'phase': 'rebuilding'});
    final beforeTasks = await db.query('app_local_outbox');
    final beforeRepairs = await db.query('app_local_repairs');
    await db.close();
    final before = await File(cachePath()).readAsBytes();
    expect(await resolve(), device);
    expect(await resolve(configured: otherDevice), device);
    expect(await File(cachePath()).readAsBytes(), before);
    final checked = await openDatabase(cachePath(), singleInstance: false);
    expect(await checked.query('app_local_outbox'), beforeTasks);
    expect(await checked.query('app_local_repairs'), beforeRepairs);
    await checked.close();
  });

  for (final change in [
    {'database_uuid': otherUuid},
    {'protocol_version': 99},
    {'schema_version': 99},
    {'device_id': 'invalid'},
  ]) {
    test('异常身份明确拒绝并保留原副本：${change.keys.single}', () async {
      final db = await fixture();
      await db.update('app_local_sync_state', change);
      await db.close();
      final before = await File(cachePath()).readAsBytes();
      await expectLater(resolve(), throwsA(isA<SyncProtocolException>()));
      expect(await File(cachePath()).readAsBytes(), before);
    });
  }

  test('无身份的空副本可初始化，有任务或恢复记录时禁止另造身份', () async {
    final db = await fixture(identity: false);
    expect(await resolve(configured: device), device);
    await db.insert('app_local_outbox', {
      'device_id': device,
      'status': 'pending',
    });
    await expectLater(resolve(), throwsA(isA<SyncProtocolException>()));
    await db.delete('app_local_outbox');
    await db.insert('app_local_repairs', {'phase': 'rebuilding'});
    await expectLater(resolve(), throwsA(isA<SyncProtocolException>()));
    await db.close();
  });

  test('混入其他设备任务时不复用身份', () async {
    final db = await fixture();
    await db.insert('app_local_outbox', {
      'device_id': otherDevice,
      'status': 'pending',
    });
    await db.close();
    await expectLater(resolve(), throwsA(isA<SyncProtocolException>()));
  });

  test('真实会话 A→B→A：旧代码新身份复现报错，解析原身份后成功重新打开', () async {
    SyncProfileV2 profile(
      String databaseUuid,
      String deviceId,
      String primaryPath,
    ) => SyncProfileV2(
      databaseUuid: databaseUuid,
      deviceId: deviceId,
      reconnectSeconds: defaultReconnectIntervalSeconds,
      primaryKind: 'sqlite_surrogate',
      dataDirectory: root.path,
      primarySqlitePath: primaryPath,
    );
    final primaryA = path.join(root.path, 'primary-a.sqlite');
    final primaryB = path.join(root.path, 'primary-b.sqlite');
    for (final entry in {uuid: primaryA, otherUuid: primaryB}.entries) {
      final store = await SqlitePrimaryStore.open(
        path: entry.value,
        databaseUuid: entry.key,
      );
      await store.ensureActor(1);
      await store.database.close();
    }
    final a = await SyncSessionFactory.openProfile(
      profile(uuid, device, primaryA),
    );
    await a.close();
    final b = await SyncSessionFactory.openProfile(
      profile(otherUuid, otherDevice, primaryB),
    );
    await b.close();
    await expectLater(
      SyncSessionFactory.openProfile(profile(uuid, otherDevice, primaryA)),
      throwsA(
        isA<SyncProtocolException>().having(
          (e) => e.code,
          'code',
          'identity_mismatch',
        ),
      ),
    );
    final selected = await resolve();
    expect(selected, device);
    final restored = await SyncSessionFactory.openProfile(
      profile(uuid, selected, primaryA),
    );
    expect(restored.readyForRead, isTrue);
    expect(restored.deviceId, device);
    await restored.close();
  });
}
