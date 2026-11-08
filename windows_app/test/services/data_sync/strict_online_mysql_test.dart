import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/reconnecting_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/services/data_sync/isolated_sync_test_environment.dart';
import 'isolated_test_mysql.dart';

class _ClientFault extends PrimaryStore {
  _ClientFault(this.delegate);
  final PrimaryStore delegate;
  bool disconnected = false;
  bool loseCommitResponse = false;
  @override
  Future<T> readCommitted<T>(
      Future<T> Function(PrimaryTransaction tx) action) async {
    if (disconnected) throw const SocketException('isolated client outage');
    final before = loseCommitResponse
        ? await delegate
            .readCommitted((tx) async => (await tx.lockMeta()).currentRevision)
        : null;
    final result = await delegate.readCommitted(action);
    if (before != null) {
      final after = await delegate
          .readCommitted((tx) async => (await tx.lockMeta()).currentRevision);
      if (after > before) {
        disconnected = true;
        throw const SocketException('isolated committed response lost');
      }
    }
    return result;
  }

  @override
  Future<T> repeatableRead<T>(
          Future<T> Function(PrimaryTransaction tx) action) =>
      delegate.repeatableRead(action);
}

void main() {
  if (Platform.environment['DENTIST_ENABLE_ISOLATED_MYSQL'] != '1') {
    test('严格在线真实 MySQL 验收需显式启用专属测试库', () {}, skip: true);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('既有隔离 MySQL：连续保存、应急授权、响应丢失与幂等恢复', () async {
    // 只使用已初始化的专属测试库，不创建或迁移 MySQL 表。
    final db = await IsolatedTestMysql.open();
    await db.assertCurrentDatabase();
    final meta = await db
        .query('SELECT database_uuid FROM app_sync_meta WHERE singleton_id=1');
    expect(meta.single['database_uuid'], IsolatedTestMysql.databaseUuid);
    final actorRows = await db.query(
        'SELECT id FROM users WHERE username=? AND role=?',
        [IsolatedSyncTestEnvironment.username, 'admin']);
    if (actorRows.length != 1) throw StateError('隔离测试库缺少既有测试账号，未写入');
    final actor = actorRows.single['id'] as int;
    final root = await Directory.systemTemp.createTemp('strict-online-mysql-');
    PatientSyncSession? session;
    ReconnectingPrimaryStore? primary;
    final ids = <int>[];
    const stamp = '2026-11-04 09:00:00';
    Map<String, Object?> fields(String name) => {
          'name': name,
          'age': 30,
          'gender': '男',
          'first_visit_date': '2026-11-04',
          'created_at': stamp,
          'updated_at': stamp,
        };
    try {
      final opened = await SyncSessionFactory.openProfile(SyncProfileV2(
          databaseUuid: IsolatedTestMysql.databaseUuid,
          deviceId: newSyncHexId(),
          actorUserId: actor,
          reconnectSeconds: 30,
          primaryKind: 'mysql',
          dataDirectory: root.path,
          mysql: await IsolatedSyncTestEnvironment.readTarget()));
      primary = opened.store as ReconnectingPrimaryStore;
      final fault = _ClientFault(primary);
      final current = PatientSyncSession(
          store: fault,
          cache: opened.cache,
          databaseUuid: opened.databaseUuid,
          deviceId: opened.deviceId,
          actorUserId: actor,
          registry: opened.registry,
          reconnectSeconds: 30);
      session = current;
      SyncRuntime.instance.bindSession(current);
      await current.restoreLocalState();
      expect((await current.recoverAfterAuthentication(actor)).ok, isTrue);
      final id =
          await current.createPatient(fields('严格在线测试-${newSyncHexId()}'));
      ids.add(id);
      await current.captureEditBaseline(id);
      for (var i = 0; i < 3; i++) {
        await current.updatePatient(id, {'address': '连续修改$i'});
        await current.synchronize();
      }
      expect(await current.openConflictCount(), 0);
      expect(
          (await db.query('SELECT address FROM patients WHERE id=?', [id]))
              .single['address'],
          '连续修改2');
      fault.disconnected = true;
      current.markOffline('isolated outage');
      await expectLater(current.createPatient(fields('不应落本地')),
          throwsA(isA<SyncProtocolException>()));
      expect(await current.pendingTasks(), isEmpty);
      await current.enableEmergencyOffline();
      final local =
          await current.createPatient(fields('应急测试-${newSyncHexId()}'));
      expect(local, lessThan(0));
      expect(current.emergencyPendingCount, 1);
      fault.disconnected = false;
      expect((await current.synchronize()).ok, isTrue);
      ids.add(await current.resolvePatientId(local));
      expect(current.emergencyOfflineEnabled, isFalse);
      final before = (await current.cache.query('patients')).length;
      fault.loseCommitResponse = true;
      await expectLater(
          current.createPatient(fields('丢失响应测试-${newSyncHexId()}')),
          throwsA(isA<SyncProtocolException>()));
      expect((await current.cache.query('patients')).length, before);
      final task = (await current.pendingTasks()).single;
      fault
        ..disconnected = false
        ..loseCommitResponse = false;
      expect((await current.synchronize()).ok, isTrue);
      final completed = (await current.cache.query('app_local_outbox',
              where: 'operation_id=?', whereArgs: [task['operation_id']]))
          .single;
      expect(completed['status'], 'acknowledged');
      final map = (await current.cache.query('app_local_id_map',
              where: 'create_operation_id=?',
              whereArgs: [task['operation_id']]))
          .single;
      ids.add(map['server_id'] as int);
      final receipts = await db.query(
          'SELECT COUNT(*) AS n FROM app_sync_receipts WHERE operation_id=?',
          [task['operation_id']]);
      expect(receipts.single['n'], 1);
      expect(await current.pendingTasks(), isEmpty);
    } finally {
      final current = session;
      if (current != null) {
        for (final id in ids) {
          await current.deletePatient(id);
        }
        await SyncRuntime.instance.releaseSession();
      }
      await primary?.close();
      await db.close();
      await root.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
