import 'dart:async';
import 'dart:convert';

import 'package:dentist_app/features/financial/widgets/financial_record_dialog.dart';
import 'package:dentist_app/features/patients/widgets/dental_cross_view.dart';
import 'package:dentist_app/features/patients/widgets/patient_detail_info_card.dart';
import 'package:dentist_app/features/patients/widgets/patient_form_sheet.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/models/financial_item.dart';
import 'package:dentist_app/models/financial_record.dart';
import 'package:dentist_app/models/patient_medical_record.dart';
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/financial_provider.dart';
import 'package:dentist_app/providers/medical_record_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/screens/financial_detail_screen.dart';
import 'package:dentist_app/screens/patient_detail_screen.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final patient = Patient(
  id: -7,
  medicalRecordNumber: 1844,
  name: '林晓',
  age: 36,
  gender: '女',
  phone: '["13800000000","13900000000"]',
  doctor: '陈医生',
  firstVisitDate: DateTime(2025, 11, 6),
  address: '示例路 18 号',
  dentalCondition: jsonEncode({
    'date-0': '2025-11-06',
    'created_by_doctor-0': '陈医生',
    'chart1-top-left-0': '5',
    'chart1-top-right-0': '6',
    'chart1-note-0': '补牙',
  }),
);

class _Patients extends PatientProvider {
  int allReads = 0;
  Patient? detail = patient;
  @override
  Future<Patient?> getPatientById(int id) async => detail;
  @override
  Future<List<Patient>> getAllPatients() async {
    allReads++;
    return [patient];
  }
}

class _Db extends DatabaseProvider {
  @override
  bool get isInitialized => true;
}

class _Medical extends MedicalRecordProvider {
  _Medical() {
    initialized = true;
  }
  @override
  Future<List<PatientMedicalRecord>> getPatientMedicalRecordsSimple(
    int patientId,
  ) async => [
    PatientMedicalRecord(
      id: 8,
      patientId: patientId,
      recordNumber: '初诊记录',
      recordDate: DateTime(2025, 11, 6),
      chiefComplaint: '后牙冷热敏感',
      diagnosis: '龋齿',
      doctorName: '陈医生',
      createdByDoctor: '陈医生',
    ),
  ];
}

class _Financial extends FinancialProvider {
  double amount = 0;
  bool fail = false;
  int reads = 0;
  final seenPatientIds = <int>[];
  Completer<void>? pending;
  FinancialRecord? savedRecord;
  FinancialItem? savedItem;
  @override
  Future<int> addFinancialRecord(FinancialRecord record) async {
    savedRecord = record;
    return 11;
  }

  @override
  Future<int> addFinancialItem(FinancialItem item) async {
    savedItem = item;
    amount = item.totalPrice;
    return 12;
  }

  @override
  Future<List<FinancialRecord>> getFinancialRecordsByPatientId(
    int patientId,
  ) async {
    reads++;
    seenPatientIds.add(patientId);
    if (pending case final pending?) await pending.future;
    if (fail) throw StateError('隔离测试读取失败');
    return [
      FinancialRecord(
        id: 9,
        patientId: patientId,
        totalQuantity: 1,
        patientName: patient.name,
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      ),
    ];
  }

  @override
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int recordId) async =>
      [
        FinancialItem(
          id: 10,
          financialRecordId: recordId,
          itemName: '补牙',
          itemPrice: amount,
          processingFee: 0,
          quantity: 1,
          totalPrice: amount,
          chargeDate: DateTime(2025),
          createdAt: DateTime(2025),
          updatedAt: DateTime(2025),
        ),
      ];
}

