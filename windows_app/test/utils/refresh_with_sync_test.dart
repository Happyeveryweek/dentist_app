import 'dart:async';

import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/utils/refresh_with_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => debugRefreshSynchronizer = null);

  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));
    return ctx;
  }

  testWidgets('未绑定同步会话时直接读缓存，不同步', (tester) async {
    final ctx = await pump(tester);
    var reloads = 0;
    await refreshWithSync(ctx, () => reloads++);
    expect(reloads, 1);
  });

  testWidgets('先同步再读缓存，顺序固定', (tester) async {
    final ctx = await pump(tester);
    final order = <String>[];
    debugRefreshSynchronizer = () async {
      order.add('sync');
      return SyncRunResult(ok: true, message: 'ok');
    };
    await refreshWithSync(ctx, () => order.add('reload'));
    expect(order, ['sync', 'reload']);
  });

  testWidgets('同步失败或超时提示后仍读缓存', (tester) async {
    final ctx = await pump(tester);
    var reloads = 0;
    debugRefreshSynchronizer =
        () async => SyncRunResult(ok: false, message: 'MySQL 不可用');
    await refreshWithSync(ctx, () => reloads++);
    expect(reloads, 1);
    await tester.pump();
    expect(find.textContaining('同步未完成，显示本机缓存：MySQL 不可用'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));

    final never = Completer<SyncRunResult>();
    debugRefreshSynchronizer = () => never.future;
    final done = refreshWithSync(ctx, () => reloads++,
        timeout: const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    await done;
    expect(reloads, 2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
  });
}
