import 'dart:convert';
import 'dart:io';

import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/data_sources/financial_data_source.dart';
import 'package:dentist_app/data_sources/sqlite_purchase_data_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const stamp = '2026-10-22 09:00:00';
  late Directory root;
  late PatientSyncSession session;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    await SyncRuntime.instance.releaseSession();
    SyncRuntime.instance.configurationRequiresRestart = false;
    root = await Directory.systemTemp.createTemp('last-item-cleanup-');
    const uuid = 'abababababababababababababababab';
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.close();
    final config = await Directory('${root.path}/config').create();
    await File('${config.path}/sync_profile_v2.json').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd',
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': 30,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': '${root.path}/primary.sqlite',
        'data_directory': '${root.path}/data',
      }),
    );
    final attached = await SyncSessionFactory.attachFromConfigDirectory(
      config.path,
    );
    if (attached == null) throw StateError('测试会话未建立');
    session = attached;
    await session.recoverAfterAuthentication(1);
  });
  tearDown(() async {
    await SyncRuntime.instance.releaseSession();
    await root.delete(recursive: true);
  });

  Future<int> seed(bool purchase, int patient) => session.saveAggregate(
    type: purchase ? CommandType.purchaseSave : CommandType.financialSave,
    fields: {
      if (!purchase) 'patient_id': patient,
      if (purchase) 'purchase_date': '2026-10-22',
      'created_at': stamp,
      'updated_at': stamp,
    },
    children: [
      for (var index = 0; index < 2; index++)
        AggregateChildInput(
          table: purchase ? 'purchase_items' : 'financial_items',
          fields: {
            if (purchase) 'material_name': '材料$index',
            if (!purchase) 'item_name': '收费$index',
            'quantity': index + 1,
            if (purchase) 'unit_price': '10.00',
            if (!purchase) 'item_price': '10.00',
            'total_price': index == 0 ? '10.00' : '20.00',
            if (!purchase) 'processing_fee': '0.00',
            if (!purchase) 'charge_date': stamp,
            'created_at': stamp,
            'updated_at': stamp,
          },
        ),
    ],
  );
  for (final purchase in [false, true]) {
    final parent = purchase ? 'purchase_records' : 'financial_records';
    final child = purchase ? 'purchase_items' : 'financial_items';
    final column = purchase ? 'purchase_record_id' : 'financial_record_id';
    for (final offline in [false, true]) {
      test(
        '${purchase ? '采购' : '财务'} ${offline ? '离线重启回传' : '在线'}：非末条更新汇总，末条原子清理主单，保留其他记录',
        () async {
          if (offline) session.markOffline('test');
          final patient = await session.saveAggregate(
            type: CommandType.patientSave,
            fields: {
              'name': '测试患者',
              'age': 30,
              'gender': '男',
              'phone': '[]',
              'first_visit_date': '2026-10-22',
              'created_at': stamp,
              'updated_at': stamp,
            },
          );
          final id = await seed(purchase, patient);
          final other = await seed(purchase, patient);
          final items = await session.cache.query(
            child,
            where: '$column = ?',
            whereArgs: [id],
            orderBy: 'quantity',
          );
          Future<bool> remove(int item) =>
              purchase
                  ? ReplicaPurchaseDataSource(
                    session,
                  ).deletePurchaseItemWithTotals(item, purchaseRecordId: id)
                  : ReplicaFinancialDataSource(
                    session,
                  ).deleteFinancialItem(item);
          expect(await remove(items.first['id'] as int), isTrue);
          final remaining = await session.cache.query(
            parent,
            where: 'id = ?',
            whereArgs: [id],
          );
          expect(remaining.single['total_quantity'], 2);
          if (purchase) expect(remaining.single['total_amount'], 20);
          expect(await remove(items.last['id'] as int), isTrue);
          expect(
            await session.cache.query(parent, where: 'id = ?', whereArgs: [id]),
            isEmpty,
          );
          expect(
            await session.cache.query(
              child,
              where: '$column = ?',
              whereArgs: [id],
            ),
            isEmpty,
          );
          expect(
            await session.cache.query(
              parent,
              where: 'id = ?',
              whereArgs: [other],
            ),
            hasLength(1),
          );
          expect(await session.cache.query('patients'), hasLength(1));
          if (offline) {
            await SyncRuntime.instance.releaseSession();
            final reopened = await SyncSessionFactory.attachFromConfigDirectory(
              '${root.path}/config',
            );
            if (reopened == null) throw StateError('测试会话未重新建立');
            session = reopened;
            final synced = await session.recoverAfterAuthentication(1);
            expect(synced.ok, isTrue, reason: synced.message);
            expect(await session.pendingTasks(), isEmpty);
          }
          final primary = await openDatabase(
            '${root.path}/primary.sqlite',
            readOnly: true,
            singleInstance: false,
          );
          try {
            final actualId = await session.resolveRowId(parent, id);
            final actualOther = await session.resolveRowId(parent, other);
            expect(
              await primary.query(
                parent,
                where: 'id = ?',
                whereArgs: [actualId],
              ),
              isEmpty,
            );
            expect(
              await primary.query(
                child,
                where: '$column = ?',
                whereArgs: [actualId],
              ),
              isEmpty,
            );
            expect(
              await primary.query(
                parent,
                where: 'id = ?',
                whereArgs: [actualOther],
              ),
              hasLength(1),
            );
          } finally {
            await primary.close();
          }
        },
      );
    }

    test('${purchase ? '采购' : '财务'} 独立 SQLite：最后明细删除回滚保护', () async {
      final db = await openDatabase(
        '${root.path}/standalone.sqlite',
        singleInstance: false,
      );
      try {
        await db.execute(
          'CREATE TABLE $parent(id INTEGER PRIMARY KEY, total_quantity INTEGER, total_amount REAL)',
        );
        await db.execute(
          'CREATE TABLE $child(id INTEGER PRIMARY KEY, $column INTEGER, quantity INTEGER, total_price REAL)',
        );
        await db.insert(parent, {
          'id': 1,
          'total_quantity': 3,
          'total_amount': 30,
        });
        await db.insert(child, {
          'id': 1,
          column: 1,
          'quantity': 1,
          'total_price': 10,
        });
        await db.insert(child, {
          'id': 2,
          column: 1,
          'quantity': 2,
          'total_price': 20,
        });
        Future<bool> remove(int item) =>
            purchase
                ? SqlitePurchaseDataSource(
                  db,
                ).deletePurchaseItemWithTotals(item, purchaseRecordId: 1)
                : SqliteFinancialDataSource(db).deleteFinancialItem(item);
        expect(await remove(1), isTrue);
        expect((await db.query(parent)).single['total_quantity'], 2);
        await db.execute(
          "CREATE TRIGGER block_parent_delete BEFORE DELETE ON $parent BEGIN SELECT RAISE(ABORT, 'test rollback'); END",
        );
        await expectLater(remove(2), throwsA(isA<DatabaseException>()));
        expect(await db.query(child), hasLength(1));
        expect(await db.query(parent), hasLength(1));
        await db.execute('DROP TRIGGER block_parent_delete');
        expect(await remove(2), isTrue);
        expect(await db.query(parent), isEmpty);
        expect(await remove(999), isFalse);
      } finally {
        await db.close();
      }
    });
  }
}
