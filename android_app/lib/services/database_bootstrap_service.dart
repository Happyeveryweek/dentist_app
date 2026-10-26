import 'data_sync/sync_session_factory.dart';
import 'data_sync/sync_protocol.dart';

import '../models/database_config.dart';
import '../services/database_sync_service.dart';
import '../services/sqlite_initialization_service.dart';
import '../utils/app_logger.dart';

/// 数据库启动编排结果
class DatabaseBootstrapResult {
  final String dbType;
  final String dbPath;
  final bool initialized;
  final bool databaseChanged;
  final bool shouldNavigateToDashboard;

  const DatabaseBootstrapResult({
    required this.dbType,
    required this.dbPath,
    required this.initialized,
    required this.databaseChanged,
    required this.shouldNavigateToDashboard,
  });
}

/// 数据库启动编排服务
/// 仅打开用户在新版配置中明确选择的独立 SQLite。
class DatabaseBootstrapService {
  Future<DatabaseBootstrapResult> bootstrap({
    required SQLiteInitializationService sqliteInitService,
    required DatabaseSyncService syncService,
  }) async {
    final standalone = SyncSessionFactory.standaloneSqlitePath;
    if (standalone == null) {
      throw SyncProtocolException(
        'not_ready',
        '尚未确认全局数据源，请配置 MySQL 主库或明确选择独立 SQLite',
      );
    }
    final dbConfig = DatabaseConfig(
      dbType: 'sqlite',
      sqlite: SqliteConfig(path: standalone),
    );
    sqliteInitService.setDatabaseConfig(dbConfig);
    await sqliteInitService.initDatabase();
    final db = await sqliteInitService.getDatabase();
    if (db == null) throw StateError('所选独立 SQLite 未初始化');
    await db.rawQuery('SELECT 1');
    syncService.setDatabaseType('sqlite');
    AppLogger.info('已打开明确选择的独立 SQLite');
    return DatabaseBootstrapResult(
      dbType: 'sqlite',
      dbPath: sqliteInitService.dbPath,
      initialized: true,
      databaseChanged: false,
      shouldNavigateToDashboard: false,
    );
  }
}
