import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../utils/app_paths.dart';
import 'database_targets.dart';
import 'patient_sync_session.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'sync_session_factory.dart';
import 'target_backup_service.dart';

class ReplicaStructureRebuild {
  Future<void> preflight(DatabaseTargetInfo info) async {
    if (info.target != BackupTarget.mysqlReplica || !info.available) throw StateError('副本文件不可用');
    final current = await DatabaseTargets.resolve(BackupTarget.mysqlReplica);
    if (current.identity != info.identity || current.location != info.location) throw StateError('副本目标已变化，请重新检测');
    final raw = await SyncConfigurationStore(AppPaths.configDirectory).read();
    final db = await openDatabase(info.location, readOnly: true, singleInstance: false);
    try {
      final state = await db.query('app_local_sync_state');
      if (state.length != 1 || state.single['database_uuid'] != raw?['mysql_database_uuid'] ||
          state.single['device_id'] != raw?['device_id'] ||
          state.single['protocol_version'] != protocolVersion || state.single['schema_version'] != schemaVersion) {
        throw StateError('副本身份无法确认，禁止重建');
      }
      final tasks = await db.query('app_local_outbox', columns: ['status','local_applied','database_uuid','device_id']);
      if (tasks.any((row) => !outboxStatuses.contains(row['status']) ||
          !const [0,1].contains(row['local_applied']) || row['database_uuid'] != state.single['database_uuid'] ||
          row['device_id'] != state.single['device_id'])) {
        throw StateError('任务状态或身份异常，禁止覆盖');
      }
      if ((await db.query('app_local_conflicts', where: 'resolution IS NULL', limit: 1)).isNotEmpty) {
        throw StateError('仍有未处理冲突，禁止重建');
      }
      // Missing or unreadable tables throw: they are never treated as empty.
      if ((await db.query('app_local_outbox', where: activeOutboxWhere, limit: 1)).isNotEmpty ||
          (await db.query('app_local_repairs', where: "phase != 'completed'", limit: 1)).isNotEmpty) {
        throw StateError('仍有未回传任务或未完成恢复，禁止重建');
      }
    } finally { await db.close(); }
  }

  Future<String> rebuild(DatabaseTargetInfo info) => SyncRuntime.instance.enqueue(() async {
    await preflight(info);
    final raw = await SyncConfigurationStore(AppPaths.configDirectory).read();
    if (raw == null) throw StateError('主库配置不可用');
    final source = await SyncSessionFactory.configuredMysqlTarget();
    final workspace = await Directory(p.join(File(info.location).parent.path, 'rebuild_${newSyncHexId()}')).create();
    final profile = SyncProfileV2.parse(jsonEncode({...raw, 'data_directory': workspace.path,
      'mysql': {'host': source.host, 'port': source.port, 'database': source.database,
        'user': source.user, 'password': source.password}}));
    // Build beside the original. Any download failure leaves the original untouched.
    final candidate = await SyncSessionFactory.openProfile(profile);
    final candidatePath = candidate.cache.path;
    await candidate.close();
    await preflight(info);
    final original = File(info.location);
    final preserved = '${original.path}.before_rebuild_${newSyncHexId()}';
    SyncRuntime.instance.coordinator.stopReconnect();
    final session = SyncRuntime.instance.session;
    if (session is PatientSyncSession) await session.close();
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = true;
    SyncRuntime.instance.configurationRequiresRestart = true;
    SyncRuntime.instance.notifyStatusChanged();
    await TargetBackupService.prepareClosedFileForReplacement(info.location);
    await original.rename(preserved);
    try {
      await File(candidatePath).rename(info.location);
    } catch (_) {
      if (!await File(info.location).exists()) await File(preserved).rename(info.location);
      rethrow;
    }
    return preserved;
  });
}
