import 'dart:io';
import 'dart:typed_data';

import 'package:dentist_app_windows/services/data_sync/isolated_sync_test_environment.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql1/mysql1.dart' show Blob;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'isolated_test_mysql.dart';

void main() {
  if (Platform.environment['DENTIST_ENABLE_ISOLATED_MYSQL'] != '1') {
    test('多模块真实 MySQL 验收需显式启用 dental_clinic_test', () {}, skip: true);
    return;
  }
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('真实 MySQL 多模块聚合、离线回传、金额、BLOB 和重复恢复', () async {
    final db = await IsolatedTestMysql.open();
    await IsolatedTestMysql.prepareFixture(db);
    final actor = (await db.query('SELECT id FROM users WHERE username = ?',
            [IsolatedSyncTestEnvironment.username]))
        .single['id'] as int;
    final root = await Directory.systemTemp.createTemp('aggregate-mysql-');
    final profile = SyncProfileV2(
        databaseUuid: IsolatedTestMysql.databaseUuid,
        deviceId: newSyncHexId(),
        actorUserId: actor,
        reconnectSeconds: 300,
        primaryKind: 'mysql',
        dataDirectory: root.path,
        mysql: await IsolatedSyncTestEnvironment.readTarget());
    const stamp = '2026-10-18 09:00:00';
    final suffix = newSyncHexId().substring(0, 12);
    final bytes = Uint8List.fromList([0, 255, 1, 2, 128]);
    try {
      final session = await SyncSessionFactory.openProfile(profile);
      SyncRuntime.instance.bindSession(session);
      expect((await session.recoverAfterAuthentication(actor)).ok, isTrue);
      final patient = await session.createPatient({
        'name': '聚合验收-$suffix',
        'gender': '男',
        'first_visit_date': stamp,
        'age': 30,
        'doctor': '会话医生',
        'created_at': stamp,
        'updated_at': stamp
      });
      final material =
          await session.saveAggregate(type: CommandType.materialSave, fields: {
        'material_name': '材料-$suffix',
        'material_type': '耗材',
        'unit': '盒',
        'default_price': '3.30',
        'stock_quantity': 0,
        'min_stock': 0,
        'created_at': stamp,
        'updated_at': stamp
      });
      expect(material, greaterThan(0));
      session.markOffline('synthetic client outage');
      final financial =
          await session.saveAggregate(type: CommandType.financialSave, fields: {
        'patient_id': patient,
        'created_at': stamp,
        'updated_at': stamp
      }, children: [
        const AggregateChildInput(table: 'financial_items', fields: {
          'item_name': '检查',
          'item_price': '10.50',
          'processing_fee': '0.50',
          'quantity': 2,
          'total_price': '21.00',
          'charge_date': '2026-10-18',
          'created_at': stamp,
          'updated_at': stamp
        })
      ]);
      final purchase =
          await session.saveAggregate(type: CommandType.purchaseSave, fields: {
        'purchase_date': '2026-10-18',
        'created_at': stamp,
        'updated_at': stamp
      }, children: [
        AggregateChildInput(table: 'purchase_items', fields: {
          'material_id': material,
          'material_name': '材料-$suffix',
          'quantity': 3,
          'unit_price': '3.30',
          'total_price': '9.90',
          'created_at': stamp,
          'updated_at': stamp
        })
      ]);
      final group = await session
          .saveAggregate(type: CommandType.patientMaterialSave, fields: {
        'patient_id': patient,
        'description': '图片-$suffix',
        'created_at': stamp,
        'updated_at': stamp
      }, children: [
        AggregateChildInput(table: 'material_images', fields: {
          'image_data': bytes,
          'thumbnail_data': bytes,
          'image_type': 'jpg',
          'file_size': bytes.length,
          'thumbnail_size': bytes.length,
          'created_at': stamp
        })
      ]);
      final record = await session
          .saveAggregate(type: CommandType.medicalRecordSave, fields: {
        'patient_id': patient,
        'record_number': 'R-$suffix',
        'record_date': '2026-10-18',
        'chief_complaint': '原文  检查',
        'created_at': stamp,
        'updated_at': stamp
      });
      final operations =
          (await session.pendingTasks()).map((r) => r['operation_id']).toList();
      expect(operations, hasLength(4));
      await SyncRuntime.instance.releaseSession();
      final restored = await SyncSessionFactory.openProfile(profile);
      SyncRuntime.instance.bindSession(restored);
      final result = await restored.recoverAfterAuthentication(actor);
      expect(result.ok, isTrue, reason: result.message);
      expect(await restored.pendingTasks(), isEmpty);
      final financialId =
          await restored.resolveRowId('financial_records', financial);
      final purchaseId =
          await restored.resolveRowId('purchase_records', purchase);
      final groupId = await restored.resolveRowId('patient_materials', group);
      final recordId =
          await restored.resolveRowId('patient_medical_records', record);
      expect(
          (await db.query(
                  'SELECT total_quantity FROM financial_records WHERE id = ?',
                  [financialId]))
              .single['total_quantity'],
          2);
      expect(
          (await db.query(
                  'SELECT CAST(total_amount AS CHAR) AS amount FROM purchase_records WHERE id = ?',
                  [purchaseId]))
              .single['amount'],
          '9.90');
      final image = (await db.query(
              'SELECT id, image_data, thumbnail_data FROM material_images WHERE material_id = ?',
              [groupId]))
          .single;
      final cached = (await restored.cache.query('material_images',
              where: 'id = ?', whereArgs: [image['id']]))
          .single;
      expect((image['image_data'] as Blob).toBytes(), bytes);
      expect((image['thumbnail_data'] as Blob).toBytes(), bytes);
      expect(cached['image_data'], bytes);
      expect(cached['thumbnail_data'], bytes);
      expect(
          (await restored.cache.query('patient_medical_records',
                  where: 'id = ?', whereArgs: [recordId]))
              .single['chief_complaint'],
          '原文  检查');
      for (final operation in operations) {
        expect(
            await db.query(
                'SELECT operation_id FROM app_sync_receipts WHERE operation_id = ? AND device_id = ?',
                [operation, profile.deviceId]),
            hasLength(1));
      }
      expect((await restored.synchronize()).ok, isTrue);
      expect(
          await db.query('SELECT id FROM material_images WHERE material_id = ?',
              [groupId]),
          hasLength(1));
    } finally {
      await SyncRuntime.instance.releaseSession();
      await db.close();
      await root.delete(recursive: true);
    }
  });
}
