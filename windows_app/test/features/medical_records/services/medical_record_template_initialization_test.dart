import 'dart:io';

import 'package:dentist_app_windows/data_sources/sqlite_medical_record_data_source.dart';
import 'package:dentist_app_windows/features/medical_records/services/default_medical_record_templates.dart';
import 'package:dentist_app_windows/models/medical_record_template.dart';
import 'package:dentist_app_windows/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app_windows/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FailOnceSource extends SqliteMedicalRecordDataSource {
  _FailOnceSource(super.database);
  bool failNextChild = true;
  @override
  Future<int> createTemplate(MedicalRecordTemplate template) {
    if (template.parentName != null && failNextChild) {
      failNextChild = false;
      throw StateError('isolated failure');
    }
    return super.createTemplate(template);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  late Directory root;
  late Database db;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('disease-seed-');
    db = await ReplicaDatabaseFactory(SyncTableRegistry.instance)
        .createEmpty('${root.path}/local.sqlite');
  });
  tearDown(() async {
    await SyncRuntime.instance.releaseSession();
    await db.close();
    await root.delete(recursive: true);
  });

  test('独立 SQLite 补齐三类父子模板，重复执行不覆盖修改和停用项', () async {
    final source = SqliteMedicalRecordDataSource(db);
    await source.createTemplate(MedicalRecordTemplate(
        category: MedicalRecordTemplateCategory.dentalDisease,
        name: '龋齿',
        description: '自定义说明',
        isActive: false));
    await source.createTemplate(MedicalRecordTemplate(
        category: MedicalRecordTemplateCategory.allergy, name: '自定义过敏'));
    final preserved = await db.query('medical_record_templates');
    final defaults = DefaultMedicalRecordTemplates.getAllDefaultTemplates();
    final inactiveChildren = defaults
        .where((t) =>
            t.category == MedicalRecordTemplateCategory.dentalDisease &&
            t.parentName == '龋齿')
        .length;
    final first = await source.initializeDefaultTemplates();
    expect(first.success, isTrue);
    expect(first.skipped, 1 + inactiveChildren);
    expect(first.added, defaults.length - 1 - inactiveChildren);
    for (final original in preserved) {
      expect(
          (await db.query('medical_record_templates',
                  where: 'id = ?', whereArgs: [original['id']]))
              .single,
          original);
    }
    final second = await source.initializeDefaultTemplates();
    expect(second.added, 0);
    expect(second.skipped, defaults.length);
    expect(await db.query('medical_record_templates'),
        hasLength(defaults.length + 1 - inactiveChildren));
    expect((await db.query('app_local_outbox')), isEmpty);
  });

  test('中断保留成功项，重试补齐且没有重复', () async {
    final source = _FailOnceSource(db);
    final first = await source.initializeDefaultTemplates();
    expect(first.added, 1);
    expect(first.failed, greaterThan(0));
    final second = await source.initializeDefaultTemplates();
    expect(second.success, isTrue);
    expect(second.skipped, 1);
    expect(
        await db.query('medical_record_templates'),
        hasLength(
            DefaultMedicalRecordTemplates.getAllDefaultTemplates().length));
  });

  test('副本通过统一命令写替身主库、登记版本和回执，重复补充不再发命令', () async {
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final store = await SqlitePrimaryStore.open(
        path: '${root.path}/primary.sqlite', databaseUuid: uuid);
    await store.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(SyncTableRegistry.instance)
        .createEmpty('${root.path}/replica.sqlite');
    final session = PatientSyncSession(
        store: store,
        cache: cache,
        databaseUuid: uuid,
        deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        actorUserId: 1,
        registry: SyncTableRegistry.instance,
        reconnectSeconds: 30);
    SyncRuntime.instance.bindSession(session);
    await session.publishInitialSnapshot();
    await session.recoverAfterAuthentication(1);
    final source = ReplicaMedicalRecordDataSource(session);
    final result = await source.initializeDefaultTemplates();
    expect(result.success, isTrue);
    final remote = await store.database.query('medical_record_templates');
    final local = await cache.query('medical_record_templates');
    expect(local, remote);
    expect(remote.length,
        DefaultMedicalRecordTemplates.getAllDefaultTemplates().length);
    final receipts = await store.database.query('app_sync_receipts');
    expect(receipts.length, result.added);
    expect(await session.pendingTasks(), isEmpty);
    final again = await source.initializeDefaultTemplates();
    expect(again.added, 0);
    expect(await store.database.query('app_sync_receipts'),
        hasLength(receipts.length));
  });
}
