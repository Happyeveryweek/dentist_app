import 'dart:io';
import 'dart:typed_data';

import 'package:dentist_app_windows/services/data_sync/data_source_coordinator.dart';
import 'package:dentist_app_windows/services/data_sync/local_outbox_store.dart';
import 'package:dentist_app_windows/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app_windows/services/data_sync/restore_guard.dart';
import 'package:dentist_app_windows/services/data_sync/schema_migration_service.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('空缓存没有用户和患者，预检不会创建缺失文件', () async {
    final directory = await Directory.systemTemp.createTemp('replica_cache_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/cache.sqlite';
    final factory = ReplicaDatabaseFactory(SyncTableRegistry.instance);
    final database = await factory.createEmpty(path);
    addTearDown(database.close);
    final users =
        (await database.rawQuery('SELECT COUNT(*) AS count FROM users'))
            .single['count'] as int;
    final patients =
        (await database.rawQuery('SELECT COUNT(*) AS count FROM patients'))
            .single['count'] as int;
    expect(users, 0);
    expect(patients, 0);
    final missing = '${directory.path}/missing.sqlite';
    expect(
      () => factory.openPreflightReadOnly(missing),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(File(missing).existsSync(), isFalse);
    await database.insert('patients', {
      'id': 1,
      'name': '空数量',
      'gender': '男',
      'first_visit_date': '2026-10-18 09:00:00',
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    });
    await database.insert('financial_records', {
      'id': 1,
      'patient_id': 1,
      'notes': null,
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
      'total_quantity': 0,
    });
    await database.insert('financial_items', {
      'id': 1,
      'financial_record_id': 1,
      'item_name': '未填数量',
      'item_price': 1,
      'quantity': null,
      'total_price': 1,
      'charge_date': '2026-10-18',
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
      'processing_fee': 0,
      'payment_method': null,
    });
    await database.insert('purchase_items', {
      'id': 1,
      'purchase_record_id': null,
      'material_id': null,
      'material_name': '未关联',
      'quantity': null,
      'unit_price': 1,
      'total_price': 1,
      'unit': null,
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    });
    await database.insert('material_images', {
      'id': 1,
      'material_id': null,
      'image_data': Uint8List.fromList([1, 2, 3]),
      'thumbnail_data': null,
      'image_type': 'jpg',
      'file_size': null,
      'thumbnail_size': null,
      'original_name': null,
      'created_at': '2026-10-18 09:00:00',
      'has_thumbnail': null,
      'image_path': null,
    });
    final purchase = await database.query('purchase_items');
    final image = await database.query('material_images');
    expect(purchase.single['quantity'], isNull);
    expect(purchase.single['purchase_record_id'], isNull);
    expect(image.single['material_id'], isNull);
    expect(image.single['file_size'], isNull);
    expect(image.single['has_thumbnail'], isNull);
    final financial = await database.query('financial_items');
    expect(financial.single['quantity'], isNull);
  });

  test('临时 ID 映射在延迟外键检查下保持父子关系', () async {
    final directory = await Directory.systemTemp.createTemp('replica_map_');
    addTearDown(() => directory.delete(recursive: true));
    final database = await ReplicaDatabaseFactory(SyncTableRegistry.instance)
        .createEmpty('${directory.path}/cache.sqlite');
    addTearDown(database.close);
    await database.insert('patients', {
      'id': -1,
      'name': '离线患者',
      'gender': '女',
      'first_visit_date': '2026-10-18 09:00:00',
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    });
    await database.insert('appointments', {
      'id': -2,
      'patient_id': -1,
      'appointment_date': '2026-10-25 09:00:00',
      'appointment_time': '09:00:00',
      'status': 'scheduled',
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    });
    final store = LocalOutboxStore(database, SyncTableRegistry.instance);
    await store.remapTemporaryId(
      table: 'patients',
      temporaryId: -1,
      serverId: 40,
      operationId: 'cccccccccccccccccccccccccccccccc',
    );
    final patient = await database.query('patients');
    final appointment = await database.query('appointments');
    expect(patient.single['id'], 40);
    expect(appointment.single['patient_id'], 40);
    expect(await database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('一致性备份使用 VACUUM INTO，而不是只复制主文件', () async {
    final directory = await Directory.systemTemp.createTemp('replica_backup_');
    addTearDown(() => directory.delete(recursive: true));
    final sourcePath = '${directory.path}/source.sqlite';
    final database = await ReplicaDatabaseFactory(SyncTableRegistry.instance)
        .createEmpty(sourcePath);
    await database.execute('PRAGMA journal_mode = WAL');
    await database.insert('patients', {
      'id': 1,
      'name': '备份患者',
      'gender': '男',
      'first_visit_date': '2026-10-18 09:00:00',
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    });
    final destination = '${directory.path}/backup.sqlite';
    await backupSqliteConsistently(database, destination);
    await database.close();
    final opened =
        await openDatabase(destination, readOnly: true, singleInstance: false);
    addTearDown(opened.close);
    final rows = await opened.query('patients');
    expect(rows.single['name'], '备份患者');
  });

  test('重连间隔只有一个计时器，异常值回退到 300 秒且不改原意以外的状态', () {
    final scheduler = RecordingScheduler();
    final coordinator = DataSourceCoordinator(scheduler: scheduler);
    coordinator.activateForIsolatedTest(
      databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    );
    expect(coordinator.generation, 1);
    expect(coordinator.moduleSources.toSet(), {'mysqlOnline'});
    coordinator.degradeToCache();
    expect(scheduler.lastDelay, const Duration(seconds: 300));
    coordinator.setReconnectInterval(1800, persistedKnown: true);
    expect(coordinator.reconnectSeconds, 1800);
    expect(scheduler.scheduled, 2);
    expect(
      () => coordinator.setReconnectInterval(15, persistedKnown: false),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(coordinator.reconnectSeconds, 300);
  });

  test('恢复守卫拒绝旧备份、未确认计划和跨设备缓存', () {
    final guard = RestoreGuard();
    final legacy = guard.evaluate(
      backup: BackupDescriptor(
        kind: BackupKind.legacyBusiness,
        manifestId: 'legacy_business',
        databaseUuid: null,
        deviceId: null,
        hashMatches: true,
        hasProtocolTables: false,
      ),
      plan: RestorePlan(
        confirmed: true,
        targetKind: BackupKind.mysqlPrimary,
        targetUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        targetDeviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        activeTasks: 0,
        unfinishedRepair: false,
      ),
    );
    expect(legacy.allowWrite, isFalse);
    final unconfirmed = guard.evaluate(
      backup: BackupDescriptor(
        kind: BackupKind.mysqlPrimary,
        manifestId: 'mysql_primary_sync_v1',
        databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        deviceId: null,
        hashMatches: true,
        hasProtocolTables: true,
      ),
      plan: RestorePlan(
        confirmed: false,
        targetKind: BackupKind.mysqlPrimary,
        targetUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        targetDeviceId: null,
        activeTasks: 0,
        unfinishedRepair: false,
      ),
    );
    expect(unconfirmed.allowWrite, isFalse);
    final otherDevice = guard.evaluate(
      backup: BackupDescriptor(
        kind: BackupKind.mysqlReplica,
        manifestId: 'mysql_replica_v1',
        databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        deviceId: 'dddddddddddddddddddddddddddddddd',
        hashMatches: true,
        hasProtocolTables: true,
      ),
      plan: RestorePlan(
        confirmed: true,
        targetKind: BackupKind.mysqlReplica,
        targetUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        targetDeviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        activeTasks: 0,
        unfinishedRepair: false,
      ),
    );
    expect(otherDevice.allowWrite, isFalse);
  });

  test('迁移脚本 dry-run 拒绝破坏性语句，且真实执行入口关闭', () {
    final directory = Directory(
      '${Directory.current.path}/../docs/migrations/mysql_primary_sync_v1',
    );
    final check = SchemaMigrationService().dryRun(directory);
    expect(check.passes, isTrue);
    expect(check.migrationId, 'mysql_primary_sync_v1');
    expect(
      SchemaMigrationService().executeAgainstRealDatabase,
      throwsA(isA<SyncProtocolException>()),
    );
  });
}
