import 'package:sqflite/sqflite.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../services/data_sync/sync_session_factory.dart';
import '../../../services/data_sync/sync_structure_inspector.dart';
import '../../../services/data_sync/sync_table_registry.dart';
import '../../../services/data_sync/structure_report.dart';
import '../../../models/database_structure_log.dart';
import 'database_structure_detection_service.dart';

/// Opens diagnostic handles only. Never initializes or switches business Providers.
class DatabaseStructureCheckService {
  Future<DatabaseStructureCheckResult> checkDatabaseStructure(
      DatabaseTargetInfo target) async {
    try {
      final current = await DatabaseTargets.resolve(target.target,
          standalonePath: target.location);
      if (current.identity != target.identity ||
          current.location != target.location) {
        throw StateError('目标配置已变化，请重新选择');
      }
      if (!target.available) throw StateError(target.unavailable ?? '目标不可用');
      final inspector = SyncStructureInspector(SyncTableRegistry.instance);
      final StructureReport report;
      if (target.target == BackupTarget.mysqlPrimary) {
        final connection = await SyncSessionFactory.connectExplicitMysql(
            await SyncSessionFactory.configuredMysqlTarget(
                requireSelected: false));
        try {
          report = await inspector.diagnoseMysql(connection,
              expectedUuid: target.identity.split(':').last);
        } finally {
          await connection.close();
        }
      } else {
        final db = await openDatabase(target.location,
            readOnly: true, singleInstance: false);
        try {
          report = await inspector.diagnoseSqlite(db,
              replica: target.target == BackupTarget.mysqlReplica);
        } finally {
          await db.close();
        }
      }
      final now = DateTime.now();
      final result = <String, dynamic>{
        ...report.resultMap(),
        'dataSourceType': target.target.label,
        'location': target.location,
        'detectionTime': now.toIso8601String(),
      };
      await DatabaseStructureDetectionService()
          .saveDatabaseStructureLog(DatabaseStructureLog(
              dataSourceType: target.target.value,
              detectionTime: now,
              status: !report.completed
                  ? 'error'
                  : report.issues.isEmpty
                      ? 'success'
                      : 'warning',
              requiredTables: report.tables.length,
              missingTables: result['missingTables'] as int,
              structureChanges: 0,
              errors: report.issues.map((item) => item.description).toList(),
              details: result,
              summary: '${target.target.label}：${report.summary}'));
      return DatabaseStructureCheckResult(
          success: report.completed,
          errorMessage: report.completed ? null : report.summary,
          checkResult: result);
    } catch (_) {
      return DatabaseStructureCheckResult(
          success: false,
          errorMessage: '检测未完成，请检查该目标的文件、连接和访问权限。未创建或修改数据库。',
          checkResult: null);
    }
  }
}

class DatabaseStructureCheckResult {
  DatabaseStructureCheckResult(
      {required this.success,
      required this.errorMessage,
      required this.checkResult});
  final bool success;
  final String? errorMessage;
  final Map<String, dynamic>? checkResult;
}
