import 'dart:async';

import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/screens/patients_screen.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Patients extends PatientProvider {
  String name = '副本旧患者';

  @override
  bool get patientsNeedRefresh => false;

  @override
  Future<Map<String, dynamic>> getPatientsPage({
    required int page,
    required int pageSize,
    String? searchQuery,
    String? sortField,
    bool sortAscending = false,
    DateTime? startDate,
    DateTime? endDate,
    String dateFilterType = 'first_visit_date',
  }) async =>
      {
        'patients': [
          Patient(
              id: 1,
              name: name,
              age: 30,
              gender: '男',
              phone: '',
              firstVisitDate: DateTime(2026))
        ],
        'totalCount': 1,
      };

  void publishRemoteChange() {
    name = '主库最新患者';
    notifyListeners();
  }
}

class _Session implements SyncSession {
  _Session(this.patients);
  final _Patients patients;
  int syncCalls = 0;
  SyncRunResult? response;
  Completer<void>? gate;

  @override
  String get databaseUuid => 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  @override
  Future<SyncRunResult> synchronize() async {
    syncCalls++;
    await gate?.future;
    final configured = response;
    if (configured != null) return configured;
    patients.publishRemoteChange();
    return SyncRunResult(ok: true, message: '同步完成');
  }

  @override
  void probe() {}
  @override
  Future<void> close() async {}
  @override
  Future<int> savePatient(Map<String, Object?> fields) =>
      throw UnimplementedError();
}

Future<void> _show(WidgetTester tester, _Patients patients) async {
  await tester.binding.setSurfaceSize(const Size(1440, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<PatientProvider>.value(value: patients),
      ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
    ],
    child:
        MaterialApp(theme: AppTheme.lightTheme, home: const PatientsScreen()),
  ));
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
  await tester.pumpAndSettle();
  expect(find.text('副本旧患者'), findsOneWidget);
}

void main() {
  tearDown(() {
    SyncRuntime.instance.detach();
    SyncSessionFactory.standaloneSqlitePath = null;
  });

  testWidgets('点击刷新先统一同步，再展示主库拉取后的副本', (tester) async {
    final patients = _Patients();
    addTearDown(patients.dispose);
    final session = _Session(patients);
    SyncRuntime.instance.bindSession(session);
    await _show(tester, patients);
    await tester.tap(find.byTooltip('刷新数据'));
    await tester.pumpAndSettle();
    expect(session.syncCalls, 1);
    expect(find.text('主库最新患者'), findsOneWidget);
    expect(find.text('副本旧患者'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('后台拉取通知后，已打开的患者列表刷新', (tester) async {
    final patients = _Patients();
    addTearDown(patients.dispose);
    SyncRuntime.instance.bindSession(_Session(patients));
    await _show(tester, patients);
    patients.publishRemoteChange();
    await tester.pumpAndSettle();
    expect(find.text('主库最新患者'), findsOneWidget);
    expect(find.text('副本旧患者'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('断网或同步受阻时保留副本，不提示刷新成功', (tester) async {
    final patients = _Patients();
    addTearDown(patients.dispose);
    final session = _Session(patients)
      ..response = SyncRunResult(ok: false, message: '主库离线或任务受阻');
    SyncRuntime.instance.bindSession(session);
    await _show(tester, patients);
    await tester.tap(find.byTooltip('刷新数据'));
    await tester.pumpAndSettle();
    expect(session.syncCalls, 1);
    expect(find.text('副本旧患者'), findsOneWidget);
    expect(find.text('当前显示本地副本，主库更新未完成：主库离线或任务受阻'), findsOneWidget);
    expect(find.text('刷新数据成功'), findsNothing);
  });

  testWidgets('连续点击刷新只发起一次同步', (tester) async {
    final patients = _Patients();
    addTearDown(patients.dispose);
    final session = _Session(patients)..gate = Completer<void>();
    SyncRuntime.instance.bindSession(session);
    await _show(tester, patients);
    await tester.tap(find.byTooltip('刷新数据'));
    await tester.pump();
    await tester.tap(find.byTooltip('刷新数据'));
    await tester.pump();
    expect(session.syncCalls, 1);
    session.gate?.complete();
    await tester.pumpAndSettle();
    expect(find.text('主库最新患者'), findsOneWidget);
  });

  testWidgets('独立 SQLite 刷新只读取本地数据', (tester) async {
    final patients = _Patients();
    addTearDown(patients.dispose);
    SyncSessionFactory.standaloneSqlitePath = 'standalone.sqlite';
    await _show(tester, patients);
    patients.name = '本地最新患者';
    await tester.tap(find.byTooltip('刷新数据'));
    await tester.pumpAndSettle();
    expect(SyncRuntime.instance.session, isNull);
    expect(find.text('本地最新患者'), findsOneWidget);
    expect(find.text('刷新数据成功'), findsOneWidget);
  });
}
