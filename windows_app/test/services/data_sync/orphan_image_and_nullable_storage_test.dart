import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app_windows/data_sources/sqlite_patient_data_source.dart';
import 'package:dentist_app_windows/data_sources/sqlite_material_data_source.dart';
import 'package:dentist_app_windows/data_sources/sqlite_user_data_source.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app_windows/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app_windows/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  late Directory root;
  late PatientSyncSession session;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('orphan-null-storage-');
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
        path: '${root.path}/primary.sqlite', databaseUuid: uuid);
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(registry)
        .createEmpty('${root.path}/cache.sqlite');
    session = PatientSyncSession(
        store: primary,
        cache: cache,
        databaseUuid: uuid,
        deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        actorUserId: 1,
        registry: registry,
        reconnectSeconds: 30);
    await session.publishInitialSnapshot();
  });
  tearDown(() async {
    await session.close();
    await root.delete(recursive: true);
  });
  test('无关联图片可以按 ID 读取，保存和关联删除明确拒绝且不产生任务', () async {
    final row = {
      'id': 123,
      'material_id': null,
      'image_data': Uint8List.fromList([1, 2, 3]),
      'image_type': 'jpg',
      'file_size': 3,
      'created_at': '2026-10-01 09:00:00'
    };
    await session.cache.insert('material_images', row);
    final source = ReplicaPatientDataSource(session);
    final image = await source.getMaterialImage(123);
    if (image == null) fail('无关联图片仍应可读取');
    expect(image.materialId, isNull);
    expect(image.associationLabel, '未关联患者材料');
    expect(image.imageData, [1, 2, 3]);
    await expectLater(source.addMaterialImage(image), throwsStateError);
    await expectLater(source.updateMaterialImage(image), throwsStateError);
    await expectLater(
        source.deleteMaterialImage(123), throwsA(isA<SyncProtocolException>()));
    final standalone = SqlitePatientDataSource(session.cache);
    await expectLater(standalone.updateMaterialImage(image), throwsStateError);
    expect(await session.cache.query('app_local_outbox'), isEmpty);
    expect((await session.cache.query('material_images')).single['material_id'],
        isNull);
  });
  test('独立 SQLite 编辑材料和用户名称保留原 NULL 资料', () async {
    await session.cache.insert('materials', {
      'id': 1,
      'material_name': '旧名称',
      'material_type': '其他',
      'material_code': null,
      'description': null,
      'supplier': null,
      'unit': null,
      'default_price': '0',
      'stock_quantity': 0,
      'min_stock': 0,
      'created_at': '2026-10-01 09:00:00',
      'updated_at': '2026-10-01 09:00:00'
    });
    final materialSource = SqliteMaterialDataSource(session.cache);
    final material =
        MaterialInfo.fromMap((await session.cache.query('materials')).single);
    expect(
        await materialSource
            .updateMaterial(material.copyWith(materialName: '新名称')),
        isTrue);
    final row = (await session.cache.query('materials')).single;
    for (final field in ['material_code', 'description', 'supplier', 'unit']) {
      expect(row[field], isNull, reason: field);
    }
    await session.cache.update(
        'users', {'doctor': null, 'avatar': null, 'module_permissions': null},
        where: 'id = ?', whereArgs: [1]);
    final userSource = SqliteUserDataSource(session.cache);
    final user = User.fromMap((await session.cache.query('users')).single);
    expect(await userSource.updateUser(user.copyWith(username: 'new-name')),
        isTrue);
    final saved = (await session.cache.query('users')).single;
    for (final field in ['doctor', 'avatar', 'module_permissions']) {
      expect(saved[field], isNull, reason: field);
    }
  });
}
