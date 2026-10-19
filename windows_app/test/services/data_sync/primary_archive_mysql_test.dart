import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/services/data_sync/mysql_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/mysql_command_executor.dart';
import 'package:dentist_app_windows/services/data_sync/command_applier.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/services/data_sync/primary_archive_service.dart';
import 'package:dentist_app_windows/services/data_sync/sync_structure_inspector.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/isolated_sync_test_environment.dart';
import 'isolated_test_mysql.dart';

void main() {
  test('完整主库逻辑备份与只读结构检测，不修改测试库，篡改文件即拒绝', () async {
    final db = await IsolatedTestMysql.open();
    final root = await Directory.systemTemp.createTemp('primary-archive-test-');
    try {
      final actor = (await db.query('SELECT id FROM users WHERE username = ?', [IsolatedSyncTestEnvironment.username])).single['id'] as int;
      final before = (await db.query('SELECT current_revision FROM app_sync_meta WHERE singleton_id = 1')).single[0];
      final service = PrimaryArchiveService(actorUserId: actor);
      final target = await IsolatedSyncTestEnvironment.readTarget();
      final file = await service.backup(target, IsolatedTestMysql.databaseUuid, root.path);
      final archive = await service.inspect(file);
      expect((archive['tables'] as List).map((r) => (r as Map)['name']).toList(), service.tables);
      final issues = await SyncStructureInspector(SyncTableRegistry.instance).inspectMysql(db.connection);
      expect(issues, isEmpty);
      expect((await db.query('SELECT current_revision FROM app_sync_meta WHERE singleton_id = 1')).single[0], before);
      // A valid confirmation must never permit targeting the current database.
      await expectLater(service.restoreToEmptyIsolatedDatabase(filePath:file,target:target,activeSource:target,
        typedConfirmation:'RESTORE ${target.database}'), throwsA(isA<SyncProtocolException>()));
      final raw = jsonDecode(await File(file).readAsString()) as Map<String,dynamic>;
      raw['database_uuid'] = 'dddddddddddddddddddddddddddddddd';
      await File(file).writeAsString(jsonEncode(raw));
      await expectLater(service.inspect(file), throwsA(isA<SyncProtocolException>()));
    } finally { await db.close(); await root.delete(recursive:true); }
  }, skip: Platform.environment['DENTIST_ENABLE_ISOLATED_MYSQL'] != '1');
  test('经授权空隔离库完整恢复，业务 ID 保留并轮换 UUID，旧身份命令被拒绝', () async {
    const destination = 'dental_clinic_restore_test';
    final source = await IsolatedTestMysql.open();
    final root = await Directory.systemTemp.createTemp('primary-restore-test-');
    try {
      final actor = (await source.query('SELECT id FROM users WHERE username = ?', [IsolatedSyncTestEnvironment.username])).single['id'] as int;
      final target = await IsolatedSyncTestEnvironment.readTarget();
      final existing = await source.connection.query('SELECT SCHEMA_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = ?', [destination]);
      if (existing.isEmpty) await source.connection.query('CREATE DATABASE `dental_clinic_restore_test` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci');
      final restoredTarget = SyncMysqlTarget(host:target.host,port:target.port,user:target.user,password:target.password,database:destination);
      final service = PrimaryArchiveService(actorUserId:actor);
      final file = await service.backup(target,IsolatedTestMysql.databaseUuid,root.path);
      final report = await service.restoreToEmptyIsolatedDatabase(filePath:file,target:restoredTarget,activeSource:target,
        typedConfirmation:'RESTORE $destination');
      final newUuid = report['new_database_uuid'] as String;
      expect(newUuid, isNot(IsolatedTestMysql.databaseUuid));
      final restored = await SyncSessionFactory.connectExplicitMysql(restoredTarget);
      try {
        final issues = await SyncStructureInspector(SyncTableRegistry.instance).inspectMysql(restored);
        expect(issues,isEmpty);
        final oldExecutor = MysqlCommandExecutor(store:MysqlPrimaryStore(connection:restored,registry:SyncTableRegistry.instance,
          databaseUuid:IsolatedTestMysql.databaseUuid,expectedDatabase:destination),applier:CommandApplier(SyncTableRegistry.instance),databaseUuid:IsolatedTestMysql.databaseUuid);
        final command = SyncCommand(protocolVersion:1,databaseUuid:IsolatedTestMysql.databaseUuid,deviceId:newSyncHexId(),operationId:newSyncHexId(),actorUserId:actor,
          commandType:CommandType.patientSave,payload:SyncPayload(schemaVersion:1,rootRef:'local:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:patients:-1',mutationKind:MutationKind.create,
          fields:const {},children:const {},expectedRows:const {},expectedMembers:const [],blobRefs:const [],dependencies:const []));
        await expectLater(oldExecutor.execute(command), throwsA(isA<SyncProtocolException>().having((e)=>e.code,'code','identity_mismatch')));
        expect((await source.query('SELECT database_uuid FROM app_sync_meta WHERE singleton_id = 1')).single[0],IsolatedTestMysql.databaseUuid);
        final output = Directory('../docs/verification');await output.create(recursive:true);
        final artifact = File('${output.path}/mysql_restore_$newUuid.json');
        await artifact.writeAsString(const JsonEncoder.withIndent('  ').convert({...report,'old_identity_rejected':true,'schema_differences':issues,
          'source_unchanged':true,'restored_database_retained':true}),flush:true);
        // No DROP or cleanup of the authorized restore database.
      } finally { await restored.close(); }
    } finally { await source.close();await root.delete(recursive:true); }
  }, skip: Platform.environment['DENTIST_ENABLE_EMPTY_RESTORE'] != '1');

}
