import 'package:dentist_app/features/patients/widgets/patient_medical_record_form.dart';
import 'package:dentist_app/features/patients/widgets/medical_record_editor_widgets.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/models/medical_record_template.dart';
import 'package:dentist_app/models/patient_medical_record.dart';
import 'package:dentist_app/providers/medical_record_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Users extends UserProvider {
  _Users({this.allowed = true});
  final bool allowed;
  @override
  User? get currentUser =>
      allowed
          ? User(
            id: 1,
            username: 'test',
            email: '',
            password: 'test-only',
            role: 'admin',
            doctor: '接诊医生',
          )
          : null;
}

class _Records extends MedicalRecordProvider {
  PatientMedicalRecord? saved;
  @override
  Future<int> saveMedicalRecord(PatientMedicalRecord record) async {
    saved = record;
    return 1;
  }

  @override
  Future<Map<String, List<MedicalRecordTemplate>>>
  getPastHistoryTemplates() async => {
    MedicalRecordTemplateCategory.systemicDisease: [
      MedicalRecordTemplate(
        category: MedicalRecordTemplateCategory.systemicDisease,
        name: '高血压',
      ),
    ],
    MedicalRecordTemplateCategory.dentalDisease: [
      MedicalRecordTemplate(
        category: MedicalRecordTemplateCategory.dentalDisease,
        name: '牙周病',
      ),
      MedicalRecordTemplate(
        category: MedicalRecordTemplateCategory.dentalDisease,
        name: '慢性',
        parentName: '牙周病',
      ),
    ],
    MedicalRecordTemplateCategory.allergy: [
      MedicalRecordTemplate(
        category: MedicalRecordTemplateCategory.allergy,
        name: '青霉素',
      ),
    ],
  };
}

