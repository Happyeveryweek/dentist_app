import 'dart:io';
import '../../../utils/app_paths.dart';
import '../../../services/data_sync/sync_structure_inspector.dart';
import '../../../services/data_sync/sync_table_registry.dart';
import '../../../services/data_sync/sync_runtime.dart';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:mysql1/mysql1.dart';
import 'package:dentist_app_windows/models/database_structure_log.dart';
import 'package:dentist_app_windows/utils/datetime_formatter.dart';
import 'package:dentist_app_windows/utils/log_manager.dart';
import 'package:dentist_app_windows/models/data_source.dart';

/// 数据库结构检测服务
/// 负责检测和更新SQLite和MySQL数据库结构
class DatabaseStructureDetectionService {
  DatabaseStructureDetectionService({String? logFilePath})
      : _logFilePath = logFilePath;
  final String? _logFilePath;
  File get _logFile => File(_logFilePath ??
      '${AppPaths.logDirectory}/database_structure_checks_v2.json');
  Database? _database;
  MySqlConnection? _mysqlConnection;
  String _sqliteDbPath = '';

  Database? get database => _database;
  MySqlConnection? get mysqlConnection => _mysqlConnection;

  Database get _requireDatabase {
    final db = _database;
    if (db == null) {
      throw StateError('SQLite 数据库未初始化');
    }
    return db;
  }

  MySqlConnection get _requireMysqlConnection {
    final conn = _mysqlConnection;
    if (conn == null) {
      throw StateError('MySQL 连接未初始化');
    }
    return conn;
  }

  /// 设置数据库连接
  void setDatabaseConnection({
    Database? database,
    MySqlConnection? mysqlConnection,
  }) {
    _database = database;
    _mysqlConnection = mysqlConnection;
  }

  /// 设置SQLite数据库路径
  void setSqliteDbPath(String path) {
    _sqliteDbPath = path;
  }

  /// 初始化MySQL连接
  Future<void> initializeMySQLConnection(
      Map<String, dynamic> mysqlSettings) async {
    LogManager.i('DatabaseStructureDetectionService', '开始初始化MySQL连接用于结构检测');
    try {
      // 测试现有连接
      if (_mysqlConnection != null) {
        try {
          await _requireMysqlConnection.query('SELECT 1');

          return;
        } catch (e) {
          try {
            await _requireMysqlConnection.close();
          } catch (_) {}
          _mysqlConnection = null;
        }
      }

      _mysqlConnection = await MySqlConnection.connect(
        ConnectionSettings(
          host: mysqlSettings['host'],
          port: mysqlSettings['port'],
          db: mysqlSettings['database'],
          user: mysqlSettings['username'],
          password: mysqlSettings['password'],
        ),
      );

      // 设置字符集
      await _requireMysqlConnection.query("SET NAMES 'utf8mb4'");
      await _requireMysqlConnection
          .query("SET character_set_connection = 'utf8mb4'");
      await _requireMysqlConnection
          .query("SET character_set_results = 'utf8mb4'");

      LogManager.i('DatabaseStructureDetectionService', 'MySQL连接初始化成功');
    } catch (e) {
      LogManager.e('DatabaseStructureDetectionService', '初始化MySQL连接失败',
          error: e);
      rethrow;
    }
  }

  /// Historical API name retained for callers; detection is now strictly read-only.
  Future<Map<String, dynamic>> detectAndUpdateDatabaseStructure(
      {String? targetDataSource}) async {
    final source = targetDataSource ?? 'sqlite';
    final inspector = SyncStructureInspector(SyncTableRegistry.instance);
    final issues = source.isMySqlDataSource
        ? await inspector.inspectMysql(_requireMysqlConnection)
        : await inspector.inspectSqlite(_requireDatabase,
            replica: SyncRuntime.instance.session != null);
    return {
      'status': issues.isEmpty ? '只读检测通过，未修改数据库' : '发现结构差异，未修改数据库',
      'dataSourceType': source,
      'detectionTime': DateTimeFormatter.nowDbString(),
      'requiredTables': SyncTableRegistry.instance.tables.length,
      'missingTables': issues.where((s) => s.startsWith('缺少表')).length,
      'structureChanges': 0,
      'errors': issues,
      'details': {
        'readOnly': true,
        'differences': issues,
        'tablesCreated': <String>[],
        'tablesUpdated': <String>[]
      }
    };
  }

