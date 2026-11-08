import 'dart:async';
import 'package:dentist_app_windows/features/purchases/widgets/purchase_detail_dialog.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/purchase_item.dart';
import 'package:dentist_app_windows/models/purchase_record.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/providers/financial_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/providers/medical_record_provider.dart';
import 'package:dentist_app_windows/screens/financial_detail_screen.dart';
import 'package:dentist_app_windows/screens/patient_detail_screen.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/themed_dialog_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Financial extends FinancialProvider {
  int loads = 0;
  final record = FinancialRecord(
      id: 8,
      patientId: 42,
      totalQuantity: 1,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1));
  @override
  Future<List<FinancialRecord>> getFinancialRecordsByPatientIdLocalFirst(
      int patientId) async {
    expect(patientId, 42);
    loads++;
    return [record];
  }

  @override
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int recordId) async =>
      [];
}

class _Patients extends PatientProvider {
  final pending = Completer<Patient?>();
  int? requestedId;
  @override
  Future<Patient?> getPatient(int id, {String? effectiveDataSourceType}) {
    requestedId = id;
    return pending.future;
  }
}

void main() {
  testWidgets('财务详情去掉查看标签，姓名链接打开对应患者，返回变更后刷新财务', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final finance = _Financial();
    final patients = _Patients();
    final user = UserProvider(
        currentUser:
            User(id: 1, username: 'admin', password: '', role: 'admin'));
    final key = GlobalKey<NavigatorState>();
    final patient = Patient(
        id: 42,
        name: '测试患者',
        age: 31,
        gender: '女',
        phone: '',
        firstVisitDate: DateTime(2023, 5, 12));
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<FinancialProvider>.value(value: finance),
          ChangeNotifierProvider<PatientProvider>.value(value: patients),
          ChangeNotifierProvider<UserProvider>.value(value: user),
          ChangeNotifierProvider<AppointmentProvider>(
              create: (_) => AppointmentProvider()),
          ChangeNotifierProvider<MedicalRecordProvider>(
              create: (_) => MedicalRecordProvider()),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            navigatorKey: key,
            home: FinancialDetailScreen(patient: patient))));
    await tester.pumpAndSettle();
    expect(find.text('查看'), findsNothing);
    final nameLink = find.widgetWithText(TextButton, '测试患者');
    expect(nameLink, findsOneWidget);
    await tester.tap(nameLink);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
        tester
            .widget<PatientDetailScreen>(find.byType(PatientDetailScreen))
            .patient
            .id,
        42);
    expect(patients.requestedId, 42);
    key.currentState?.pop(true);
    await tester.pumpAndSettle();
    expect(finance.loads, 2);
    expect(find.byType(FinancialDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    finance.dispose();
    patients.dispose();
    user.dispose();
  });

  testWidgets('采购导出图片在标题栏，底部只保留关闭编辑，回调使用原明细', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final record = PurchaseRecord(
        id: 49,
        purchaseDate: DateTime(2026, 10, 8),
        totalQuantity: 5,
        totalAmount: 10);
    final items = [
      PurchaseItem(
          purchaseRecordId: 49,
          materialName: '牙线',
          quantity: 5,
          unitPrice: 2,
          totalPrice: 10)
    ];
    var exports = 0;
    var edits = 0;
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: PurchaseDetailDialog(
          record: record,
          purchaseItems: items,
          onEdit: () => edits++,
          onExport: (value, details) {
            expect(identical(value, record), isTrue);
            expect(identical(details, items), isTrue);
            exports++;
          },
        ))));
    await tester.pumpAndSettle();
    expect(find.text('查看'), findsNothing);
    expect(find.text('导出'), findsNothing);
    final export = find.byTooltip('导出图片');
    expect(
        find.descendant(of: find.byType(ThemedDialogHeader), matching: export),
        findsOneWidget);
    await tester.tap(export);
    expect(exports, 1);
    await tester.tap(find.text('编辑'));
    expect(edits, 1);
    expect(tester.takeException(), isNull);
  });
}
