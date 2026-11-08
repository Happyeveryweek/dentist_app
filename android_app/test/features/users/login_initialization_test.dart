import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/screens/login_screen.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Database extends DatabaseProvider {
  @override
  bool get isInitialized => true;
  @override
  String get dbType => 'sqlite';
  @override
  String get dataSourceLabel => '隔离测试副本';
}

class _Users extends UserProvider {
  int attempts = 0;
  bool ready = false;
  bool fail = false;
  @override
  bool get initialized => ready;
  @override
  String get dataSourceType => 'sqlite';
  @override
  Future<void> initializeFromDatabase(dynamic database) async {
    attempts++;
    if (fail) throw SyncProtocolException('not_ready', '隔离测试：会话尚未就绪');
    ready = true;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncRuntime.instance.session = null;
  });
  tearDown(() {
    SyncRuntime.instance.requiresConfiguredSession = false;
  });
  Future<void> show(WidgetTester tester, _Users users) async {
    await tester.binding.setSurfaceSize(const Size(430, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DatabaseProvider>(create: (_) => _Database()),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('首帧初始化失败不越过 initState 访问提示组件，提供重试并恢复登录', (tester) async {
    final users = _Users()..fail = true;
    addTearDown(users.dispose);
    await show(tester, users);
    expect(tester.takeException(), isNull);
    expect(find.text('初始化中...'), findsNothing);
    expect(find.text('重新初始化'), findsOneWidget);
    users.fail = false;
    await tester.ensureVisible(find.text('重新初始化'));
    await tester.tap(find.text('重新初始化'));
    await tester.pumpAndSettle();
    expect(users.ready, isTrue);
    expect(users.attempts, 2);
    expect(find.text('登录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('退出后缺失会话不能使用旧初始化状态或旧用户数据源', (tester) async {
    final previous = SyncSessionFactory.configDirectory;
    SyncSessionFactory.configDirectory = null;
    addTearDown(() => SyncSessionFactory.configDirectory = previous);
    SyncRuntime.instance.requiresConfiguredSession = true;
    final users = _Users();
    addTearDown(users.dispose);
    await show(tester, users);
    expect(users.attempts, 0);
    expect(find.text('重新初始化'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('正常数据源准备完成后可登录', (tester) async {
    final users = _Users();
    addTearDown(users.dispose);
    await show(tester, users);
    expect(users.ready, isTrue);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('初始化中...'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
