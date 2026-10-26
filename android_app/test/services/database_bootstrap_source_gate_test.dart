import 'package:dentist_app/models/database_config.dart';
import 'package:dentist_app/services/database_bootstrap_service.dart';
import 'package:dentist_app/services/database_sync_service.dart';
import 'package:dentist_app/services/sqlite_initialization_service.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingSqlite extends SQLiteInitializationService {
  int opens = 0;
  DatabaseConfig? selected;
  @override
  void setDatabaseConfig(DatabaseConfig config) {
    selected = config;
  }

  @override
  Future<void> initDatabase() async {
    opens++;
    throw StateError('所选文件损坏');
  }
}

void main() {
  tearDown(() => SyncSessionFactory.standaloneSqlitePath = null);
  test('没有明确独立库选择时不会读取旧配置或初始化默认库', () async {
    SyncSessionFactory.standaloneSqlitePath = null;
    final sqlite = _FailingSqlite();
    await expectLater(
      DatabaseBootstrapService().bootstrap(
        sqliteInitService: sqlite,
        syncService: DatabaseSyncService(),
      ),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(sqlite.opens, 0);
    expect(sqlite.selected, isNull);
  });
  test('所选独立库失败向上传递，不重试默认库或切换 MySQL', () async {
    SyncSessionFactory.standaloneSqlitePath = 'selected.sqlite';
    final sqlite = _FailingSqlite();
    await expectLater(
      DatabaseBootstrapService().bootstrap(
        sqliteInitService: sqlite,
        syncService: DatabaseSyncService(),
      ),
      throwsStateError,
    );
    expect(sqlite.opens, 1);
    expect(sqlite.selected?.dbType, 'sqlite');
    expect(sqlite.selected?.sqlite.path, 'selected.sqlite');
  });
}
