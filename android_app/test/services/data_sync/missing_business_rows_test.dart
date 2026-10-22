import 'dart:io';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
Map<String, Object?> material(String name) => {
  'material_name': name,
  'material_type': '其他',
  'unit': '支',
  'default_price': 1.0,
  'stock_quantity': 3,
  'min_stock': 0,
  'created_at': '2026-10-22 10:00:00',
  'updated_at': '2026-10-22 10:00:00',
};
void main() {
  late Directory root;
  late SqlitePrimaryStore primary;
  late PatientSyncSession writer;
  late PatientSyncSession reader;
  late int missingId;
  late int validId;
  final registry = SyncTableRegistry.instance;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('missing-sync-');
    primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    writer = PatientSyncSession(
      store: primary,
      cache: await ReplicaDatabaseFactory(
        registry,
      ).createEmpty('${root.path}/writer.sqlite'),
      databaseUuid: uuid,
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    reader = PatientSyncSession(
      store: primary,
      cache: await ReplicaDatabaseFactory(
        registry,
      ).createEmpty('${root.path}/reader.sqlite'),
      databaseUuid: uuid,
      deviceId: 'cccccccccccccccccccccccccccccccc',
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    SyncRuntime.instance.configurationRequiresRestart = false;
    await writer.publishInitialSnapshot();
    await reader.publishInitialSnapshot();
    await reader.recoverAfterAuthentication(1);
    missingId = await writer.saveAggregate(
      type: CommandType.materialSave,
      fields: material('缺失材料'),
    );
    validId = await writer.saveAggregate(
      type: CommandType.materialSave,
      fields: material('正常材料'),
    );
    await primary.database.delete(
      'materials',
      where: 'id = ?',
      whereArgs: [missingId],
    );
  });
  tearDown(() async {
    await reader.cache.close();
    await writer.close();
    await root.delete(recursive: true);
  });

  test('增量和全量隔离缺失行；物理删除孤立索引后，其他设备全量重建清理旧数据', () async {
    reader.blockedMessage = legacyMissingRowMessage;
    expect((await reader.synchronize()).ok, isTrue);
    expect(reader.blockedMessage, isNull);
    var missing = await reader.listMissingRows();
    expect(missing.single.id, missingId);
    expect(await reader.cursor(), await writer.cursor());
    expect(
      await reader.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [validId],
      ),
      hasLength(1),
    );
    await reader.cache.close();
    reader = PatientSyncSession(
      store: primary,
      cache: await ReplicaDatabaseFactory(
        registry,
      ).openExisting('${root.path}/reader.sqlite'),
      databaseUuid: uuid,
      deviceId: 'cccccccccccccccccccccccccccccccc',
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    await reader.restoreLocalState();
    expect((await reader.listMissingRows()).single.id, missingId);
    await reader.recoverAfterAuthentication(1);
    await expectLater(
      reader.saveAggregate(
        type: CommandType.materialSave,
        id: missingId,
        fields: {'material_name': '不得写回'},
      ),
      throwsA(
        isA<SyncProtocolException>().having(
          (e) => e.code,
          'code',
          'missing_business_row',
        ),
      ),
    );
    final normal = await reader.saveAggregate(
      type: CommandType.materialSave,
      fields: material('后续正常上传'),
    );
    expect(
      await primary.database.query(
        'materials',
        where: 'id = ?',
        whereArgs: [normal],
      ),
      hasLength(1),
    );
    await reader.downloadPrimarySnapshot();
    missing = await reader.listMissingRows();
    expect(missing.single.id, missingId);
    expect(reader.blockedMessage, isNull);
    final before =
        (await primary.database.query(
              'app_sync_meta',
            )).single['current_revision']
            as int;
    await reader.deleteMissingIndexes(missing);
    expect(await reader.listMissingRows(), isEmpty);
    final state = (await primary.database.query(
      'app_sync_row_state',
      where: 'table_name = ? AND record_id = ?',
      whereArgs: ['materials', missingId],
    ));
    expect(state, isEmpty);
    expect(
      await primary.database.query(
        'app_sync_row_state',
        where: 'table_name = ? AND record_id = ?',
        whereArgs: ['materials', validId],
      ),
      hasLength(1),
    );
    await writer.recoverAfterAuthentication(1);
    await writer.converge();
    expect(
      await writer.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [missingId],
      ),
      hasLength(1),
    );
    await writer.downloadPrimarySnapshot();
    expect(
      await writer.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [missingId],
      ),
      isEmpty,
    );
    expect(
      await writer.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [validId],
      ),
      hasLength(1),
    );
    expect(
      await primary.database.query(
        'app_sync_receipts',
        where: 'decision_revision = ?',
        whereArgs: [before + 1],
      ),
      hasLength(1),
    );
  });

  test('初次全量拉取也不受缺失行影响，并保留异常供管理员确认', () async {
    await reader.cache.close();
    reader = PatientSyncSession(
      store: primary,
      cache: await ReplicaDatabaseFactory(
        registry,
      ).createEmpty('${root.path}/new-reader.sqlite'),
      databaseUuid: uuid,
      deviceId: 'dddddddddddddddddddddddddddddddd',
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    await reader.publishInitialSnapshot();
    expect(reader.snapshotComplete, isTrue);
    expect((await reader.listMissingRows()).single.id, missingId);
    expect(
      await reader.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [validId],
      ),
      hasLength(1),
    );
  });

  test('确认后业务行已恢复则拒绝删除索引；再次同步恢复本机记录并清除异常', () async {
    await reader.converge();
    final confirmed = await reader.listMissingRows();
    await primary.database.insert('materials', {
      'id': missingId,
      ...material('已恢复的材料'),
    });
    await expectLater(
      reader.deleteMissingIndexes(confirmed),
      throwsA(
        isA<SyncProtocolException>().having(
          (e) => e.code,
          'code',
          'version_conflict',
        ),
      ),
    );
    await reader.converge();
    expect(await reader.listMissingRows(), isEmpty);
    expect(
      (await reader.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [missingId],
      )).single['material_name'],
      '已恢复的材料',
    );
  });

  test('AI 配置只有版本没有内容时，全量不能当作未配置而遗漏异常', () async {
    final revision =
        (await primary.database.query(
              'app_sync_meta',
            )).single['current_revision']
            as int;
    await primary.database.insert('app_sync_row_state', {
      'table_name': 'ai_provider_settings',
      'record_id': 900,
      'revision': revision + 1,
      'is_deleted': 0,
    });
    await primary.database.update('app_sync_meta', {
      'current_revision': revision + 1,
    });
    await reader.downloadPrimarySnapshot();
    final missing = await reader.listMissingRows();
    expect(missing.map((row) => row.table), contains('ai_provider_settings'));
    expect(reader.blockedMessage, isNull);
    expect(await reader.cursor(), revision + 1);
    expect(
      await reader.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [validId],
      ),
      hasLength(1),
    );
  });

  test('版本未推进的手动删行能被设置核对发现；不写主库，恢复业务行后清除异常', () async {
    await primary.database.insert('materials', {
      'id': missingId,
      ...material('原业务数据'),
    });
    await reader.converge();
    final cursorBefore = await reader.cursor();
    final metaBefore = await primary.database.query('app_sync_meta');
    final receiptsBefore = await primary.database.query('app_sync_receipts');
    await primary.database.delete(
      'materials',
      where: 'id = ?',
      whereArgs: [missingId],
    );
    await reader.converge();
    expect(await reader.listMissingRows(), isEmpty);
    await reader.inspectMissingRows();
    expect((await reader.listMissingRows()).single.id, missingId);
    expect(await reader.cursor(), cursorBefore);
    expect(await primary.database.query('app_sync_meta'), metaBefore);
    expect(await primary.database.query('app_sync_receipts'), receiptsBefore);
    expect(
      await primary.database.query(
        'materials',
        where: 'id = ?',
        whereArgs: [missingId],
      ),
      isEmpty,
    );
    expect(
      await reader.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [validId],
      ),
      hasLength(1),
    );
    await primary.database.insert('materials', {
      'id': missingId,
      ...material('已恢复业务数据'),
    });
    await reader.inspectMissingRows();
    expect(await reader.listMissingRows(), isEmpty);
    expect(
      (await reader.cache.query(
        'materials',
        where: 'id = ?',
        whereArgs: [missingId],
      )).single['material_name'],
      '已恢复业务数据',
    );
  });

  test('主库核对管理员身份，普通医生不得删除版本索引', () async {
    await reader.converge();
    final confirmed = await reader.listMissingRows();
    await primary.database.update('users', {'role': 'doctor'}, where: 'id = 1');
    await expectLater(
      reader.deleteMissingIndexes(confirmed),
      throwsA(
        isA<SyncProtocolException>().having(
          (e) => e.code,
          'code',
          'permission_denied',
        ),
      ),
    );
    expect((await reader.listMissingRows()).single.id, missingId);
  });

  test('删除索引后写回执失败，索引与全局版本全部回滚，异常仍保留', () async {
    await reader.converge();
    final before =
        (await primary.database.query(
          'app_sync_meta',
        )).single['current_revision'];
    final receipts = (await primary.database.query('app_sync_receipts')).length;
    await primary.database.execute("""
      CREATE TRIGGER reject_missing_marker BEFORE INSERT ON app_sync_receipts
      BEGIN SELECT RAISE(ABORT, 'test-refuse-marker'); END
    """);
    await expectLater(
      reader.deleteMissingIndexes(await reader.listMissingRows()),
      throwsA(isA<DatabaseException>()),
    );
    expect(
      (await primary.database.query(
        'app_sync_meta',
      )).single['current_revision'],
      before,
    );
    expect(
      (await primary.database.query('app_sync_receipts')).length,
      receipts,
    );
    expect((await reader.listMissingRows()).single.id, missingId);
    expect(
      await primary.database.query(
        'app_sync_row_state',
        where: 'table_name = ? AND record_id = ?',
        whereArgs: ['materials', missingId],
      ),
      hasLength(1),
    );
  });
}
