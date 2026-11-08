import 'dart:convert';
import 'dart:io';
import 'package:dentist_app/features/users/services/login_initialization_service.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final runtime = SyncRuntime.instance;
  late String? previousDirectory;
  late Directory root;
  late DatabaseProvider db;
  late UserProvider users;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    previousDirectory = SyncSessionFactory.configDirectory;
    root = await Directory.systemTemp.createTemp('login-restore-');
    db = DatabaseProvider();
    users = UserProvider();
    addTearDown(() async {
      await runtime.releaseSession();
      runtime.requiresConfiguredSession = false;
      SyncSessionFactory.configDirectory = previousDirectory;
      db.dispose();
      users.dispose();
      await root.delete(recursive: true);
    });
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.close();
    await File('${root.path}/${SyncProfileV2.fileName}').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        'mysql_reconnect_interval_seconds': 30,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': '${root.path}/primary.sqlite',
        'data_directory': '${root.path}/data',
      }),
    );
    await SyncSessionFactory.attachFromConfigDirectory(root.path);
    await db.initDatabase();
    await runtime.releaseSession();
  });
  testWidgets('释放已初始化的主库会话后，登录初始化从当前配置重新绑定，保持未登录权限', (tester) async {
    expect(db.isInitialized, isTrue);
    expect(runtime.session, isNull);
    late BuildContext pageContext;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DatabaseProvider>.value(value: db),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              pageContext = context;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    bool? completed;
    final ready = await tester.runAsync(
      () => LoginInitializationService.waitForInitialization(
        pageContext,
        (value) => completed = value,
      ),
    );
    expect(ready, isTrue);
    expect(completed, isTrue);
    expect(users.initialized, isTrue);
    final restored = runtime.session as PatientSyncSession;
    expect(restored.readyForRead, isTrue);
    expect(restored.authenticatedForMaintenance, isFalse);
    expect(
      await tester.runAsync(() => restored.cache.query('app_local_outbox')),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });
}
