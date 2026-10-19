import 'dart:typed_data';
import 'dart:io';

import 'package:dentist_app_windows/services/data_sync/command_applier.dart';
import 'package:dentist_app_windows/services/data_sync/mysql_command_executor.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql1/mysql1.dart';

import 'isolated_test_mysql.dart';

/// 两个连接都在 dental_clinic_test。这不是 Android 真机验收。
void main() {
  if (Platform.environment['DENTIST_ENABLE_ISOLATED_MYSQL'] != '1') {
    test('真实 MySQL 验收需显式启用，仅允许 dental_clinic_test', () {}, skip: true);
    return;
  }
  late GuardedTestConnection primary;
  late int actorId;

  setUpAll(() async {
    primary = await IsolatedTestMysql.open();
    await IsolatedTestMysql.prepareFixture(primary);
    final actors = await primary.query(
      'SELECT id FROM users WHERE username = ?',
      ['sync-test-admin'],
    );
    actorId = actors.single['id'] as int;
  });

  tearDownAll(() async {
    await primary.close();
  });

  test('拒绝切换库和正式库限定名', () async {
    expect(
      () => primary.query('USE dental_clinic'),
      throwsA(isA<StateError>()),
    );
    final current =
        await primary.query('SELECT DATABASE() AS current_database');
    expect(current.single['current_database'], IsolatedTestMysql.databaseName);
  });

  test('同一命令重复提交成功，异内容被拒绝', () async {
    final operationId = _hex('ab');
    final executor = _executor(primary);
    final first = await executor.execute(
      _patient(operationId, actorId, name: _name('重复患者')),
    );
    final second = await executor.execute(
      _patient(operationId, actorId, name: _name('重复患者')),
    );
    expect(second.operationId, first.operationId);
    expect(second.decisionRevision, first.decisionRevision);
    expect(
      executor.execute(_patient(operationId, actorId, name: _name('另一内容'))),
      throwsA(isA<SyncProtocolException>()),
    );
    final rows = await primary.query(
      'SELECT COUNT(*) AS total FROM patients WHERE name = ?',
      [_name('重复患者')],
    );
    expect(rows.single['total'], 1);
  });

  test('两个连接上的元数据行锁会等待，提交后另一个连接继续', () async {
    final other = await IsolatedTestMysql.open();
    try {
      await primary.query('SET SESSION innodb_lock_wait_timeout = 2');
      await other.query('SET SESSION innodb_lock_wait_timeout = 2');
      await primary.query('START TRANSACTION');
      await primary.query(
        'SELECT singleton_id FROM app_sync_meta WHERE singleton_id = 1 FOR UPDATE',
      );
      final waiting = other.query(
        'SELECT singleton_id FROM app_sync_meta WHERE singleton_id = 1 FOR UPDATE',
      );
      var completed = false;
      final observed = waiting.then((value) {
        completed = true;
        return value;
      });
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(completed, isFalse, reason: '第二连接应被真实行锁阻塞');
      await primary.query('COMMIT');
      final locked = await observed;
      expect(locked, isNotEmpty);
    } finally {
      await other.close();
    }
  });

  test('事务中途失败会回滚，不留下半行', () async {
    final before =
        await primary.query('SELECT COUNT(*) AS total FROM patients');
    final executor = _executor(primary);
    await expectLater(
      executor.execute(
        _patient(_hex('cd'), actorId,
            name: _name('回滚患者'), missingRequired: true),
      ),
      throwsA(isA<MySqlException>()),
    );
    final after = await primary.query(
      'SELECT COUNT(*) AS total FROM patients WHERE name = ?',
      [_name('回滚患者')],
    );
    expect(after.single['total'], 0);
    expect(
      (await primary.query('SELECT COUNT(*) AS total FROM patients'))
          .single['total'],
      before.single['total'],
    );
  });

  test('提交前断开连接会回滚患者和回执', () async {
    final database = await IsolatedTestMysql.open();
    final operationId = _hex('ef');
    final executor = _executor(database);
    await expectLater(
      executor.execute(
        _patient(operationId, actorId, name: _name('断线患者')),
        onPhase: (phase) async {
          if (phase == 'before_receipt') {
            await database.connection.close();
          }
        },
      ),
      throwsA(anything),
    );
    final check = await IsolatedTestMysql.open();
    final patients = await check.query(
      'SELECT id FROM patients WHERE name = ?',
      [_name('断线患者')],
    );
    final receipts = await check.query(
      'SELECT operation_id FROM app_sync_receipts WHERE operation_id = ?',
      [operationId],
    );
    expect(patients, isEmpty);
    expect(receipts, isEmpty);
    await check.close();
  });

  test('患者和预约同一命令提交，子行失败则一起回滚', () async {
    final executor = _executor(primary);
    final operationId = _hex('a1');
    final receipt = await executor.execute(
      _patientWithAppointment(operationId, actorId),
    );
    final patientId = receipt.changedRows
        .firstWhere((row) => row.tableName == 'patients')
        .recordId;
    final appointmentId = receipt.changedRows
        .firstWhere((row) => row.tableName == 'appointments')
        .recordId;
    final joined = await primary.query(
      'SELECT patient_id FROM appointments WHERE id = ?',
      [appointmentId],
    );
    expect(joined.single['patient_id'], patientId);
    final before =
        await primary.query('SELECT COUNT(*) AS total FROM patients');
    await expectLater(
      executor
          .execute(_patientWithAppointment(_hex('a2'), actorId, broken: true)),
      throwsA(anything),
    );
    final after = await primary.query('SELECT COUNT(*) AS total FROM patients');
    expect(after.single['total'], before.single['total']);
  });

  test('另一连接改同一行后，旧基准被拒绝且原内容仍在', () async {
    final created = await _executor(primary).execute(
      _patient(_hex('b1'), actorId, name: '冲突原名'),
    );
    final patientId = created.changedRows
        .firstWhere((row) => row.tableName == 'patients')
        .recordId;
    final revision = created.decisionRevision;
    final other = await IsolatedTestMysql.open();
    try {
      await _executor(other).execute(
        _updatePatient(
          _hex('b2'),
          actorId,
          patientId,
          revision,
          _name('冲突远端'),
          deviceId: 'cccccccccccccccccccccccccccccccc',
        ),
      );
      await expectLater(
        _executor(primary).execute(
          _updatePatient(
            _hex('b3'),
            actorId,
            patientId,
            revision,
            _name('冲突本地'),
          ),
        ),
        throwsA(
          isA<SyncProtocolException>().having(
            (error) => error.code,
            'code',
            'version_conflict',
          ),
        ),
      );
    } finally {
      await other.close();
    }
    final row = await primary.query(
      'SELECT name FROM patients WHERE id = ?',
      [patientId],
    );
    expect(row.single['name'], _name('冲突远端'));
  });

  test('DECIMAL、NULL 和 BLOB 往返保持原值', () async {
    final store = testPrimaryStore(primary);
    final image = Uint8List.fromList([9, 8, 7, 0, 255]);
    final patientId = await _anyPatientId(primary);
    final fixture = await store.readCommitted((tx) async {
      final meta = await tx.lockMeta();
      final revision = meta.currentRevision + 1;
      final id = await tx.insertRow('patient_materials', {
        'patient_id': patientId,
        'description': '二进制说明',
        'created_at': '2026-10-18 09:00:00',
        'updated_at': '2026-10-18 09:00:00',
      });
      final imageId = await tx.insertRow('material_images', {
        'material_id': id,
        'image_data': image,
        'thumbnail_data': null,
        'image_type': 'jpg',
        'file_size': null,
        'created_at': '2026-10-18 09:00:00',
      });
      final recordId = await tx.insertRow('financial_records', {
        'patient_id': patientId,
        'notes': null,
        'total_quantity': 1,
        'created_at': '2026-10-18 09:00:00',
        'updated_at': '2026-10-18 09:00:00',
      });
      final itemId = await tx.insertRow('financial_items', {
        'financial_record_id': recordId,
        'item_name': '检查',
        'item_price': '12.50',
        'quantity': null,
        'total_price': '12.50',
        'charge_date': '2026-10-18',
        'processing_fee': '0.00',
        'created_at': '2026-10-18 09:00:00',
        'updated_at': '2026-10-18 09:00:00',
      });
      for (final row in [
        ('patient_materials', id),
        ('material_images', imageId),
        ('financial_records', recordId),
        ('financial_items', itemId)
      ]) {
        await tx.writeRowState(
            table: row.$1, id: row.$2, revision: revision, deleted: false);
      }
      await tx.setCurrentRevision(revision);
      return (materialId: id, recordId: recordId);
    });
    final images = await primary.query(
        'SELECT image_data, thumbnail_data, file_size FROM material_images WHERE material_id = ?',
        [fixture.materialId]);
    final bytes = images.single['image_data'];
    final actual = bytes is Blob
        ? Uint8List.fromList(bytes.toBytes())
        : bytes as Uint8List;
    expect(actual, image);
    expect(images.single['thumbnail_data'], isNull);
    expect(images.single['file_size'], isNull);
    final recordId = fixture.recordId;
    final item = await primary.query(
      'SELECT item_price, quantity FROM financial_items '
      'WHERE financial_record_id = ?',
      [recordId],
    );
    expect(item.single['quantity'], isNull);
    expect(item.single['item_price'].toString(), contains('12.5'));
  });
}

