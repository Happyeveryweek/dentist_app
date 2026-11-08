import 'dart:io';
import 'package:dentist_app/services/data_sync/primary_store.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/features/patients/services/medical_record_number.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('2000 条患者中只捕获当前表单，队列读一次且保留基准与依赖', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final root = await Directory.systemTemp.createTemp(
      'snapshot-lock-diagnosis-',
    );
    final registry = SyncTableRegistry.instance;
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    try {
      final batch = cache.batch();
      for (var id = 1; id <= 2000; id++) {
        batch.insert('patients', {
          'id': id,
          'name': '隔离测试患者',
          'gender': '男',
          'age': 30,
          'medical_record_number': id,
          'first_visit_date': '2026-10-26',
          'created_at': '2026-10-26',
          'updated_at': '2026-10-26',
        });
      }
      await batch.commit(noResult: true);
      final counted = _CountingDatabase(cache);
      final session = PatientSyncSession(
        store: primary,
        cache: counted,
        databaseUuid: uuid,
        deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        actorUserId: 1,
        registry: registry,
        reconnectSeconds: 30,
      );
      Future<void> enqueue(String operation, String status, Object body) async {
        await cache.insert('app_local_outbox', {
          'operation_id': operation,
          'database_uuid': uuid,
          'device_id': session.deviceId,
          'actor_user_id': 1,
          'protocol_version': 1,
          'command_type': 'test',
          'payload_json': jsonEncode({'payload': body}),
          'payload_hash': 'test',
          'edit_context_id': operation,
          'status': status,
          'created_at': '2026-10-26',
          'updated_at': '2026-10-26',
        });
      }

      await enqueue('old', 'pending', {'root_ref': 'server:patients:1'});
      await enqueue('child', 'sending', {
        'root_ref': 'server:patients:2',
        'children': {
          'patients': [
            {'ref': 'server:patients:1'},
            null,
          ],
        },
      });
      await enqueue('latest', 'prepared', {'root_ref': 'server:patients:2'});
      await enqueue('finished', 'done', {'root_ref': 'server:patients:1'});
      await enqueue('conflict', 'conflict', {'root_ref': 'server:patients:2'});
      await enqueue('invalid-shape', 'pending', ['ignored']);
      await cache.insert('app_local_row_state', {
        'table_name': 'patients',
        'record_id': 1,
        'revision': 7,
        'is_deleted': 0,
      });
      final displayed = Map<String, Object?>.from(
        (await cache.query('patients', where: 'id = 1')).single,
      )..['name'] = '打开时姓名';
      final second = (await cache.query('patients', where: 'id = 2')).single;
      final empty = await AggregateEditSnapshot.capture(session);
      expect(empty.rows, isEmpty, reason: '新建表单不应扫描已有业务数据');
      expect(counted.queries, isEmpty, reason: '新建表单不占用副本读事务');
      final directTimer = Stopwatch()..start();
      expect(await maxMedicalRecordNumber(cache), 2000);
      directTimer.stop();
      var snapshotComplete = false;
      final snapshotTimer = Stopwatch()..start();
      final snapshot = AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patients:1': displayed, 'patients:2': second},
      ).then((value) {
        snapshotComplete = true;
        return value;
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final queuedTimer = Stopwatch()..start();
      final read = maxMedicalRecordNumber(cache);
      final list = cache.query('patients', columns: ['id', 'name'], limit: 50);
      final purchases = cache.query('purchase_records', limit: 20);
      expect(await read, 2000);
      queuedTimer.stop();
      expect(snapshotComplete, isTrue, reason: '病历号查询必须等整个快照事务完成');
      expect(await list, hasLength(50));
      expect(await purchases, isEmpty);
      final captured = await snapshot;
      snapshotTimer.stop();
      expect(captured.rows.keys, unorderedEquals(['patients:1', 'patients:2']));
      expect(counted.queries.toSet(), {
        'patients',
        'app_local_outbox',
        'app_local_row_state',
      }, reason: '患者编辑不能读取其他业务表或材料图片');
      expect(counted.outboxReads, 1);
      expect(captured.rows['patients:1']?['name'], '打开时姓名');
      expect(captured.revisions['patients:1'], 7);
      expect(captured.priorOperations['patients:1'], 'child');
      expect(captured.priorOperations['patients:2'], 'latest');
      expect(captured.priorOperations['patients:3'], isNull);
      expect(
        () => captured.rows['patients:1']?['name'] = '修改',
        throwsUnsupportedError,
      );
      // 仅输出隔离样本耗时，不输出业务行。
      debugPrint(
        'DIAG direct_ms=${directTimer.elapsedMilliseconds} snapshot_ms=${snapshotTimer.elapsedMilliseconds} queued_read_ms=${queuedTimer.elapsedMilliseconds} captured_rows=${captured.rows.length}',
      );
    } finally {
      await cache.close();
      await primary.database.close();
      await root.delete(recursive: true);
    }
  });

  group('表单范围与离线冲突保护', () {
    late _Fixture fixture;
    late PatientSyncSession session;
    late Database cache;

    setUp(() async {
      fixture = await _Fixture.open();
      addTearDown(() => fixture.close());
      session = fixture.session;
      cache = session.cache;
    });

    for (final type in [CommandType.purchaseSave, CommandType.financialSave]) {
      final table = type.rootTable;
      final childTable =
          type == CommandType.purchaseSave
              ? 'purchase_items'
              : 'financial_items';
      test('$table 仅捕获本单及明细，保存保留前序依赖并只提交修改字段', () async {
        final id = await fixture.createRecord(type);
        await fixture.createRecord(type);
        final counted = _CountingDatabase(cache);
        final reading = fixture.reader(counted);
        final record =
            (await cache.query(table, where: 'id = ?', whereArgs: [id])).single;
        final snapshot = await AggregateEditSnapshot.capture(
          reading,
          displayedRows: {'$table:$id': record},
          childTables: {childTable},
        );
        final child =
            (await cache.query(
              childTable,
              where:
                  '${table == 'purchase_records' ? 'purchase_record_id' : 'financial_record_id'} = ?',
              whereArgs: [id],
            )).single;
        final childId = child['id'] as int;
        expect(
          snapshot.rows.keys,
          unorderedEquals(['$table:$id', '$childTable:$childId']),
        );
        expect(counted.outboxReads, 1);
        expect(counted.queries.toSet(), {
          table,
          childTable,
          'app_local_id_map',
          'app_local_outbox',
          'app_local_row_state',
        });
        final previous = snapshot.priorOperations['$childTable:$childId'];
        expect(previous, isNotNull);

        // Capture on the writable session too: snapshots are bound to a session.
        final editable = await AggregateEditSnapshot.capture(
          session,
          displayedRows: {'$table:$id': record},
          childTables: {childTable},
        );
        await editable.run(
          () => session.saveAggregate(
            type: type,
            id: id,
            fields: {...record, 'notes': '本次修改'},
            children: [
              AggregateChildInput(
                table: childTable,
                id: childId,
                mutation: MutationKind.update,
                fields: {...child, 'quantity': 2},
              ),
            ],
          ),
        );
        final payload = await fixture.lastPayload();
        expect(payload.fields.keys, contains('notes'));
        expect(payload.fields, isNot(contains('created_at')));
        expect(payload.children[childTable]?.single.fields['quantity'], 2);
        expect(
          payload.children[childTable]?.single.fields,
          isNot(contains('created_at')),
        );
        expect(
          payload.expectedRows.values.every(
            (version) => version.operationId == previous,
          ),
          isTrue,
        );
        expect(payload.dependencies, contains(previous));
      });
    }

    test('患者表单打开后同一行再次离线修改，旧表单保存被拒绝', () async {
      final id = await fixture.createPatient();
      final row = (await cache.query('patients')).single;
      final snapshot = await AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patients:$id': row},
      );
      await session.saveAggregate(
        type: CommandType.patientSave,
        id: id,
        fields: {'name': '另一处修改'},
      );
      final before = (await cache.query('app_local_outbox')).length;
      await expectLater(
        snapshot.run(
          () => session.saveAggregate(
            type: CommandType.patientSave,
            id: id,
            fields: {'name': '旧表单输入'},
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
      expect((await cache.query('patients')).single['name'], '另一处修改');
      expect(await cache.query('app_local_outbox'), hasLength(before));
    });

    test('后台拉取了其他设备的新版本，保存仍使用表单原版本并报告冲突', () async {
      fixture.transport.disconnected = false;
      session.offline = false;
      final id = await fixture.createPatient();
      final row = (await cache.query('patients')).single;
      final snapshot = await AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patients:$id': row},
      );
      final primary = fixture.transport.delegate;
      await primary.database.transaction((txn) async {
        await txn.update(
          'patients',
          {'name': '其他设备修改'},
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.rawUpdate(
          'UPDATE app_sync_meta SET current_revision = current_revision + 1',
        );
        await txn.rawUpdate(
          'UPDATE app_sync_row_state SET revision = (SELECT current_revision FROM app_sync_meta) WHERE table_name = ? AND record_id = ?',
          ['patients', id],
        );
      });
      expect((await session.synchronize()).ok, isTrue);
      expect((await cache.query('patients')).single['name'], '其他设备修改');
      await expectLater(
        snapshot.run(
          () => session.saveAggregate(
            type: CommandType.patientSave,
            id: id,
            fields: {'name': '旧表单输入'},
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
      expect(
        (await primary.database.query('patients')).single['name'],
        '其他设备修改',
      );
    });

    test('临时 ID 在表单打开前或打开后回传，仍能定位原快照', () async {
      final id = await fixture.createPatient();
      final row = (await cache.query('patients')).single;
      final before = await AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patients:$id': row},
      );
      fixture.transport.disconnected = false;
      session.offline = false;
      expect((await session.synchronize()).ok, isTrue);
      final actual = await session.resolvePatientId(id);
      expect(actual, greaterThan(0));
      expect(before.key('patients', actual), 'patients:$id');
      final after = await AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patients:$id': row},
      );
      expect(after.key('patients', actual), 'patients:$id');
      expect(after.revisions['patients:$id'], greaterThan(0));
      await after.run(
        () => session.saveAggregate(
          type: CommandType.patientSave,
          id: id,
          fields: {'name': '映射后修改'},
        ),
      );
      expect((await cache.query('patients')).single['name'], '映射后修改');
    });

    test('表单原始行被删除时报告冲突，不能静默采用新基准', () async {
      final id = await fixture.createPatient();
      final row = (await cache.query('patients')).single;
      await cache.delete('patients', where: 'id = ?', whereArgs: [id]);
      await expectLater(
        AggregateEditSnapshot.capture(
          session,
          displayedRows: {'patients:$id': row},
        ),
        throwsA(
          isA<SyncProtocolException>().having(
            (error) => error.code,
            'code',
            'version_conflict',
          ),
        ),
      );
    });

    test('快照只读图片元数据，不读取原图或缩略图二进制', () async {
      final patient = await fixture.createPatient();
      final id = await session.saveAggregate(
        type: CommandType.patientMaterialSave,
        fields: {
          'patient_id': patient,
          'description': '图片组',
          'created_at': _stamp,
          'updated_at': _stamp,
        },
        children: [
          AggregateChildInput(
            table: 'material_images',
            fields: {
              'image_data': Uint8List(1024 * 1024),
              'thumbnail_data': Uint8List(1024),
              'image_type': 'jpg',
              'created_at': _stamp,
            },
          ),
        ],
      );
      final row = (await cache.query('patient_materials')).single;
      final snapshot = await AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patient_materials:$id': row},
        childTables: {'material_images'},
      );
      final image =
          snapshot.rows.entries
              .singleWhere((entry) => entry.key.startsWith('material_images:'))
              .value;
      expect(image, isNot(contains('image_data')));
      expect(image, isNot(contains('thumbnail_data')));
      expect(image['image_type'], 'jpg');
    });
  });
}

const _stamp = '2026-10-26 09:00:00';

class _OutageStore implements PrimaryStore {
  _OutageStore(this.delegate);
  final SqlitePrimaryStore delegate;
  bool disconnected = false;
  @override
  Future<T> readCommitted<T>(Future<T> Function(PrimaryTransaction tx) action) {
    if (disconnected) throw const SocketException('explicit test outage');
    return delegate.readCommitted(action);
  }

  @override
  Future<T> repeatableRead<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) => delegate.repeatableRead(action);
}

