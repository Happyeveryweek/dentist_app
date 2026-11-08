import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../utils/app_paths.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'patient_sync_session.dart';
import 'mysql_replica_path.dart';

enum BackupTarget {
  mysqlPrimary('mysql_primary', 'MySQL 主库', 'JSON 归档与 manifest'),
  mysqlReplica(
      'mysql_replica', 'MySQL 专属 SQLite 副本', 'SQLite 与 manifest，含未回传数据'),
  sqliteStandalone('sqlite_standalone', '独立 SQLite', '完整 SQLite 一致性备份');

  const BackupTarget(this.value, this.label, this.format);
  final String value;
  final String label;
  final String format;
  static BackupTarget? parse(Object? raw) {
    for (final target in values) {
      if (target.value == raw) return target;
    }
    return null;
  }
}

class DatabaseTargetInfo {
  const DatabaseTargetInfo(
      this.target, this.location, this.identity, this.unavailable);
  final BackupTarget target;
  final String location;
  final String identity;
  final String? unavailable;
  bool get available => unavailable == null;
}

/// Resolve saved identities only; never reads a page's unsaved form values.
class DatabaseTargets {
  static Future<void> selectStandaloneFile(String file) async {
    if (!await File(file).exists()) throw StateError('所选独立文件不存在，不会创建空库');
    final store = SyncConfigurationStore(AppPaths.configDirectory);
    final raw = await store.read();
    if (raw == null || raw['selected_source'] != 'mysql_primary') {
      throw StateError('独立模式更换正在使用的文件，请到数据源配置保存并重启');
    }
    final db = await openDatabase(file, readOnly: true, singleInstance: false);
    try {
      if ((await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'app_local_%'"))
          .isNotEmpty) {
        throw StateError('这是 MySQL 专属副本，不能作为独立 SQLite');
      }
      if ((await db.rawQuery(
                  "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('users','patients')"))
              .length !=
          2) {
        throw StateError('所选文件缺少患者或用户表');
      }
    } finally {
      await db.close();
    }
    // This only identifies the independent maintenance target. MySQL remains selected.
    await store.write(
        {...raw, 'standalone_sqlite_path': p.normalize(p.absolute(file))});
  }

  static Future<DatabaseTargetInfo> resolve(BackupTarget target,
      {String standalonePath = ''}) async {
    final raw = await SyncConfigurationStore(AppPaths.configDirectory).read();
    if (target == BackupTarget.sqliteStandalone) {
      final saved = raw?['standalone_sqlite_path'];
      final file = saved is String && saved.isNotEmpty ? saved : standalonePath;
      final normalized = file.isEmpty ? '' : p.normalize(p.absolute(file));
      return DatabaseTargetInfo(
          target,
          normalized,
          '${target.value}:${Platform.isWindows ? normalized.toLowerCase() : normalized}',
          normalized.isEmpty
              ? '尚未选择独立 SQLite 文件'
              : !await File(normalized).exists()
                  ? '所选文件不存在，不会自动创建'
                  : null);
    }
    final uuid = raw?['mysql_database_uuid'];
    if (uuid is! String) {
      return DatabaseTargetInfo(target, '', '', '尚未配置主库身份');
    }
    validateHexId(uuid, 'database_uuid');
    if (target == BackupTarget.mysqlPrimary) {
      final mysql = raw?['mysql'];
      final valid = mysql is Map &&
          mysql['host'] is String &&
          mysql['database'] is String &&
          mysql['port'] is int &&
          mysql['user'] is String;
      final location =
          valid ? '${mysql['host']}:${mysql['port']}/${mysql['database']}' : '';
      return DatabaseTargetInfo(target, location, '${target.value}:$uuid',
          location.isEmpty ? '尚未配置 MySQL 连接' : null);
    }
    final session = SyncRuntime.instance.session;
    final directory = raw?['data_directory'];
    final mysql = raw?['mysql'];
    final databaseName = mysql is Map ? mysql['database'] : null;
    final file = session is PatientSyncSession && session.databaseUuid == uuid
        ? session.cache.path
        : directory is String
            ? await resolveMysqlReplicaPath(
                dataDirectory: directory,
                databaseUuid: uuid,
                databaseName: databaseName is String ? databaseName : null)
            : '';
    return DatabaseTargetInfo(target, file, '${target.value}:$uuid',
        file.isEmpty || !await File(file).exists() ? '专属副本尚未创建' : null);
  }
}