void main() {
  setUpAll(() async {
    final font = FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
    await font.load();
  });
  late _Records records;
  late _Users users;
  setUp(() {
    records = _Records();
    users = _Users();
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
  });
  tearDown(() {
    records.dispose();
    users.dispose();
  });
  PatientMedicalRecord record() => PatientMedicalRecord(
    id: 9,
    patientId: 1,
    recordNumber: 'MR202001010001',
    recordDate: DateTime(2020, 1, 1),
    chiefComplaint: '旧主诉',
    presentIllness: '旧现病史',
    pastMedicalHistory: '历史疾病',
    pastDentalHistory: '牙周病 - 慢性',
    allergyHistory: '旧过敏记录',
    oralExamination: '旧检查',
    diagnosis: '旧诊断',
    treatmentPlan: '旧治疗',
    notes: '旧医嘱',
    doctorName: '原医生',
    createdByDoctor: '创建医生',
    createdAt: DateTime(2019, 1, 1),
    updatedAt: DateTime(2020, 1, 1),
    selectedDentalConditionDate: '["2020-01-01","2020-02-01"]',
  );
  Future<void> show(
    WidgetTester tester, {
    double scale = 1,
    PatientMedicalRecord? existing,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MedicalRecordProvider>.value(value: records),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: MaterialApp(
          theme: AppTheme.patientTheme(AppTheme.lightTheme).copyWith(
            textTheme: AppTheme.lightTheme.textTheme.apply(
              fontFamily: 'NotoSansSC',
            ),
          ),
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child ?? const SizedBox.shrink(),
              ),
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder:
                                (_) => PatientMedicalRecordForm(
                                  patient: Patient(
                                    id: 1,
                                    name: '测试患者',
                                    age: 30,
                                    gender: '女',
                                    phone: '',
                                    doctor: '接诊医生',
                                  ),
                                  record: existing,
                                ),
                          ),
                        ),
                    child: const Text('打开病历'),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开病历'));
    await tester.pumpAndSettle();
  }

  Finder input(String hint) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == hint,
  );
  Future<void> step(WidgetTester tester, int index) async {
    await tester.tap(find.byKey(ValueKey('record-step-$index')));
    await tester.pumpAndSettle();
  }

  testWidgets('编号只读，必填完成后步骤显示对勾，清空后撤销完成', (tester) async {
    await show(tester);
    expect(find.text('系统生成 · 只读'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.enterText(input('患者主要不适或本次就诊原因'), '牙痛');
    await tester.enterText(input('本次发病经过、持续时间及相关处理'), '三天');
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('record-step-complete-0')),
      findsOneWidget,
    );
    await step(tester, 0);
    await tester.enterText(input('患者主要不适或本次就诊原因'), '');
    await tester.pump();
    expect(find.byKey(const ValueKey('record-step-complete-0')), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('疾病选择取消不落地，确认后既往史与牙科检查共享选择', (tester) async {
    await show(tester);
    await step(tester, 1);
    await tester.tap(find.text('选择').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('牙周病'));
    await tester.pump();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(Chip), findsNothing);
    await tester.tap(find.text('选择').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('牙周病'));
    await tester.pump();
    await tester.tap(find.text('子类型（1）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('慢性'));
    await tester.pump();
    await tester.tap(find.text('确认选择'));
    await tester.pumpAndSettle();
    await step(tester, 2);
    expect(find.text('牙周病 - 慢性'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('五步在 $scale 倍字体下无溢出，主次按钮等高', (tester) async {
      await show(tester, scale: scale, existing: record());
      for (var i = 0; i < 5; i++) {
        await step(tester, i);
        final bottom = find.descendant(
          of: find.byType(SafeArea).last,
          matching: find.byWidgetPredicate(
            (w) => w is OutlinedButton || w is FilledButton,
          ),
        );
        expect(bottom, findsNWidgets(2));
        expect(
          tester.getSize(bottom.first).height,
          tester.getSize(bottom.last).height,
        );
        expect(tester.getSize(bottom.first).height, greaterThanOrEqualTo(48));
        final secondary = tester.widget<OutlinedButton>(bottom.first);
        expect(
          secondary.style?.backgroundColor?.resolve({}),
          MedicalRecordUi.surface(tester.element(bottom.first)),
        );
        final primary = tester.widget<FilledButton>(bottom.last);
        expect(
          primary.style?.backgroundColor?.resolve({}),
          AppTheme.pagePatient,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets('编辑保存保留创建信息和历史自由文本', (tester) async {
    await show(tester, existing: record());
    await step(tester, 4);
    await tester.tap(find.text('保存病历'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认保存'));
    await tester.pumpAndSettle();
    expect(records.saved?.recordNumber, 'MR202001010001');
    expect(records.saved?.createdAt, DateTime(2019, 1, 1));
    expect(records.saved?.createdByDoctor, '创建医生');
    expect(records.saved?.pastMedicalHistory, contains('历史疾病'));
    expect(records.saved?.pastDentalHistory, '牙周病 - 慢性');
    expect(records.saved?.allergyHistory, contains('旧过敏记录'));
    expect(records.saved?.doctorName, '原医生');
    expect(
      records.saved?.selectedDentalConditionDate,
      '["2020-01-01","2020-02-01"]',
    );
    expect(find.text('打开病历'), findsOneWidget);
  });
  testWidgets('无编辑权限时不保存，也不清空已有输入', (tester) async {
    users.dispose();
    users = _Users(allowed: false);
    await show(tester, existing: record());
    await step(tester, 4);
    await tester.tap(find.text('保存病历'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认保存'));
    await tester.pumpAndSettle();
    expect(records.saved, isNull);
    expect(find.byType(PatientMedicalRecordForm), findsOneWidget);
    await step(tester, 0);
    expect(find.text('旧主诉'), findsOneWidget);
  });
  testWidgets('离开取消保留输入，确认放弃后才退出', (tester) async {
    await show(tester);
    await tester.enterText(input('患者主要不适或本次就诊原因'), '保留输入');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('离开病历录入？'), findsOneWidget);
    await tester.tap(find.text('继续填写'));
    await tester.pumpAndSettle();
    expect(find.text('保留输入'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃并离开'));
    await tester.pumpAndSettle();
    expect(find.text('打开病历'), findsOneWidget);
  });
  for (final append in [false, true]) {
    testWidgets('模板支持搜索、预览及明确${append ? '追加' : '替换'}确认', (tester) async {
      Map<String, Object?>? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed: () async {
                      picked = await showPickerSheet<Map<String, Object?>>(
                        context: context,
                        builder:
                            (_) => MedicalRecordTemplateSheet(
                              title: '选择模板',
                              append: append,
                              rows: const [
                                {'title': '复诊模板', 'content': '完整医嘱内容'},
                                {'title': '另一模板', 'content': '其他内容'},
                              ],
                            ),
                      );
                    },
                    child: const Text('打开模板'),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开模板'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '复诊');
      await tester.pump();
      expect(find.text('另一模板'), findsNothing);
      await tester.tap(find.text('复诊模板'));
      await tester.pumpAndSettle();
      expect(find.text('模板预览'), findsOneWidget);
      expect(picked, isNull);
      await tester.tap(find.text('返回列表'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
      await tester.tap(find.text('复诊模板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(append ? '追加到医嘱' : '应用此方案'));
      await tester.pumpAndSettle();
      expect(picked?['content'], '完整医嘱内容');
    });
  }
}