Future<_Patients> _show(
  WidgetTester tester,
  _Financial financial, {
  String role = UserRole.admin,
  double scale = 1,
}) async {
  final patients = _Patients();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PatientProvider>.value(value: patients),
        ChangeNotifierProvider<FinancialProvider>.value(value: financial),
        ChangeNotifierProvider<DatabaseProvider>(create: (_) => _Db()),
        ChangeNotifierProvider<MedicalRecordProvider>(
          create: (_) => _Medical(),
        ),
        ChangeNotifierProvider(
          create:
              (_) => UserProvider(
                currentUser: User(
                  id: 1,
                  username: 'doctor',
                  doctor: '陈医生',
                  password: '',
                  role: role,
                ),
              ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox.shrink(),
            ),
        home: PatientDetailScreen(patient: patient),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return patients;
}

final chargeEntry = find.byKey(const ValueKey('patient-charge-entry'));

void main() {
  testWidgets('详情编辑读取失败不能退回旧资料，重试后带入完整牙位', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final patients = await _show(tester, _Financial());
    await tester.pumpAndSettle();
    patients.detail = null;
    await tester.tap(find.byTooltip('编辑患者'));
    await tester.pumpAndSettle();
    expect(find.byType(PatientFormSheet), findsNothing);
    patients.detail = patient;
    await tester.tap(find.byTooltip('编辑患者'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PatientFormSheet>(find.byType(PatientFormSheet))
          .patient
          ?.dentalCondition,
      patient.dentalCondition,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('收费操作贴右对齐，联系电话跟随标签并带拨号图标', (tester) async {
    tester.view.physicalSize = const Size(400, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _show(tester, _Financial());
    final arrow = find.descendant(
      of: chargeEntry,
      matching: find.byIcon(Icons.chevron_right),
    );
    expect(
      tester.getRect(chargeEntry).right - tester.getRect(arrow).right,
      lessThan(25),
    );
    expect(
      tester.getRect(find.text('13800000000')).left,
      greaterThan(tester.getRect(find.text('联系电话')).right),
    );
    expect(
      tester.getRect(find.text('13800000000')).right,
      lessThan(tester.getRect(find.byType(PatientDetailInfoCard)).right - 30),
    );
    expect(find.byIcon(Icons.call_outlined), findsNWidgets(2));
  });

  testWidgets('从详情添加收费沿用实际表单，提交当前患者后返回更新合计', (tester) async {
    final financial = _Financial();
    await _show(tester, financial);
    await tester.ensureVisible(chargeEntry);
    await tester.tap(chargeEntry);
    await tester.pumpAndSettle();
    // 项目名称、应收费、已收费、加工费、备注。
    for (final index in [1, 2]) {
      final field = find.byType(TextFormField).at(index);
      await tester.ensureVisible(field);
      await tester.enterText(field, '150');
    }
    await tester.tap(find.text('添加').last);
    await tester.pumpAndSettle();
    expect(financial.savedRecord?.patientId, -7);
    expect(financial.savedItem?.financialRecordId, 11);
    expect(financial.savedItem?.totalPrice, 150);
    expect(find.byType(FinancialRecordDialog), findsNothing);
    expect(find.text('¥150.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('成功读取合计为零，即使已有主单仍打开绑定当前离线患者的添加页', (tester) async {
    final financial = _Financial();
    final patients = await _show(tester, financial);
    expect(find.text('¥0.00'), findsOneWidget);
    await tester.ensureVisible(chargeEntry);
    await tester.tap(chargeEntry);
    await tester.pumpAndSettle();
    final form = tester.widget<FinancialRecordDialog>(
      find.byType(FinancialRecordDialog),
    );
    expect(form.record, isNull);
    expect(form.initialPatient?.id, -7);
    expect(form.initialPatient?.medicalRecordNumber, 1844);
    expect(patients.allReads, 0);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(financial.seenPatientIds.every((id) => id == -7), isTrue);
    Navigator.of(tester.element(find.byType(FinancialRecordDialog))).pop();
    await tester.pumpAndSettle();
    expect(find.text('¥0.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('读取失败显示重试，不将失败当作零收费导航', (tester) async {
    final financial = _Financial()..fail = true;
    await _show(tester, financial);
    expect(find.text('读取失败'), findsOneWidget);
    expect(find.text('¥0.00'), findsNothing);
    await tester.ensureVisible(chargeEntry);
    await tester.tap(chargeEntry);
    await tester.pumpAndSettle();
    expect(find.byType(FinancialRecordDialog), findsNothing);
    expect(find.byType(FinancialDetailScreen), findsNothing);
    financial.fail = false;
    await tester.tap(chargeEntry);
    await tester.pumpAndSettle();
    expect(find.byType(FinancialRecordDialog), findsOneWidget);
  });

  testWidgets('收费合计非零打开详情，返回后重新读取金额', (tester) async {
    final financial = _Financial()..amount = 120;
    await _show(tester, financial);
    await tester.ensureVisible(chargeEntry);
    await tester.tap(chargeEntry);
    await tester.pumpAndSettle();
    expect(find.byType(FinancialDetailScreen), findsOneWidget);
    expect(find.byType(FinancialRecordDialog), findsNothing);
    financial.amount = 240;
    Navigator.of(tester.element(find.byType(FinancialDetailScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.text('¥240.00'), findsOneWidget);
  });

  testWidgets('患者收费入口等待查询时防重复点击', (tester) async {
    final financial = _Financial();
    await _show(tester, financial);
    financial.pending = Completer<void>();
    final before = financial.reads;
    await tester.ensureVisible(chargeEntry);
    await tester.tap(chargeEntry);
    await tester.pump();
    await tester.tap(chargeEntry);
    await tester.pump();
    expect(financial.reads, before + 1);
    financial.pending?.complete();
    await tester.pumpAndSettle();
    expect(find.byType(FinancialRecordDialog), findsOneWidget);
  });

  testWidgets('无财务创建权限时零收费入口不打开表单', (tester) async {
    await _show(tester, _Financial(), role: UserRole.user);
    await tester.ensureVisible(chargeEntry);
    await tester.tap(chargeEntry);
    await tester.pumpAndSettle();
    expect(find.byType(FinancialRecordDialog), findsNothing);
  });

  for (final width in [320.0, 400.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('患者详情 $width 宽、$scale 倍字体保留十字牙位且无布局异常', (tester) async {
        tester.view.physicalSize = Size(width, 950);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _show(tester, _Financial(), scale: scale);
        expect(find.byType(PatientDetailInfoCard), findsOneWidget);
        await tester.ensureVisible(find.byType(DentalCrossView));
        await tester.pumpAndSettle();
        final cross = tester.widget<DentalCrossView>(
          find.byType(DentalCrossView),
        );
        expect(cross.showTreatment, isTrue);
        expect(cross.chart.treatment, '补牙');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
