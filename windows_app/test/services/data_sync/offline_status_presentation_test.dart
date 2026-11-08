import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_status_banner.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';

import 'emergency_offline_panel_test.dart' show TestSession;

class _Session extends TestSession {
  @override
  bool get replicaRefreshPending => false;
  @override
  int get openConflicts => 0;
}

void main() {
  testWidgets('离线提示无黄色底，保留图标和同步入口，恢复后消失', (tester) async {
    final session = _Session();
    final runtime = SyncRuntime.instance;
    runtime.session = session;
    runtime.configurationRequiresRestart = false;
    addTearDown(() => runtime.session = null);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const SyncStatusBanner(child: Scaffold(body: Text('业务页面'))),
    ));
    final strip = find.byKey(const ValueKey('offline-status-strip'));
    expect(tester.widget<Material>(strip).color, Colors.transparent);
    final background = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('sync-status-background')));
    expect(background.color, AppTheme.lightTheme.scaffoldBackgroundColor);
    expect(background.color.a, 1);
    expect(find.text('MySQL 主库离线，普通保存及 AI 录入已暂停'), findsOneWidget);
    expect(find.text('前往同步页 ›'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    session.online = true;
    for (final listener in session.listeners.toList()) {
      listener();
    }
    await tester.pumpAndSettle();
    expect(strip, findsNothing);
    expect(find.text('业务页面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
