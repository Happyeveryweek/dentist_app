import 'dart:ui' as ui;
import 'package:dentist_app_windows/providers/app_state.dart';
import 'package:dentist_app_windows/providers/settings_provider.dart';
import 'package:dentist_app_windows/screens/login_screen.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_status_banner.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestSettings extends ChangeNotifier implements SettingsProvider {
  @override
  String get appName => '测试诊所';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class RecordingBinding extends AutomatedTestWidgetsFlutterBinding {
  final nodes = <int, List<int>>{};
  final orphans = <int>[];
  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      RecordingBuilder(this);
}

class RecordingBuilder extends Fake implements ui.SemanticsUpdateBuilder {
  RecordingBuilder(this.binding);
  final RecordingBinding binding;
  final updates = <int, List<int>>{};
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #updateNode) {
      updates[invocation.namedArguments[#id] as int] = List<int>.from(
          invocation.namedArguments[#childrenInTraversalOrder] as Iterable);
      return null;
    }
    if (invocation.memberName == #updateCustomAction) return null;
    return super.noSuchMethod(invocation);
  }

  @override
  ui.SemanticsUpdate build() {
    binding.nodes.addAll(updates);
    final reachable = <int>{};
    void visit(int id) {
      if (!reachable.add(id)) return;
      for (final child in binding.nodes[id] ?? <int>[]) {
        visit(child);
      }
    }

    visit(0);
    binding.orphans.addAll(updates.keys.where((id) => !reachable.contains(id)));
    return ui.SemanticsUpdateBuilder().build();
  }
}

void main() {
  final binding = RecordingBinding();
  testWidgets('登录页初始化动画和系统就绪切换不发送孤立语义节点', (tester) async {
    SharedPreferences.setMockInitialValues({});
    binding.nodes.clear();
    binding.orphans.clear();
    final appState = AppState();
    final settings = TestSettings();
    final semantics = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: appState),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (_, child) => SyncStatusBanner(child: child!),
        home: const LoginScreen(),
      ),
    ));
    for (var frame = 0; frame < 100; frame++) {
      if (frame == 20) appState.setInitializing(false, status: '系统就绪');
      await tester.pump(const Duration(milliseconds: 20));
      expect(binding.orphans, isEmpty, reason: 'frame $frame');
    }
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
    appState.dispose();
    settings.dispose();
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('同步提示切换时保留导航页面、输入焦点和语义节点', (tester) async {
    final runtime = SyncRuntime.instance;
    final previous = runtime.configurationRequiresRestart;
    final semantics = tester.ensureSemantics();
    final navigatorKey = GlobalKey<NavigatorState>();
    final focus = FocusNode();
    addTearDown(() {
      runtime.configurationRequiresRestart = previous;
      focus.dispose();
    });
    runtime.configurationRequiresRestart = false;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      navigatorKey: navigatorKey,
      builder: (_, child) => SyncStatusBanner(child: child!),
      home: Scaffold(body: TextField(focusNode: focus)),
    ));
    await tester.enterText(find.byType(TextField), '保留输入');
    await tester.pumpAndSettle();
    final field = tester.state(find.byType(TextField));
    final nodeId = tester.getSemantics(find.byType(TextField)).id;
    for (final visible in [true, false, true, false]) {
      runtime.configurationRequiresRestart = visible;
      runtime.notifyStatusChanged();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(TextField)), same(field));
      expect(focus.hasFocus, isTrue);
      expect(tester.getSemantics(find.byType(TextField)).id, nodeId);
      expect(find.text('保留输入'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(binding.orphans, isEmpty);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });
}
