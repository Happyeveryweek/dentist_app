import 'package:sqflite/sqflite.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../services/data_sync/sync_session_factory.dart';
import '../../../services/data_sync/sync_structure_inspector.dart';
import '../../../services/data_sync/sync_table_registry.dart';
import '../../../services/data_sync/primary_archive_service.dart';
import '../../../services/data_sync/replica_database_factory.dart';
import '../../../models/database_structure_log.dart';
import 'database_structure_detection_service.dart';

/// Opens diagnostic handles only. Never initializes or switches business Providers.
class DatabaseStructureCheckService {
  Future<DatabaseStructureCheckResult> checkDatabaseStructure(
      DatabaseTargetInfo target) async {
    try {
      final current = await DatabaseTargets.resolve(target.target, standalonePath: target.location);
      if (current.identity != target.identity || current.location != target.location) throw StateError('目标配置已变化，请重新选择');
      if (!target.available) throw StateError(target.unavailable ?? '目标不可用');
      final inspector = SyncStructureInspector(SyncTableRegistry.instance);
      final List<String> issues;
      if (target.target == BackupTarget.mysqlPrimary) {
        final connection = await SyncSessionFactory.connectExplicitMysql(
            await SyncSessionFactory.configuredMysqlTarget(requireSelected: false));
        try { issues = await inspector.inspectMysql(connection, expectedUuid: target.identity.split(':').last); }
        finally { await connection.close(); }
      } else {
        final db = await openDatabase(target.location, readOnly: true, singleInstance: false);
        try {
          issues = target.target == BackupTarget.mysqlReplica
              ? await inspector.inspectSqlite(db, replica: true)
              : await inspector.inspectStandalone(db);
        } finally { await db.close(); }
      }
      final names = target.target == BackupTarget.sqliteStandalone
          ? inspector.standaloneDefinitions().keys.toSet()
          : {...SyncTableRegistry.instance.tables.map((t) => t.name),
              ...(target.target == BackupTarget.mysqlReplica
                  ? ReplicaDatabaseFactory.localTables : PrimaryArchiveService.protocolTables)};
      final count = names.length;
      final normal = names.where((name) => !issues.any((issue) =>
          issue.startsWith('$name.') || issue.startsWith('$name ') ||
          issue == '缺少表 $name' || issue == '缺少协议表 $name')).length;
      final now = DateTime.now();
      final result = <String, dynamic>{
        'dataSourceType': target.target.label, 'location': target.location,
        'detectionTime': now.toIso8601String(), 'requiredTables': count,
        'missingTables': issues.where((s) => s.startsWith('缺少')).length,
        'structureChanges': 0, 'errors': issues,
        'normalTables': normal,
        'details': {'readOnly': true, 'differences': issues}
      };
      await DatabaseStructureDetectionService().saveDatabaseStructureLog(
        DatabaseStructureLog(dataSourceType: target.target.value, detectionTime: now,
          status: issues.isEmpty ? 'success' : 'warning', requiredTables: count,
          missingTables: result['missingTables'] as int, structureChanges: 0,
          errors: issues, details: result, summary: '${target.target.label}：${issues.length} 项差异，只读检测'));
      return DatabaseStructureCheckResult(success: true, errorMessage: null, checkResult: result);
    } catch (_) {
      return DatabaseStructureCheckResult(success: false,
          errorMessage: '检测未完成，请检查该目标的文件、连接和访问权限。未创建或修改数据库。', checkResult: null);
    }
  }
}

class DatabaseStructureCheckResult {
  DatabaseStructureCheckResult({required this.success, required this.errorMessage, required this.checkResult});
  final bool success;
  final String? errorMessage;
  final Map<String, dynamic>? checkResult;
}
