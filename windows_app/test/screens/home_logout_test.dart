import 'dart:async';

import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/providers/app_state.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/providers/database_provider.dart';
import 'package:dentist_app_windows/providers/financial_provider.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/providers/medical_record_provider.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/providers/purchase_provider.dart';
import 'package:dentist_app_windows/providers/settings_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/screens/home_screen.dart';
import 'package:dentist_app_windows/widgets/brand/brand_color_icon.dart';
import 'package:dentist_app_windows/widgets/brand/brand_module_icon.dart';
import 'package:dentist_app_windows/screens/modern_dashboard_screen.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_status_banner.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Patients extends PatientProvider {
  final pending = Completer<List<Patient>>();
  @override
  Future<List<Patient>> getAllPatients() => pending.future;
}

class _Appointments extends AppointmentProvider {
  @override
  Future<List<Appointment>> getAllAppointments(
          {bool forceRefresh = false}) async =>
      [];
}

class _Session extends Fake implements PatientSyncSession {
  @override
  bool get emergencyOfflineEnabled => false;
  @override
  int get emergencyPendingCount => 0;
  @override
  bool get replicaRefreshPending => false;
  @override
  void revokeWriteAuthentication() {}

  _Session(this.onClose);
  final VoidCallback onClose;
  @override
  bool get offline => false;
  @override
  bool get repairPending => false;
  @override
  String? get blockedMessage => null;
  @override
  int openConflicts = 0;
  @override
  void addStateListener(VoidCallback listener) {}
  @override
  void removeStateListener(VoidCallback listener) {}
  @override
  Future<void> close() async => onClose();
}

void main() {
  testWidgets('完整退出先卸载业务页面再关会话，迟到请求不污染登录页', (tester) async {
    final runtime = SyncRuntime.instance;
    final oldRequired = runtime.requiresConfiguredSession;
    final oldRestart = runtime.configurationRequiresRestart;
    final appState = AppState();
    final patients = _Patients();
    final user = UserProvider(
        currentUser: User(
      id: 1,
      username: '测试医生',
      password: '',
      role: 'doctor',
      modulePermissions: '{}',
    ));
    final key = GlobalKey<NavigatorState>();
    var closed = false;
    runtime.requiresConfiguredSession = true;
    runtime.configurationRequiresRestart = false;
    runtime.bindSession(_Session(() {
      expect(find.byType(ModernDashboardScreen), findsNothing);
      closed = true;
      patients.pending
          .completeError(SyncProtocolException('not_ready', '退出后迟到的请求'));
    }));
    addTearDown(() async {
      await tester.runAsync(runtime.releaseSession);
      runtime.requiresConfiguredSession = oldRequired;
      runtime.configurationRequiresRestart = oldRestart;
      appState.dispose();
      patients.dispose();
      user.dispose();
      await tester.binding.setSurfaceSize(null);
    });
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: appState),
        ChangeNotifierProvider<UserProvider>.value(value: user),
        ChangeNotifierProvider<PatientProvider>.value(value: patients),
        ChangeNotifierProvider<SettingsProvider>(
            create: (_) => SettingsProvider()),
        ChangeNotifierProvider<DatabaseProvider>(
            create: (_) => DatabaseProvider()),
        ChangeNotifierProvider<AppointmentProvider>(
            create: (_) => _Appointments()),
        ChangeNotifierProvider<FinancialProvider>(
            create: (_) => FinancialProvider()),
        ChangeNotifierProvider<PurchaseProvider>(
            create: (_) => PurchaseProvider()),
        ChangeNotifierProvider<MaterialProvider>(
            create: (_) => MaterialProvider()),
        ChangeNotifierProvider<MedicalRecordProvider>(
            create: (_) => MedicalRecordProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        navigatorKey: key,
        builder: (_, child) => SyncStatusBanner(child: child!),
        routes: {'/login': (_) => const Scaffold(body: Text('登录页'))},
        home: const HomeScreen(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    final navigation = find.byWidgetPredicate(
        (widget) => widget is BrandModuleIcon && !widget.isHeader);
    expect(navigation, findsOneWidget);
    expect(tester.getSize(navigation), const Size(34, 34));
    expect(
        tester.getSize(find.descendant(
            of: navigation, matching: find.byType(BrandColorIcon))),
        const Size(32, 32));

    // 权限缩减或旧索引越界时，build 只能选择可见页面，不能通知 AppState。
    appState.activePageIndex = 8;
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('退出登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('退出登录').last);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(user.currentUser, isNull);
    expect(appState.activePageIndex, 0);
    expect(find.text('登录页'), findsOneWidget);
    expect(find.textContaining('加载数据失败'), findsNothing);
    expect(find.textContaining('MySQL 会话未就绪'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
    expect(runtime.awaitingLogin, isTrue);
    runtime.bindSession(_Session(() {}));
    expect(runtime.awaitingLogin, isFalse);
    // 非退出流程的意外会话丢失仍应显示错误，不能把警告整体屏蔽。
    await tester.runAsync(runtime.releaseSession);
    await tester.pumpAndSettle();
    expect(find.textContaining('MySQL 会话未就绪'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
