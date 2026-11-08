import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_status_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session extends Fake implements PatientSyncSession {
  @override
  bool get emergencyOfflineEnabled => false;
  @override
  int get emergencyPendingCount => 0;
  @override
  bool get replicaRefreshPending => false;
  @override
  void revokeWriteAuthentication() {}

  @override
  bool offline = false;
  @override
  bool get repairPending => false;
  @override
  String? get blockedMessage => null;
  @override
  int get openConflicts => 0;
  @override
  void addStateListener(void Function() listener) {}
  @override
  void removeStateListener(void Function() listener) {}
  @override
  void probe() {}
}

void main() {
  final runtime = SyncRuntime.instance;
  setUp(() {
    runtime.session = null;
    runtime.requiresConfiguredSession = true;
    runtime.configurationRequiresRestart = false;
    runtime.beginSessionInitialization();
  });
  tearDown(() {
    runtime.session = null;
    runtime.requiresConfiguredSession = false;
    runtime.configurationRequiresRestart = false;
    runtime.sessionInitializationError = null;
  });

  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    const MaterialApp(
      home: SyncStatusBanner(child: Scaffold(body: Text('初始化中…'))),
    ),
  );

  testWidgets('启动未绑定会话时不误报故障，写入门禁仍生效', (tester) async {
    await show(tester);
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    expect(find.text('初始化中…'), findsOneWidget);
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
  });

  testWidgets('确认失败才警告，重新初始化清除旧故障，重启提示仍保留', (tester) async {
    await show(tester);
    runtime.failSessionInitialization();
    await tester.pump();
    expect(find.textContaining('所选数据源初始化失败'), findsOneWidget);
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
    runtime.beginSessionInitialization();
    await tester.pump();
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    runtime.configurationRequiresRestart = true;
    runtime.notifyStatusChanged();
    await tester.pump();
    expect(find.text('配置或副本已改变，请关闭并重启应用。'), findsOneWidget);
  });

  testWidgets('独立 SQLite 无 MySQL 会话时不显示 MySQL 故障', (tester) async {
    runtime.requiresConfiguredSession = false;
    await show(tester);
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    expect(boundReplicaSession, isNull);
  });

  testWidgets('会话成功绑定清除初始化故障，确认离线仍提示，恢复在线不警告', (tester) async {
    await show(tester);
    runtime.failSessionInitialization();
    final session = _Session()..offline = true;
    runtime.bindSession(session);
    await tester.pump();
    expect(find.textContaining('初始化失败'), findsNothing);
    expect(find.text('MySQL 主库离线，普通保存及 AI 录入已暂停'), findsOneWidget);
    session.offline = false;
    runtime.notifyStatusChanged();
    await tester.pump();
    expect(find.byIcon(Icons.warning_amber), findsNothing);
  });
}
