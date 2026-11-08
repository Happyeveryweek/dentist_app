import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/providers/financial_provider.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/screens/financial_management_screen.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Finance extends FinancialProvider {
  bool ready = true;
  int loads = 0;
  @override
  bool get initialized => ready;
  @override
  bool get financialsNeedRefresh => false;
  @override
  Future<Map<String, dynamic>> getPatientAggregatesPage(
      {int page = 1,
      int pageSize = 10,
      String sortBy = 'updated_at',
      String sortOrder = 'DESC',
      List<int>? patientIds,
      DateTime? startDate,
      DateTime? endDate,
      bool debtOnly = false}) async {
    loads++;
    return {'total': 0, 'rows': <Map<String, dynamic>>[]};
  }
}

class _Patients extends PatientProvider {
  @override
  Future<List<Patient>> getPatientsByIds(List<int> ids,
          {bool enforceDoctorFilter = true,
          String? effectiveDataSourceType,
          bool forceRefresh = false}) async =>
      [];
}

void main() {
  Future<void> show(WidgetTester tester, _Finance finance) async {
    final configured = SyncRuntime.instance.requiresConfiguredSession;
    SyncRuntime.instance.requiresConfiguredSession = true;
    addTearDown(
        () => SyncRuntime.instance.requiresConfiguredSession = configured);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<FinancialProvider>.value(value: finance),
          ChangeNotifierProvider<PatientProvider>(create: (_) => _Patients()),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const FinancialManagementScreen())));
  }

  testWidgets('Provider 已就绪时首帧后开始读取，无固定100毫秒等待', (tester) async {
    final finance = _Finance();
    await show(tester, finance);
    await tester.pump();
    expect(finance.loads, 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('未就绪时不查询，真实就绪通知后只加载一次', (tester) async {
    final finance = _Finance()..ready = false;
    await show(tester, finance);
    await tester.pump(const Duration(milliseconds: 200));
    expect(finance.loads, 0);
    finance.ready = true;
    finance.notifyListeners();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(finance.loads, 1);
    expect(tester.takeException(), isNull);
  });
}
