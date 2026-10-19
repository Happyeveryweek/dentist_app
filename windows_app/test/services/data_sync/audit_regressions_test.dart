import 'dart:io';
import 'dart:typed_data';

import 'package:dentist_app_windows/services/data_sync/command_applier.dart';
import 'package:dentist_app_windows/services/data_sync/data_source_coordinator.dart';
import 'package:dentist_app_windows/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/mysql_command_executor.dart';
import 'package:dentist_app_windows/services/data_sync/schema_migration_service.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app_windows/services/database_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const databaseUuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  MemoryPrimaryStore store() {
    final value = MemoryPrimaryStore(databaseUuid: databaseUuid);
    value.putRow('users', 1, {
      'username': 'admin',
      'email': 'admin@example.com',
      'doctor': '测试医生',
      'password': 'pbkdf2_sha256\$1\$aa\$bb',
      'role': 'admin',
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
      'avatar': null,
      'module_permissions': null,
      'image_data': null,
    });
    return value;
  }

  MysqlCommandExecutor executor(MemoryPrimaryStore value) {
    return MysqlCommandExecutor(
      store: value,
      applier: CommandApplier(SyncTableRegistry.instance),
      databaseUuid: databaseUuid,
    );
  }

  test('更新命令缺少根行基准时拒绝，不读取最新版本代替', () async {
    final current = store();
    current.putRow('financial_records', 4, {
      'patient_id': 1,
      'notes': '旧',
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
      'total_quantity': 0,
    });
    expect(
      () => executor(current).execute(
        _command(
          type: CommandType.financialSave,
          operationId: '12121212121212121212121212121212',
          rootRef: 'server:financial_records:4',
          mutation: MutationKind.update,
          fields: {'notes': '新'},
        ),
      ),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.message,
          'message',
          contains('缺少根行编辑基准'),
        ),
      ),
    );
    final rows =
        await current.readCommitted((tx) => tx.listRows('financial_records'));
    expect(rows.single['notes'], '旧');
  });

  test('编辑收费单不能修改另一张收费单的明细', () async {
    final current = store();
    current.putRow('financial_records', 4, _record(4));
    current.putRow('financial_records', 5, _record(5));
    current.putRow('financial_items', 9, {
      'financial_record_id': 5,
      'item_name': '属于乙',
      'item_price': '10.00',
      'quantity': 1,
      'total_price': '10.00',
      'charge_date': '2026-10-18',
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
      'processing_fee': '0.00',
      'payment_method': null,
    });
    expect(
      () => executor(current).execute(
        _command(
          type: CommandType.financialSave,
          operationId: '23232323232323232323232323232323',
          rootRef: 'server:financial_records:4',
          mutation: MutationKind.update,
          fields: {'notes': '甲'},
          expectedRows: {
            'server:financial_records:4': 1,
            'server:financial_items:9': 1,
          },
          children: {
            'financial_items': [
              ChildMutation(
                ref: 'server:financial_items:9',
                mutationKind: MutationKind.update,
                fields: {'item_name': '被篡改'},
              ),
            ],
          },
        ),
      ),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.message,
          'message',
          contains('不属于当前聚合'),
        ),
      ),
    );
    final items =
        await current.readCommitted((tx) => tx.listRows('financial_items'));
    expect(items.single['item_name'], '属于乙');
  });

  test('材料组携带图片时子命令读取同一二进制仓库', () async {
    final current = store();
    current.putRow('patients', 3, {
      'name': '患者',
      'gender': '男',
      'first_visit_date': '2026-10-18 09:00:00',
      'created_at': '2026-10-18 09:00:00',
      'updated_at': '2026-10-18 09:00:00',
    });
    final bytes = Uint8List.fromList([9, 8, 7, 6]);
    final hash = sha256Hex(bytes);
    final engine = MysqlCommandExecutor(
      store: current,
      applier: CommandApplier(SyncTableRegistry.instance),
      databaseUuid: databaseUuid,
      readBlob: (blobHash, length) async =>
          blobHash == hash && length == bytes.length ? bytes : null,
    );
    await engine.execute(
      _command(
        type: CommandType.patientMaterialSave,
        operationId: '34343434343434343434343434343434',
        rootRef: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:patient_materials:-1',
        mutation: MutationKind.create,
        fields: {
          'patient_id': 3,
          'description': '一组',
          'created_at': '2026-10-18 09:00:00',
          'updated_at': '2026-10-18 09:00:00',
        },
        children: {
          'material_images': [
            ChildMutation(
              ref: 'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:material_images:-2',
              mutationKind: MutationKind.create,
              fields: {
                'image_data': {'sha256': hash, 'length': bytes.length},
                'thumbnail_data': null,
                'image_type': 'jpg',
                'file_size': bytes.length,
                'thumbnail_size': null,
                'original_name': 'a.jpg',
                'created_at': '2026-10-18 09:00:00',
                'has_thumbnail': 0,
                'image_path': null,
              },
            ),
          ],
        },
      ),
    );
    final images =
        await current.readCommitted((tx) => tx.listRows('material_images'));
    expect(images.single['image_data'], bytes);
    expect(images.single['material_id'], isNotNull);
  });

  test('删除患者材料组同时删除图片并留下双方墓碑', () async {
    final current = store();
    current.putRow('patient_materials', 6, {
      'patient_id': 3,
      'description': '组',
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
    });
    current.putRow('material_images', 7, {
      'material_id': 6,
      'image_data': Uint8List.fromList([1]),
      'thumbnail_data': null,
      'image_type': 'jpg',
      'file_size': 1,
      'thumbnail_size': null,
      'original_name': 'a.jpg',
      'created_at': '2026-01-01 00:00:00',
      'has_thumbnail': 0,
      'image_path': null,
    });
    final receipt = await executor(current).execute(
      _command(
        type: CommandType.patientMaterialDelete,
        operationId: '45454545454545454545454545454545',
        rootRef: 'server:patient_materials:6',
        mutation: MutationKind.delete,
        fields: const {},
        expectedRows: {'server:patient_materials:6': 1},
        expectedMembers: const ['server:material_images:7'],
      ),
    );
    expect(
        receipt.changedRows.map((row) => row.tableName),
        containsAll([
          'material_images',
          'patient_materials',
        ]));
    expect(
      await current.readCommitted((tx) => tx.listRows('patient_materials')),
      isEmpty,
    );
    expect(
      await current.readCommitted((tx) => tx.listRows('material_images')),
      isEmpty,
    );
  });

  test('五个重连间隔都要到点才触发，并且始终只有一个计时器', () {
    final clock = DeadlineScheduler();
    final coordinator = DataSourceCoordinator(scheduler: clock);
    coordinator.activateForIsolatedTest(databaseUuid: databaseUuid);
    coordinator.degradeToCache();
    for (final seconds in [300, 600, 1800, 3600, 21600]) {
      coordinator.setReconnectInterval(seconds, persistedKnown: true);
      expect(clock.activeTimers, 1);
      final fired = clock.fired;
      clock.elapse(Duration(seconds: seconds - 1));
      expect(clock.fired, fired);
      expect(coordinator.reconnectFired, fired);
      clock.elapse(const Duration(seconds: 1));
      expect(clock.fired, fired + 1);
      expect(coordinator.reconnectFired, fired + 1);
      expect(clock.activeTimers, 0);
    }
  });

  test('迁移排练会建表、识别重复和中断，并保持业务行不变', () {
    final directory = Directory(
      '${Directory.current.path}/../docs/migrations/mysql_primary_sync_v1',
    );
    final service = SchemaMigrationService();
    final patient = <String, Object?>{'id': 7, 'name': '甲'};
    final first = service.rehearse(
      directory,
      businessRows: {
        'patients': [patient],
      },
    );
    expect(first.catalog.tables.containsKey('app_sync_meta'), isTrue);
    expect(first.catalog.businessRows['patients']!.single['name'], '甲');
    expect(first.catalog.rowState.single['record_id'], 7);
    expect(patient['name'], '甲');

    final again = service.rehearse(
      directory,
      businessRows: {
        'patients': [patient],
      },
    );
    expect(again.catalog.meta!['current_revision'], 1);

    final partial = MigrationCatalog();
    final sql = File('${directory.path}/migration.sql').readAsStringSync();
    partial.applyPartial(sql, statementCount: 2);
    expect(partial.tables.length, 2);
    partial.applyScript('migration.sql', sql);
    expect(partial.tables.length, 5);
  });

  test('MySQL JSON 恢复在清空表之前被守卫拒绝', () async {
    final directory = await Directory.systemTemp.createTemp('restore_guard_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/backup.json')
      ..writeAsStringSync('{"patients": []}');
    final service = DatabaseBackupService(dataSourceType: 'mysql');
    expect(
      () => service.restoreFromBackup(file.path),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('恢复被拒绝'),
        ),
      ),
    );
  });

  test('固定哈希向量', () {
    final command = _command(
      type: CommandType.patientSave,
      operationId: 'abcdefabcdefabcdefabcdefabcdefab',
      rootRef: '',
      mutation: MutationKind.create,
      fields: {
        'address': '',
        'name': '牙齿',
        'phone': null,
      },
    );
    expect(
      command.payloadHash,
      '97b49f39b4d0a5fab4715dbaf4caf4f14cd95cbbd7d334c69fae60a00d02013b',
    );
  });
}

Map<String, Object?> _record(int id) => {
      'patient_id': 1,
      'notes': '旧',
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
      'total_quantity': 0,
      'id': id,
    };

SyncCommand _command({
  required CommandType type,
  required String operationId,
  required String rootRef,
  required MutationKind mutation,
  required Map<String, Object?> fields,
  Map<String, int> expectedRows = const {},
  Map<String, List<ChildMutation>> children = const {},
  List<String> expectedMembers = const [],
}) {
  return SyncCommand(
    protocolVersion: 1,
    databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    operationId: operationId,
    actorUserId: 1,
    commandType: type,
    payload: SyncPayload(
      schemaVersion: 1,
      rootRef: rootRef,
      mutationKind: mutation,
      fields: fields,
      children: children,
      expectedRows: {
        for (final entry in expectedRows.entries)
          entry.key: ExpectedVersion.server(entry.value),
      },
      expectedMembers: expectedMembers,
      blobRefs: const [],
      dependencies: const [],
    ),
  );
}
