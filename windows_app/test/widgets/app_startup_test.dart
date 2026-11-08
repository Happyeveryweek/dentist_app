import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:dentist_app_windows/screens/login_screen.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/features/settings/services/config_storage_service.dart';
import 'package:dentist_app_windows/widgets/app_startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final variant in WindowsThemeVariant.values) {
    testWidgets('初始化首帧使用保存的 ${variant.name} 主题', (tester) async {
      SharedPreferences.setMockInitialValues(
          {'windowsThemeVariant': variant.storageValue});
      final saved = await ConfigStorageService.readStartupTheme();
      expect(saved, variant);
      final ready = Completer<Widget>();
      await tester.pumpWidget(
          AppStartup(themeVariant: saved, initialize: (_) => ready.future));
      final context = tester.element(find.byType(LoginScreen));
      expect(Theme.of(context).colorScheme.primary,
          AppTheme.resolve(variant).colorScheme.primary);
      ready.complete(const SizedBox.shrink());
      await tester.pump();
    });
  }
  testWidgets('初始化完成前首帧已绘制，主库等待期间持续显示阶段', (tester) async {
    final ready = Completer<Widget>();
    ValueChanged<String>? update;
    var starts = 0;
    await tester.pumpWidget(AppStartup(initialize: (onStatus) {
      expect(find.text('欢迎回来'), findsOneWidget);
      starts++;
      update = onStatus;
      onStatus('正在连接数据源并检查本地副本…');
      return ready.future;
    }));
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(starts, 1);
    await tester.pump();
    expect(find.text('正在连接数据源并检查本地副本…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    update?.call('正在恢复本地数据…');
    await tester.pump();
    expect(find.text('正在恢复本地数据…'), findsOneWidget);
    expect(starts, 1);
    ready.complete(const MaterialApp(home: Text('原有登录入口')));
    await tester.pumpAndSettle();
    expect(find.text('原有登录入口'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('初始化返回诊断页时保留诊断门禁，不进入业务界面', (tester) async {
    await tester.pumpWidget(AppStartup(
        initialize: (_) async => const MaterialApp(home: Text('原有数据源诊断'))));
    await tester.pumpAndSettle();
    expect(find.text('原有数据源诊断'), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('初始化返回原有错误页时原样展示', (tester) async {
    await tester.pumpWidget(AppStartup(
        initialize: (_) async => const MaterialApp(home: Text('原有启动错误'))));
    await tester.pumpAndSettle();
    expect(find.text('原有启动错误'), findsOneWidget);
  });

  testWidgets('未捕获初始化异常显示失败提示，不留下白屏或持续加载', (tester) async {
    await tester.pumpWidget(AppStartup(
        initialize: (_) async => throw StateError('isolated startup failure')));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('应用初始化失败，请检查数据源或启动日志后重试'), findsOneWidget);
    expect(find.text('重新初始化'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('初始化失败后在登录位置重试，成功沿用原应用入口', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(AppStartup(initialize: (_) async {
      attempts++;
      if (attempts == 1) throw StateError('isolated startup failure');
      return const MaterialApp(home: Text('已就绪'));
    }));
    await tester.pump(const Duration(seconds: 2));
    await tester.ensureVisible(find.text('重新初始化'));
    await tester.tap(find.text('重新初始化'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('已就绪'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('等待期间卸载，延迟阶段更新和完成不会 setState after dispose', (tester) async {
    final ready = Completer<Widget>();
    ValueChanged<String>? update;
    await tester.pumpWidget(AppStartup(initialize: (onStatus) {
      update = onStatus;
      return ready.future;
    }));
    await tester.pumpWidget(const SizedBox.shrink());
    update?.call('延迟回调');
    ready.complete(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('小窗口仍可滚动查看登录与初始化状态，无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ready = Completer<Widget>();
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(),
      child: AppStartup(initialize: (_) => ready.future),
    ));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byType(CircularProgressIndicator));
    await tester.pump();
    // 初始化按钮禁用时不参与命中测试，验证滚动后仍在可见区域。
    final progressRect = tester.getRect(find.byType(CircularProgressIndicator));
    expect(progressRect.top, greaterThanOrEqualTo(0));
    expect(progressRect.bottom, lessThanOrEqualTo(420));
    ready.complete(const SizedBox.shrink());
    await tester.pump();
  });
}
