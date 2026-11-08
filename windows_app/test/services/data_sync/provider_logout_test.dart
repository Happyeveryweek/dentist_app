import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/providers/financial_provider.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/providers/medical_record_provider.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/providers/purchase_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/replica_provider_mixin.dart';
import 'package:dentist_app_windows/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class UnavailableLegacyDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('退出后的 Provider 不应访问旧数据源');
}

class LoginSession extends Fake implements PatientSyncSession {
  @override
  bool get emergencyOfflineEnabled => false;
  @override
  int get emergencyPendingCount => 0;
  @override
  bool get replicaRefreshPending => false;
  @override
  void revokeWriteAuthentication() {}

  final listeners = <void Function()>{};
  bool closed = false;
  @override
  void addStateListener(void Function() listener) => listeners.add(listener);
  @override
  void removeStateListener(void Function() listener) =>
      listeners.remove(listener);
  @override
  Future<void> close() async {
    closed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('退出释放会话后，病历 Provider 重建不应抛错或初始化旧数据源', () async {
    final runtime = SyncRuntime.instance;
    final previousRequired = runtime.requiresConfiguredSession;
    final previousRestart = runtime.configurationRequiresRestart;
    final provider = MedicalRecordProvider();
    addTearDown(() {
      provider.dispose();
      runtime.requiresConfiguredSession = previousRequired;
      runtime.configurationRequiresRestart = previousRestart;
    });
    runtime.requiresConfiguredSession = true;
    runtime.configurationRequiresRestart = false;
    await runtime.releaseSession();

    // 业务读写仍须拒绝已释放的会话，不能回退到旧库。
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
    expect(
      () => provider.initializeFromDatabaseSync(UnavailableLegacyDatabase()),
      returnsNormally,
    );
  });

  test('所有业务 Provider 退出后等待，重新绑定会话后恢复监听，读写拦截不放宽', () async {
    final runtime = SyncRuntime.instance;
    final previousRequired = runtime.requiresConfiguredSession;
    final previousRestart = runtime.configurationRequiresRestart;
    final user = UserProvider();
    final patient = PatientProvider();
    final appointment = AppointmentProvider();
    final financial = FinancialProvider();
    final purchase = PurchaseProvider();
    final material = MaterialProvider();
    final medical = MedicalRecordProvider();
    final observers = <ReplicaProviderMixin>[
      user,
      appointment,
      financial,
      purchase,
      material,
      medical,
    ];
    addTearDown(() async {
      for (final provider in observers) {
        provider.dispose();
      }
      patient.dispose();
      await runtime.releaseSession();
      runtime.requiresConfiguredSession = previousRequired;
      runtime.configurationRequiresRestart = previousRestart;
    });
    Future<void> initializeAll() async {
      final db = UnavailableLegacyDatabase();
      await user.initializeFromDatabase(db);
      await patient.initializeFromDatabase(db, userProvider: user);
      await appointment.initializeFromDatabase(db,
          userProvider: user, patientProvider: patient);
      await financial.initializeFromDatabase(db,
          userProvider: user, patientProvider: patient);
      await purchase.initializeFromDatabase(db, userProvider: user);
      await material.initializeFromDatabase(db);
      medical.initializeFromDatabaseSync(db, userProvider: user);
      await medical.initializeFromDatabase(db, userProvider: user);
    }

    runtime.requiresConfiguredSession = true;
    runtime.configurationRequiresRestart = false;
    final first = LoginSession();
    runtime.bindSession(first);
    await initializeAll();
    expect(first.listeners.length, observers.length);
    await runtime.releaseSession();
    expect(first.closed, isTrue);
    await initializeAll();
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
    await expectLater(
        user.getAllUsers(), throwsA(isA<SyncProtocolException>()));
    runtime.configurationRequiresRestart = true;
    await initializeAll();
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
    runtime.configurationRequiresRestart = false;
    final second = LoginSession();
    runtime.bindSession(second);
    await initializeAll();
    expect(first.listeners, isEmpty);
    expect(second.listeners.length, observers.length);
    for (final provider in observers) {
      expect(provider.protocolSession, same(second));
    }
  });

  testWidgets('退出清理用户触发 ProxyProvider 重建时不出现红屏', (tester) async {
    final runtime = SyncRuntime.instance;
    final previousRequired = runtime.requiresConfiguredSession;
    final previousRestart = runtime.configurationRequiresRestart;
    final user = UserProvider();
    runtime.requiresConfiguredSession = true;
    runtime.configurationRequiresRestart = false;
    runtime.bindSession(LoginSession());
    addTearDown(() async {
      user.dispose();
      await tester.runAsync(runtime.releaseSession);
      runtime.requiresConfiguredSession = previousRequired;
      runtime.configurationRequiresRestart = previousRestart;
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<UserProvider>.value(value: user),
        ChangeNotifierProxyProvider<UserProvider, MedicalRecordProvider>(
          create: (_) => MedicalRecordProvider(),
          update: (_, currentUser, medical) {
            medical ??= MedicalRecordProvider();
            medical.initializeFromDatabaseSync(UnavailableLegacyDatabase(),
                userProvider: currentUser);
            return medical;
          },
        ),
      ],
      child: MaterialApp(
          home: Consumer<MedicalRecordProvider>(
        builder: (_, medical, child) => const Text('登录页面'),
      )),
    ));
    await tester.runAsync(() async {
      await runtime.releaseSession();
      await user.clearSession();
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('登录页面'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
