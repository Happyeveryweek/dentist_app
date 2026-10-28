import 'dart:async';

import 'package:dentist_app_windows/config/app_defaults.dart';
import 'package:dentist_app_windows/widgets/app_startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('初始化完成前首帧已绘制，主库等待期间持续显示阶段', (tester) async {
    final ready = Completer<Widget>();
    ValueChanged<String>? update;
    var starts = 0;
    await tester.pumpWidget(AppStartup(initialize: (onStatus) {
      expect(find.text(defaultAppName), findsOneWidget);
      starts++;
      update = onStatus;
      onStatus('正在连接数据源并检查本地副本…');
      return ready.future;
    }));
    expect(find.text(defaultAppName), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(starts, 1);
    await tester.pump();
    expect(find.text('正在连接数据源并检查本地副本…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    update?.call('正在恢复本地数据…');
    await tester.pump();
    expect(find.text('正在恢复本地数据…'), findsOneWidget);
    expect(starts, 1);
    ready.complete(const MaterialApp(home: Text('原有登录入口')));
    await tester.pumpAndSettle();
    expect(find.text('原有登录入口'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('初始化返回诊断页时保留诊断门禁，不进入业务界面', (tester) async {
    await tester.pumpWidget(AppStartup(
        initialize: (_) async => const MaterialApp(home: Text('原有数据源诊断'))));
    await tester.pumpAndSettle();
    expect(find.text('原有数据源诊断'), findsOneWidget);
    expect(find.text(defaultAppName), findsNothing);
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
    await tester.pumpAndSettle();
    expect(find.text('应用初始化失败，请重新启动后重试'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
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

  testWidgets('小窗口与两倍字体仍显示进度，无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ready = Completer<Widget>();
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: AppStartup(initialize: (_) => ready.future),
    ));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byType(LinearProgressIndicator));
    expect(find.byType(LinearProgressIndicator).hitTestable(), findsOneWidget);
    ready.complete(const SizedBox.shrink());
    await tester.pump();
  });
}