MysqlCommandExecutor _executor(GuardedTestConnection database) {
  return MysqlCommandExecutor(
    store: testPrimaryStore(database),
    applier: CommandApplier(SyncTableRegistry.instance),
    databaseUuid: IsolatedTestMysql.databaseUuid,
  );
}

SyncCommand _patient(
  String operationId,
  int actorId, {
  required String name,
  bool missingRequired = false,
}) {
  return SyncCommand(
    protocolVersion: 1,
    databaseUuid: IsolatedTestMysql.databaseUuid,
    deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    operationId: operationId,
    actorUserId: actorId,
    commandType: CommandType.patientSave,
    payload: SyncPayload(
      schemaVersion: 1,
      rootRef: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:patients:-1',
      mutationKind: MutationKind.create,
      fields: {
        'name': name,
        'gender': '男',
        if (!missingRequired) 'first_visit_date': '2026-10-18 09:00:00',
        if (!missingRequired) 'created_at': '2026-10-18 09:00:00',
        if (!missingRequired) 'updated_at': '2026-10-18 09:00:00',
        'phone': null,
        'address': '  原样  ',
        'doctor': '会话医生',
        'age': 31,
        'total_cost': '12.5',
      },
      children: const {},
      expectedRows: const {},
      expectedMembers: const [],
      blobRefs: const [],
      dependencies: const [],
    ),
  );
}

