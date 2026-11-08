import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/emergency_offline_panel.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';

class TestSession extends Fake implements PatientSyncSession {
  Future<void>? pendingCheck;
  bool active = false;
  bool online = false;
  int checks = 0;
  int enables = 0;
  final listeners = <void Function()>{};
  @override
  bool get emergencyOfflineEnabled => active;
  @override
  int get emergencyPendingCount => 2;
  @override
  bool get offline => !online;
  @override
  bool get authenticatedForMaintenance => true;
  @override
  bool get readyForRead => true;
  @override
  bool get repairPending => false;
  @override
  String? get blockedMessage => null;
  @override
  void addStateListener(void Function() fn) => listeners.add(fn);
  @override
  void removeStateListener(void Function() fn) => listeners.remove(fn);
  @override
  Future<void> checkEmergencyAvailable() async {
    checks++;
    if (online) {
      throw SyncProtocolException('online_required', '主库连接正常，请使用在线保存');
    }
  }

  @override
  Future<void> enableEmergencyOffline() async {
    await checkEmergencyAvailable();
    await pendingCheck;
    enables++;
    active = true;
    for (final fn in listeners.toList()) {
      fn();
    }
  }

  @override
  void disableEmergencyOffline() {
    active = false;
    for (final fn in listeners.toList()) {
      fn();
    }
  }
}

void main() {
  late TestSession session;
  setUp(() {
    session = TestSession();
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncRuntime.instance.session = session;
  });
  tearDown(() {
    SyncRuntime.instance.session = null;
  });
  Future<void> show(WidgetTester tester, {bool compact = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmergencyOfflinePanel(session: session, compact: compact),
        ),
      ),
    );
  }

  testWidgets('手机正常字号应急标题与短按钮同行，说明位于下方', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [320.0, 393.0, 430.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: EmergencyOfflinePanel(session: session, compact: true),
            ),
          ),
        ),
      );
      final title = tester.getRect(find.text('应急离线录入'));
      final action = tester.getRect(find.text('开启应急录入'));
      expect(title.center.dy, closeTo(action.center.dy, 1));
      expect(action.left, greaterThan(title.right));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('移动底部面板取消不授权，连接恢复后拒绝开启并可重新检测', (tester) async {
    await show(tester, compact: true);
    await tester.tap(find.text('开启应急录入'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(session.checks, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(session.active, isFalse);
    await tester.tap(find.text('开启应急录入'));
    await tester.pumpAndSettle();
    session.online = true;
    await tester.tap(find.text('确认开启'));
    await tester.pumpAndSettle();
    expect(session.active, isFalse);
    expect(find.text('重新检测'), findsOneWidget);
    session.online = false;
    await tester.tap(find.text('重新检测'));
    await tester.pumpAndSettle();
    expect(session.active, isTrue);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动底部面板检测中禁止重复确认，完成后关闭', (tester) async {
    final pending = Completer<void>();
    session.pendingCheck = pending.future;
    await show(tester, compact: true);
    await tester.tap(find.text('开启应急录入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认开启'));
    await tester.pump();
    expect(session.checks, 1);
    await tester.tap(find.text('检测中…'), warnIfMissed: false);
    await tester.pump();
    expect(session.checks, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(session.active, isTrue);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('应急确认框在窄屏可查看说明并取消', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await show(tester);
    await tester.tap(find.text('开启应急离线录入'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('确认开启'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(session.active, isFalse);
  });

  testWidgets('在线禁用开启；点击和关闭确认框均不授权', (tester) async {
    session.online = true;
    await show(tester);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    session.online = false;
    await show(tester);
    await tester.tap(find.text('开启应急离线录入'));
    await tester.pumpAndSettle();
    expect(find.text('开启应急离线录入？'), findsOneWidget);
    expect(session.checks, 0);
    expect(session.active, isFalse);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(session.active, isFalse);
    expect(session.enables, 0);
  });
  testWidgets('明确确认后显示全局语义和数量，可停止应急', (tester) async {
    await show(tester);
    await tester.tap(find.text('开启应急离线录入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认开启'));
    await tester.pumpAndSettle();
    expect(session.active, isTrue);
    expect(session.checks, 1);
    expect(find.textContaining('待回传 2 项'), findsOneWidget);
    expect(find.textContaining('AI 拍照录入仍不可用'), findsNothing);
    expect(find.text('开启应急离线录入？'), findsNothing);
    expect(find.textContaining('已开启应急离线录入，数据暂存在本机'), findsOneWidget);
    await tester.tap(find.text('停止应急录入'));
    await tester.pumpAndSettle();
    expect(session.active, isFalse);
  });
  testWidgets('检测中保留弹窗且禁止重复提交，成功后自动关闭', (tester) async {
    final pending = Completer<void>();
    session.pendingCheck = pending.future;
    await show(tester);
    await tester.tap(find.text('开启应急离线录入'));
    await tester.pumpAndSettle();
    expect(session.checks, 0);
    await tester.tap(find.text('确认开启'));
    await tester.pump();
    expect(find.text('开启应急离线录入？'), findsOneWidget);
    expect(find.text('正在检测 MySQL 连接与权限，请稍候…'), findsOneWidget);
    expect(session.checks, 1);
    expect(session.active, isFalse);
    await tester.tap(find.text('检测中…'), warnIfMissed: false);
    await tester.pump();
    expect(session.checks, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(session.active, isTrue);
    expect(find.text('开启应急离线录入？'), findsNothing);
  });
  testWidgets('确认期间网络恢复不得开启', (tester) async {
    await show(tester);
    await tester.tap(find.text('开启应急离线录入'));
    await tester.pumpAndSettle();
    session.online = true;
    await tester.tap(find.text('确认开启'));
    await tester.pumpAndSettle();
    expect(session.active, isFalse);
    expect(session.enables, 0);
    expect(find.text('开启应急离线录入？'), findsOneWidget);
    expect(find.text('重新检测'), findsOneWidget);
    expect(find.text('主库连接正常，请使用在线保存'), findsWidgets);
  });
}
