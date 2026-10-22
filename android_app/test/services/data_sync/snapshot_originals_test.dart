import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dentist_app/features/patients/services/patient_image_repository.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_nullable_migration.dart';
import 'package:dentist_app/services/data_sync/snapshot_budget_settings.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _stamp = '2026-10-21 09:00:00';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(() async {
    SnapshotBudgetSettings.debugBytesOverride = null;
    await SyncRuntime.instance.releaseSession();
  });

  test('超出快照预算只下缩略图；全屏按需取回原图并写回；离线返回空；预算内分批写入', () async {
    final root = await Directory.systemTemp.createTemp('android-originals-');
    addTearDown(() async {
      await SyncRuntime.instance.releaseSession();
      try {
        await root.delete(recursive: true);
      } on FileSystemException {
        // Windows may still hold the SQLite handle briefly.
      }
    });
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    SyncRuntime.instance.configurationRequiresRestart = false;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.close();
    final config = Directory('${root.path}/config')..createSync();
    File('${config.path}/sync_profile_v2.json').writeAsStringSync(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': 300,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': '${root.path}/primary.sqlite',
        'data_directory': '${root.path}/data',
      }),
    );
    final session =
        await SyncSessionFactory.attachFromConfigDirectory(config.path)
            as PatientSyncSession;
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
    final patient = await session.createPatient({
      'name': '原图',
      'gender': '男',
      'age': 31,
      'phone': '13800001111',
      'doctor': '医生',
      'medical_record_number': 4401,
      'first_visit_date': '2026-10-01 09:00:00',
      'created_at': _stamp,
      'updated_at': _stamp,
      'total_cost': '0',
    });
    final original = Uint8List.fromList(List.generate(4096, (i) => i % 251));
    for (var i = 0; i < 2; i++) {
      await session.saveAggregate(
        type: CommandType.patientMaterialSave,
        fields: {
          'patient_id': patient,
          'description': '组$i',
          'created_at': _stamp,
          'updated_at': _stamp,
        },
        children: [
          AggregateChildInput(
            table: 'material_images',
            fields: {
              'image_data': original,
              'thumbnail_data': Uint8List.fromList([9, 8, 7]),
              'image_type': 'jpg',
              'created_at': _stamp,
            },
          ),
        ],
      );
    }
    SnapshotBudgetSettings.debugBytesOverride = 5000;
    await session.downloadPrimarySnapshot();
    expect(session.lastSnapshotIncludedOriginals, isFalse);
    var images = await session.readRows('material_images');
    expect(images.every((r) => r['image_data'] == null), isTrue);
    final id = images.first['id'] as int;
    final repository = PatientImageRepository.session(session);
    session.markOffline('test');
    expect(await repository.loadFullImage(id), isNull);
    session.offline = false;
    expect(await repository.loadFullImage(id), original);
    images = await session.readRows('material_images');
    expect(images.firstWhere((r) => r['id'] == id)['image_data'], original);
    SnapshotBudgetSettings.debugBytesOverride = 10 * 1024 * 1024;
    await session.downloadPrimarySnapshot();
    expect(session.lastSnapshotIncludedOriginals, isTrue);
    images = await session.readRows('material_images');
    expect(
      images.every((r) => (r['image_data'] as List).length == 4096),
      isTrue,
    );
  });

  test('旧缓存 image_data NOT NULL 自动迁移为可空，数据与索引保留', () async {
    final registry = SyncTableRegistry.instance;
    final table = registry.require('material_images');
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(registry.createTableSql(table, replica: false));
    await db.execute('CREATE INDEX idx_t ON material_images (material_id)');
    await db.insert('material_images', {
      'id': 7,
      'material_id': 1,
      'image_data': Uint8List.fromList([1, 2]),
      'image_type': 'jpg',
      'created_at': _stamp,
    });
    expect(await migrateReplicaNullableColumns(db, registry), [
      'material_images',
    ]);
    final info = await db.rawQuery('PRAGMA table_info(material_images)');
    expect(info.firstWhere((r) => r['name'] == 'image_data')['notnull'], 0);
    expect((await db.query('material_images')).single['image_data'], [1, 2]);
    final indexes = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='material_images'",
    );
    expect(indexes.map((r) => r['name']), contains('idx_t'));
    expect(await migrateReplicaNullableColumns(db, registry), isEmpty);
    await db.close();
  });

  group('冲突搁置与处理', () {
    late Directory root;
    late PatientSyncSession a;
    late int p;
    late int q;

    Future<Map<String, Object?>> master(int id) async {
      final db = await databaseFactoryFfi.openDatabase(
        '${root.path}/primary.sqlite',
      );
      try {
        return (await db.query(
          'patients',
          where: 'id = ?',
          whereArgs: [id],
        )).single;
      } finally {
        await db.close();
      }
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('android-conflict-');
      const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      SyncRuntime.instance.configurationRequiresRestart = false;
      final primary = await SqlitePrimaryStore.open(
        path: '${root.path}/primary.sqlite',
        databaseUuid: uuid,
      );
      await primary.ensureActor(1);
      await primary.database.close();
      final config = Directory('${root.path}/config')..createSync();
      File('${config.path}/sync_profile_v2.json').writeAsStringSync(
        jsonEncode({
          'profile_version': 2,
          'selected_source': 'mysql_primary',
          'mysql_database_uuid': uuid,
          'device_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          'actor_user_id': 1,
          'mysql_reconnect_interval_seconds': 300,
          'primary_kind': 'sqlite_surrogate',
          'primary_sqlite_path': '${root.path}/primary.sqlite',
          'data_directory': '${root.path}/data',
        }),
      );
      a =
          await SyncSessionFactory.attachFromConfigDirectory(config.path)
              as PatientSyncSession;
      expect((await a.recoverAfterAuthentication(1)).ok, isTrue);
      Map<String, Object?> fields(String name, int number) => {
        'name': name,
        'gender': '男',
        'age': 31,
        'phone': '13800001111',
        'doctor': '医生',
        'medical_record_number': number,
        'first_visit_date': '2026-10-01 09:00:00',
        'created_at': _stamp,
        'updated_at': _stamp,
        'total_cost': '0',
      };
      p = await a.createPatient(fields('原名', 5501));
      q = await a.createPatient(fields('另一位', 5502));
      // 模拟其他设备：直接在主库改同一行并推进版本。
      final db = await databaseFactoryFfi.openDatabase(
        '${root.path}/primary.sqlite',
      );
      await db.transaction((txn) async {
        await txn.update(
          'patients',
          {'name': '主库改'},
          where: 'id = ?',
          whereArgs: [p],
        );
        await txn.rawUpdate(
          'UPDATE app_sync_meta SET current_revision = current_revision + 1',
        );
        await txn.rawUpdate(
          'UPDATE app_sync_row_state SET revision = '
          '(SELECT current_revision FROM app_sync_meta) '
          "WHERE table_name = 'patients' AND record_id = ?",
          [p],
        );
      });
      await db.close();
      a.markOffline('test');
      await a.updatePatient(p, {'name': '本机改'});
      await a.updatePatient(p, {'phone': '13900000000'});
      await a.updatePatient(q, {'name': '另一位改'});
      a.offline = false;
      final result = await a.synchronize();
      expect(result.ok, isTrue, reason: result.message);
    });

    tearDown(() async {
      await SyncRuntime.instance.releaseSession();
      try {
        await root.delete(recursive: true);
      } on FileSystemException {
        // Windows may still hold the SQLite handle briefly.
      }
    });

    test('冲突搁置后其他行照常提交，同一行等待，本机内容保留', () async {
      expect(a.openConflicts, 1);
      expect((await master(q))['name'], '另一位改');
      expect((await master(p))['name'], '主库改');
      final item = (await a.listOpenConflicts()).single;
      expect(item.title, '患者「本机改」');
      expect(item.waiting, 1);
      final name = item.differences.firstWhere((d) => d.column == 'name');
      expect([name.label, name.master, name.local], ['姓名', '主库改', '本机改']);
    });

    test('用主库的：丢弃同一行后续任务并改用主库数据', () async {
      final op = (await a.listOpenConflicts()).single.operationId;
      expect((await a.resolveUseMaster(op)).ok, isTrue);
      expect(a.openConflicts, 0);
      expect(await a.pendingTasks(), isEmpty);
      final local = (await a.readRows(
        'patients',
      )).firstWhere((r) => r['id'] == p);
      expect([local['name'], local['phone']], ['主库改', '13800001111']);
    });

    test('用本机的：覆盖主库并放行后续任务', () async {
      final op = (await a.listOpenConflicts()).single.operationId;
      expect((await a.resolveUseLocal(op)).ok, isTrue);
      expect(a.openConflicts, 0);
      final row = await master(p);
      expect([row['name'], row['phone']], ['本机改', '13900000000']);
    });
  });
}