SyncCommand _patientWithAppointment(
  String operationId,
  int actorId, {
  bool broken = false,
}) {
  const device = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  const root = 'local:$device:patients:-1';
  return SyncCommand(
    protocolVersion: 1,
    databaseUuid: IsolatedTestMysql.databaseUuid,
    deviceId: device,
    operationId: operationId,
    actorUserId: actorId,
    commandType: CommandType.patientSave,
    payload: SyncPayload(
      schemaVersion: 1,
      rootRef: root,
      mutationKind: MutationKind.create,
      fields: {
        'name': broken ? _name('聚合回滚') : _name('聚合患者'),
        'gender': '男',
        'first_visit_date': '2026-10-18 09:00:00',
        'created_at': '2026-10-18 09:00:00',
        'updated_at': '2026-10-18 09:00:00',
        'doctor': '会话医生',
        'age': 31,
        'total_cost': '1.5',
      },
      children: {
        'appointments': [
          ChildMutation(
            ref: 'local:$device:appointments:-2',
            mutationKind: MutationKind.create,
            fields: {
              'patient_id': {'ref': root},
              if (!broken) 'appointment_date': '2026-10-25 09:00:00',
              'appointment_time': '09:00:00',
              'status': 'scheduled',
              'created_at': '2026-10-18 09:00:00',
              'updated_at': '2026-10-18 09:00:00',
            },
          ),
        ],
      },
      expectedRows: const {},
      expectedMembers: const [],
      blobRefs: const [],
      dependencies: const [],
    ),
  );
}

SyncCommand _updatePatient(
  String operationId,
  int actorId,
  int patientId,
  int revision,
  String name, {
  String deviceId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
}) {
  final root = 'server:patients:$patientId';
  return SyncCommand(
    protocolVersion: 1,
    databaseUuid: IsolatedTestMysql.databaseUuid,
    deviceId: deviceId,
    operationId: operationId,
    actorUserId: actorId,
    commandType: CommandType.patientSave,
    payload: SyncPayload(
      schemaVersion: 1,
      rootRef: root,
      mutationKind: MutationKind.update,
      fields: {'name': name},
      children: const {},
      expectedRows: {root: ExpectedVersion.server(revision)},
      expectedMembers: const [],
      blobRefs: const [],
      dependencies: const [],
    ),
  );
}

final Map<String, String> _operationIds = {};
final String _runTag = newSyncHexId().substring(0, 12);
String _hex(String suffix) => _operationIds.putIfAbsent(suffix, newSyncHexId);
String _name(String name) => '$name-$_runTag';

Future<int> _anyPatientId(GuardedTestConnection database) async {
  final rows = await database
      .query('SELECT id FROM patients WHERE name = ?', [_name('重复患者')]);
  if (rows.isEmpty) {
    throw StateError('测试库还没有患者，不能写关联行');
  }
  return rows.single['id'] as int;
}
