import 'dart:convert';
import 'dart:io';
import 'package:dentist_app/utils/datetime_formatter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/models/financial_item.dart';
import 'package:dentist_app/models/financial_record.dart';
import 'package:dentist_app/models/purchase_item.dart';
import 'package:dentist_app/models/purchase_record.dart';
import 'package:dentist_app/providers/purchase_provider.dart';
import 'package:dentist_app/providers/financial_provider.dart';
import 'package:dentist_app/features/users/services/password_service.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('仅改患者地址不改变创建时间或等价旧日期原文', () async {
    final (session, root) = await _openAuditSession();
    try {
      final id = await session.saveAggregate(
        type: CommandType.patientSave,
        fields: replicaFields(
          session,
          'patients',
          Patient(
            name: '隔离患者',
            age: 40,
            gender: '男',
            phone: '',
            firstVisitDate: DateTime(2024, 3, 5),
            createdAt: DateTime(2022, 1, 2),
          ).toMap(),
        ),
      );
      final before = await session.readPatient(id);
      final snapshot = await AggregateEditSnapshot.capture(
        session,
        displayedRows: {'patients:$id': before!},
      );
      await snapshot.run(
        () => session.saveAggregate(
          type: CommandType.patientSave,
          id: id,
          fields: {
            'address': '明确改地址',
            'created_at': '2026-10-31 12:00:00',
            'first_visit_date': '2024/3/5 00:00:00',
          },
        ),
      );
      final after = await session.readPatient(id);
      expect(after?['first_visit_date'], before['first_visit_date']);
      expect(after?['created_at'], before['created_at']);
      expect(after?['address'], '明确改地址');
    } finally {
      await session.close();
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });
  for (final purchase in [true, false]) {
    test('${purchase ? '采购' : '收费'}追加和编辑一条明细，不改其他旧字段／原日期／NULL', () async {
      final (session, root) = await _openAuditSession();
      final purchases = PurchaseProvider();
      final financials = FinancialProvider();
      try {
        SyncRuntime.instance.session = session;
        final patient = await session.saveAggregate(
          type: CommandType.patientSave,
          fields: replicaFields(
            session,
            'patients',
            Patient(
              name: '隔离患者',
              age: 40,
              gender: '男',
              phone: '',
              firstVisitDate: DateTime(2024, 3, 5),
            ).toMap(),
          ),
        );
        final childTable = purchase ? 'purchase_items' : 'financial_items';
        final parentColumn =
            purchase ? 'purchase_record_id' : 'financial_record_id';
        final table = purchase ? 'purchase_records' : 'financial_records';
        final type =
            purchase ? CommandType.purchaseSave : CommandType.financialSave;
        final id = await session.saveAggregate(
          type: type,
          fields:
              purchase
                  ? {
                    'purchase_date': '2024-03-05',
                    'supplier': '隔离供应商',
                    'created_at': '2022-01-02 00:00:00',
                    'updated_at': '2022-01-02 00:00:00',
                  }
                  : {
                    'patient_id': patient,
                    'created_at': '2022-01-02 00:00:00',
                    'updated_at': '2022-01-02 00:00:00',
                  },
          children: [
            for (var n = 0; n < 2; n++)
              AggregateChildInput(
                table: childTable,
                fields:
                    purchase
                        ? {
                          'material_name': '原明细$n',
                          'quantity': 2,
                          'unit_price': 10.0,
                          'total_price': 20.0,
                          'unit': '',
                          'created_at': '2022-01-02 00:00:00',
                          'updated_at': '2022-01-02 00:00:00',
                        }
                        : {
                          'item_name': '原明细$n',
                          'quantity': 2,
                          'item_price': 10.0,
                          'total_price': 20.0,
                          'processing_fee': 0.0,
                          'charge_date': '2024-03-05',
                          'created_at': '2022-01-02 00:00:00',
                          'updated_at': '2022-01-02 00:00:00',
                        },
              ),
          ],
        );
        // 旧格式存在于主库；副本不是可以先行修改的业务写入目标。
        final primary = (session.store as SqlitePrimaryStore).database;
        await primary.update(
          childTable,
          {
            'created_at': '2022/1/2 00:00:00',
            'updated_at': '2022/1/2 00:00:00',
          },
          where: '$parentColumn = ?',
          whereArgs: [id],
        );
        final old = await session.cache.query(
          childTable,
          where: '$parentColumn = ?',
          whereArgs: [id],
          orderBy: 'id',
        );
        final rawOld = await primary.query(
          childTable,
          where: '$parentColumn = ?',
          whereArgs: [id],
          orderBy: 'id',
        );
        final first = old.first, second = old.last;

        Future<void> save(bool add) async {
          final rootRow =
              (await session.cache.query(
                table,
                where: 'id = ?',
                whereArgs: [id],
              )).single;
          final rows = await session.cache.query(
            childTable,
            where: '$parentColumn = ?',
            whereArgs: [id],
          );
          if (purchase) {
            final items = [for (final row in rows) PurchaseItem.fromMap(row)];
            final changed = [
              for (final item in items)
                !add && item.id == first['id']
                    ? item.copyWith(unitPrice: 99, totalPrice: 198)
                    : item,
            ];
            if (add) {
              changed.add(
                PurchaseItem(
                  purchaseRecordId: id,
                  materialName: '本次新增',
                  quantity: 1,
                  unitPrice: 1,
                  totalPrice: 1,
                ),
              );
            }
            await purchases.savePurchaseAggregate(
              PurchaseRecord.fromMap(rootRow).copyWith(notes: '只改主单备注'),
              changed,
            );
          } else {
            final items = [for (final row in rows) FinancialItem.fromMap(row)];
            final changed = [
              for (final item in items)
                !add && item.id == first['id']
                    ? item.copyWith(itemPrice: 99, totalPrice: 198)
                    : item,
            ];
            if (add) {
              changed.add(
                FinancialItem(
                  financialRecordId: id,
                  itemName: '本次新增',
                  quantity: 1,
                  itemPrice: 1,
                  totalPrice: 1,
                  processingFee: 0,
                  chargeDate: DateTime(2024, 3, 5),
                  createdAt: DateTime(2026, 10, 31),
                  updatedAt: DateTime(2026, 10, 31),
                ),
              );
            }
            await financials.saveFinancialAggregate(
              FinancialRecord.fromMap(rootRow).copyWith(notes: '只改主单备注'),
              changed,
            );
          }
        }

        await save(true);
        for (final original in rawOld) {
          expect(
            (await primary.query(
              childTable,
              where: 'id = ?',
              whereArgs: [original['id']],
            )).single,
            original,
            reason: '在线追加不能改写主库原始旧日期及其他明细',
          );
        }
        for (final original in old) {
          final row =
              (await session.cache.query(
                childTable,
                where: 'id = ?',
                whereArgs: [original['id']],
              )).single;
          expect(row, original, reason: '追加明细不得重写旧明细');
        }
        await save(false);
        expect(
          (await primary.query(
            childTable,
            where: 'id = ?',
            whereArgs: [rawOld.last['id']],
          )).single,
          rawOld.last,
        );
        expect(
          (await primary.query(
            childTable,
            where: 'id = ?',
            whereArgs: [rawOld.first['id']],
          )).single['created_at'],
          rawOld.first['created_at'],
        );
        final other =
            (await session.cache.query(
              childTable,
              where: 'id = ?',
              whereArgs: [second['id']],
            )).single;
        expect(other, second);
        final changed =
            (await session.cache.query(
              childTable,
              where: 'id = ?',
              whereArgs: [first['id']],
            )).single;
        for (final entry in first.entries) {
          if (!{
            purchase ? 'unit_price' : 'item_price',
            'total_price',
            'updated_at',
          }.contains(entry.key)) {
            if (entry.key == 'created_at') {
              expect(
                DateTimeFormatter.fromStored(changed[entry.key]),
                DateTimeFormatter.fromStored(entry.value),
                reason: entry.key,
              );
            } else {
              expect(changed[entry.key], entry.value, reason: entry.key);
            }
          }
        }
      } finally {
        purchases.dispose();
        financials.dispose();
        await session.close();
        await SyncRuntime.instance.releaseSession();
        await root.delete(recursive: true);
      }
    });
  }
}

Future<(PatientSyncSession, Directory)> _openAuditSession() async {
  final root = await Directory.systemTemp.createTemp('dental-history-audit-');
  const uuid = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
  const device = 'ffffffffffffffffffffffffffffffff';
  SyncRuntime.instance.configurationRequiresRestart = false;
  final primary = await SqlitePrimaryStore.open(
    path: '${root.path}/primary.sqlite',
    databaseUuid: uuid,
  );
  await primary.ensureActor(1);
  await primary.database.update(
    'users',
    {'password': PasswordService().hashPassword('audit-test-password')},
    where: 'id = ?',
    whereArgs: [1],
  );
  await primary.database.close();
  final config = await Directory('${root.path}/config').create();
  await File('${config.path}/sync_profile_v2.json').writeAsString(
    jsonEncode({
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': uuid,
      'device_id': device,
      'actor_user_id': 1,
      'mysql_reconnect_interval_seconds': 300,
      'primary_kind': 'sqlite_surrogate',
      'primary_sqlite_path': '${root.path}/primary.sqlite',
      'data_directory': '${root.path}/data',
    }),
  );
  final session =
      (await SyncSessionFactory.attachFromConfigDirectory(config.path))!;
  await session.recoverAfterAuthentication(1);
  return (session, root);
}
