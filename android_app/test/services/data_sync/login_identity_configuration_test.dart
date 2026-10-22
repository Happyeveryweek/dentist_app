import 'dart:convert';
import 'dart:io';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('无应用账号的数据源配置可启动，登录后绑定操作人，其他账号不能代传离线队列', () async {
    final root = await Directory.systemTemp.createTemp('login-identity-');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final primaryPath = '${root.path}/primary.sqlite';
    final primary = await SqlitePrimaryStore.open(
      path: primaryPath,
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.update(
      'users',
      {'email': 'first@example.test', 'username': 'first-actor'},
      where: 'id = ?',
      whereArgs: [1],
    );
    await primary.ensureActor(2);
    await primary.database.close();
    final profile = SyncProfileV2.parse(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        'mysql_reconnect_interval_seconds': defaultReconnectIntervalSeconds,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': primaryPath,
        'data_directory': '${root.path}/data',
      }),
    );
    final session = await SyncSessionFactory.openProfile(profile);
    addTearDown(() async {
      SyncRuntime.instance.coordinator.stopReconnect();
      await session.close();
    });
    expect(session.readyForRead, isTrue);
    expect(session.authenticatedForMaintenance, isFalse);
    await expectLater(
      session.createPatient({'name': '未登录'}),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await session.cache.query('app_local_outbox'), isEmpty);
    session.offline = true;
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
    await session.createPatient({
      'name': '离线患者',
      'gender': '男',
      'age': 31,
      'doctor': '会话医生',
      'medical_record_number': 4401,
      'total_cost': '0',
      'first_visit_date': '2026-10-20 09:00:00',
      'created_at': '2026-10-20 09:00:00',
      'updated_at': '2026-10-20 09:00:00',
    });
    final before = await session.cache.query('app_local_outbox');
    expect(before, hasLength(1));
    expect(before.single['actor_user_id'], 1);
    expect((await session.recoverAfterAuthentication(2)).ok, isFalse);
    expect(await session.cache.query('app_local_outbox'), before);
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
  });
}