class _Fixture {
  _Fixture(this.root, this.session, this.transport);
  final Directory root;
  final PatientSyncSession session;
  final _OutageStore transport;

  static Future<_Fixture> open() async {
    final root = await Directory.systemTemp.createTemp('scoped-edit-snapshot-');
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    await primary.ensureActor(1);
    await primary.database.close();
    final config = await Directory('${root.path}/config').create();
    await File('${config.path}/sync_profile_v2.json').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'device_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': 300,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': '${root.path}/primary.sqlite',
        'data_directory': '${root.path}/data',
      }),
    );
    SyncRuntime.instance.configurationRequiresRestart = false;
    final opened =
        await SyncSessionFactory.attachFromConfigDirectory(config.path)
            as PatientSyncSession;
    final transport = _OutageStore(opened.store as SqlitePrimaryStore);
    final session = PatientSyncSession(
      store: transport,
      cache: opened.cache,
      databaseUuid: opened.databaseUuid,
      deviceId: opened.deviceId,
      actorUserId: 1,
      registry: opened.registry,
      reconnectSeconds: 30,
    );
    await session.restoreLocalState();
    SyncRuntime.instance.bindSession(session);
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
    transport.disconnected = true;
    await session.enableEmergencyOffline();
    return _Fixture(root, session, transport);
  }

  PatientSyncSession reader(Database cache) => PatientSyncSession(
    store: session.store,
    cache: cache,
    databaseUuid: session.databaseUuid,
    deviceId: session.deviceId,
    actorUserId: 1,
    registry: session.registry,
    reconnectSeconds: 30,
  );

  Future<int> createPatient() => session.saveAggregate(
    type: CommandType.patientSave,
    fields: {
      'name': '测试患者',
      'gender': '男',
      'age': 30,
      'medical_record_number': 1,
      'first_visit_date': _stamp,
      'created_at': _stamp,
      'updated_at': _stamp,
    },
  );

  Future<int> createRecord(CommandType type) async {
    final purchase = type == CommandType.purchaseSave;
    final patient = purchase ? null : await createPatient();
    return session.saveAggregate(
      type: type,
      fields: {
        if (purchase) 'purchase_date': '2026-10-26' else 'patient_id': patient,
        'notes': '原备注',
        'created_at': _stamp,
        'updated_at': _stamp,
      },
      children: [
        AggregateChildInput(
          table: purchase ? 'purchase_items' : 'financial_items',
          fields: {
            if (purchase) 'material_name': '测试材料' else 'item_name': '测试收费',
            if (purchase) 'unit_price': '10.00' else 'item_price': '10.00',
            if (!purchase) ...{
              'processing_fee': '0.00',
              'charge_date': '2026-10-26',
            },
            'quantity': 1,
            'total_price': '10.00',
            'created_at': _stamp,
            'updated_at': _stamp,
          },
        ),
      ],
    );
  }

  Future<SyncPayload> lastPayload() async {
    final rows = await session.cache.query(
      'app_local_outbox',
      orderBy: 'local_seq DESC',
      limit: 1,
    );
    final command =
        jsonDecode(rows.single['payload_json'] as String)
            as Map<String, dynamic>;
    return SyncPayload.parse(command['payload']);
  }

  Future<void> close() async {
    await SyncRuntime.instance.releaseSession();
    await transport.delegate.database.close();
    await root.delete(recursive: true);
  }
}

class _CountingDatabase implements Database {
  _CountingDatabase(this.delegate);
  final Database delegate;
  int outboxReads = 0;
  final queries = <String>[];
  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) => delegate.transaction(
    (txn) => action(_CountingTransaction(txn, this)),
    exclusive: exclusive,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingTransaction implements Transaction {
  _CountingTransaction(this.delegate, this.owner);
  final Transaction delegate;
  final _CountingDatabase owner;
  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) {
    if (table == 'app_local_outbox') owner.outboxReads++;
    owner.queries.add(table);
    return delegate.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
