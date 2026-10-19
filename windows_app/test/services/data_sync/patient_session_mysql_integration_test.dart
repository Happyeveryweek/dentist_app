import 'dart:io';
import 'dart:convert';

import 'package:dentist_app_windows/services/data_sync/isolated_sync_test_environment.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql1/mysql1.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'isolated_test_mysql.dart';

/// Real MySQL plus real SQLite, only explicitly enabled dental_clinic_test.
void main() {
  if (Platform.environment['DENTIST_ENABLE_ISOLATED_MYSQL'] != '1') {
    test('MySQL 会话验收需显式启用 dental_clinic_test', () {}, skip: true);
    return;
  }
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('真实 MySQL 在线镜像、物理断连降级、离线聚合、重启及登录后自动探测回传', () async {
    final db = await IsolatedTestMysql.open();
    await IsolatedTestMysql.prepareFixture(db);
    final actors = await db.query('SELECT id FROM users WHERE username = ?',
        [IsolatedSyncTestEnvironment.username]);
    final actor = actors.single['id'] as int;
    final target = await IsolatedSyncTestEnvironment.readTarget();
    final root = await Directory.systemTemp.createTemp('mysql-session-step2-');
    final profile = SyncProfileV2(
        databaseUuid: IsolatedTestMysql.databaseUuid,
        deviceId: newSyncHexId(),
        actorUserId: actor,
        reconnectSeconds: 300,
        primaryKind: 'mysql',
        dataDirectory: root.path,
        mysql: target);
    MySqlConnection? active;
    var available = true;
    Future<MySqlConnection> connect(SyncMysqlTarget target) async {
      if (!available) throw const SocketException('synthetic client outage');
      final connection = await SyncSessionFactory.connectExplicitMysql(target);
      active = connection;
      return connection;
    }

    final suffix = newSyncHexId().substring(0, 12);
    Map<String, Object?> patient(String name) => {
          'name': '$name-$suffix',
          'gender': '男',
          'age': 31,
          'phone': null,
          'doctor': '会话医生',
          'address': '  原样  ',
          'total_cost': '12.50',
          'first_visit_date': '2026-10-18 09:00:00',
          'created_at': '2026-10-18 09:00:00',
          'updated_at': '2026-10-18 09:00:00',
        };
    Map<String, Object?> appointment(String notes) => {
          'appointment_date': '2026-10-25 09:00:00',
          'appointment_time': '09:00:00',
          'status': 'scheduled',
          'notes': notes,
          'cost': '12.50',
          'created_at': '2026-10-18 09:00:00',
          'updated_at': '2026-10-18 09:00:00',
        };
    try {
      final session =
          await SyncSessionFactory.openProfile(profile, openMysql: connect);
      SyncRuntime.instance.bindSession(session);
      expect(session.snapshotComplete, isTrue);
      expect((await session.recoverAfterAuthentication(actor)).ok, isTrue);
      final id = await session
          .createPatientWithAppointments(patient('在线镜像'), [appointment('在线')]);
      expect(id, greaterThan(0));
      final remote = await db.query(
          'SELECT id, name, address, total_cost FROM patients WHERE id = ?',
          [id]);
      final local = await session.readPatient(id);
      expect(local?['id'], remote.single['id']);
      expect(local?['name'], remote.single['name']);
      expect(local?['address'], remote.single['address']);
      expect(local?['total_cost'], 12.5);
      expect(
          (await session.listAppointments())
              .where((r) => r['patient_id'] == id),
          hasLength(1));

      // Close the actual mysql1 socket. The next write must discover the failure.
      available = false;
      await active?.close();
      final offlineId = await session.createPatientWithAppointments(
          patient('离线患者'), [appointment('离线一'), appointment('离线二')]);
      expect(offlineId, lessThan(0));
      expect(session.offline, isTrue);
      final localAppointments = (await session.listAppointments())
          .where((r) => r['patient_id'] == offlineId)
          .toList();
      expect(localAppointments, hasLength(2));
      final edited = localAppointments.first['id'] as int;
      await session.updateAppointment(edited, {'notes': '离线改过'});
      final extra = await session
          .createAppointment({...appointment('离线删除'), 'patient_id': offlineId});
      await session.deleteAppointmentRecord(extra);
      await session.updatePatientWithAppointments(
          offlineId, {'name': '离线编辑-$suffix'}, [appointment('编辑时安排')]);
      final originalOperations =
          (await session.pendingTasks()).map((r) => r['operation_id']).toList();
      expect(originalOperations, hasLength(5));
      await SyncRuntime.instance.releaseSession();

      final restored =
          await SyncSessionFactory.openProfile(profile, openMysql: connect);
      SyncRuntime.instance.bindSession(restored);
      expect(restored.offline, isTrue);
      expect(
          (await restored.pendingTasks())
              .map((r) => r['operation_id'])
              .toList(),
          originalOperations);
      expect((await restored.recoverAfterAuthentication(actor)).ok, isTrue);
      available = true;
      // Same callback that the five-minute scheduler invokes; no manual upload.
      restored.probe();
      await SyncRuntime.instance.enqueue(() async {});
      expect(restored.offline, isFalse);
      expect(await restored.pendingTasks(), isEmpty);
      final formal = await restored.resolvePatientId(offlineId);
      expect(formal, greaterThan(0));
      final rows = await db.query(
          'SELECT id, patient_id, notes FROM appointments WHERE patient_id = ?',
          [formal]);
      expect(rows, hasLength(3));
      expect(rows.map((r) => _text(r['notes'])).toList(), contains('离线改过'));
      final cached = (await restored.listAppointments())
          .where((r) => r['patient_id'] == formal)
          .toList();
      expect(
          cached.map((r) => r['id']).toSet(), rows.map((r) => r['id']).toSet());
      expect(cached.where((r) => r['notes'] == '离线改过'), hasLength(1));
      expect(await restored.resolveAppointmentId(edited),
          rows.singleWhere((r) => _text(r['notes']) == '离线改过')['id']);
      final receipts = await db.query(
          'SELECT operation_id FROM app_sync_receipts WHERE device_id = ?',
          [profile.deviceId]);
      for (final operation in originalOperations) {
        expect(receipts.where((r) => r['operation_id'] == operation),
            hasLength(1));
      }
      final receiptsBefore = receipts.length;
      expect((await restored.synchronize()).ok, isTrue);
      expect(
          (await db.query(
                  'SELECT operation_id FROM app_sync_receipts WHERE device_id = ?',
                  [profile.deviceId]))
              .length,
          receiptsBefore);
      expect(
          (await db.query(
                  'SELECT CAST(name AS CHAR) AS name FROM patients WHERE id = ?',
                  [formal]))
              .single['name'],
          '离线编辑-$suffix');
      await restored.deletePatient(formal);
      expect(await db.query('SELECT id FROM patients WHERE id = ?', [formal]),
          isEmpty);
      expect(
          await db.query(
              'SELECT id FROM appointments WHERE patient_id = ?', [formal]),
          isEmpty);
      expect(await restored.readPatient(formal), isNull);
    } finally {
      await SyncRuntime.instance.releaseSession();
      await db.close();
      await root.delete(recursive: true);
    }
  });
}

String? _text(Object? value) =>
    value is Blob ? utf8.decode(value.toBytes()) : value as String?;