  Future<List<DatabaseStructureLog>> _readNewLogs() async {
    final file = _logFile;
    if (!await file.exists()) return [];
    final raw = jsonDecode(await file.readAsString());
    if (raw is! List) throw const FormatException('结构检测日志损坏，原文件保留');
    return [
      for (final row in raw)
        DatabaseStructureLog.fromMap(Map<String, dynamic>.from(row as Map))
    ];
  }

  Future<void> _writeNewLogs(List<DatabaseStructureLog> logs) async {
    final file = _logFile;
    await file.parent.create(recursive: true);
    final next = File('${file.path}.next');
    await next.writeAsString(
        jsonEncode(logs.map((log) => log.toMap()).toList()),
        flush: true);
    if (await file.exists()) await file.copy('${file.path}.previous');
    await next.rename(file.path);
  }

  Future<List<DatabaseStructureLog>> getDatabaseStructureLogs(
      {int limit = 50}) async {
    final logs = await _readNewLogs();
    Database? legacy = _database;
    var opened = false;
    try {
      if (_sqliteDbPath.isNotEmpty && await File(_sqliteDbPath).exists()) {
        legacy = await openDatabase(_sqliteDbPath,
            readOnly: true, singleInstance: false);
        opened = true;
      }
      if (legacy != null &&
          legacy.isOpen &&
          (await legacy.rawQuery(
                  "SELECT name FROM sqlite_master WHERE type='table' AND name='database_structure_logs'"))
              .isNotEmpty) {
        final rows = await legacy.query('database_structure_logs',
            orderBy: 'detection_time DESC', limit: limit);
        logs.addAll(rows.map((row) => DatabaseStructureLog.fromMap(row)));
      }
    } finally {
      if (opened) await legacy?.close();
    }
    logs.sort((a, b) => b.detectionTime.compareTo(a.detectionTime));
    return logs.take(limit).toList();
  }

  Future<bool> deleteDatabaseStructureLog(int logId) async {
    final logs = await _readNewLogs();
    final filtered = logs.where((log) => log.id != logId).toList();
    if (filtered.length != logs.length) {
      await _writeNewLogs(filtered);
      return true;
    }
    // Historical DB logs remain readable; deletion is explicit and never targets a replica.
    if (SyncRuntime.instance.session != null ||
        SyncRuntime.instance.requiresConfiguredSession) {
      return false;
    }
    return _deleteLegacyLog(logId);
  }

  Future<bool> _deleteLegacyLog(int? id) async {
    Database? legacy = _database;
    var opened = false;
    try {
      if (_sqliteDbPath.isNotEmpty && await File(_sqliteDbPath).exists()) {
        legacy = await openDatabase(_sqliteDbPath, singleInstance: false);
        opened = true;
      }
      if (legacy == null || !legacy.isOpen) return false;
      if ((await legacy.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name='database_structure_logs'"))
          .isEmpty) {
        return true;
      }
      await legacy.delete('database_structure_logs',
          where: id == null ? null : 'id = ?',
          whereArgs: id == null ? null : [id]);
      return true;
    } finally {
      if (opened) await legacy?.close();
    }
  }

  Future<bool> clearAllDatabaseStructureLogs() async {
    await _writeNewLogs([]);
    if (SyncRuntime.instance.session != null ||
        SyncRuntime.instance.requiresConfiguredSession) {
      return true;
    }
    return _deleteLegacyLog(null);
  }

  /// Detection logs live outside the inspected database. No implicit DDL or seeds.
  Future<void> saveDatabaseStructureLog(DatabaseStructureLog log) async {
    final logs = await _readNewLogs();
    var id = DateTime.now().microsecondsSinceEpoch;
    for (final existing in logs) {
      if (existing.id != null && (existing.id as int) >= id) {
        id = (existing.id as int) + 1;
      }
    }
    logs.add(log.copyWith(id: id));
    await _writeNewLogs(logs);
  }
}
