import 'package:dentist_app_windows/features/medical_records/widgets/medical_record_form_dialog.dart';
import 'package:dentist_app_windows/features/medical_records/widgets/medical_record_form_date_field.dart';
import 'package:dentist_app_windows/models/medical_record_template.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/patient_medical_record.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/providers/medical_record_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/themed_dialog_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Users extends UserProvider {
  @override
  User get currentUser => User(
      id: 1,
      username: 'audit',
      password: 'test-only',
      role: 'admin',
      doctor: '当前医生');
}

class _Records extends MedicalRecordProvider {
  @override
  Future<Map<String, List<MedicalRecordTemplate>>> getAllTemplates(
          {bool forceRefresh = false}) async =>
      {};
}

void main() {
  setUpAll(() async {
    final font = FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await font.load();
    await icons.load();
  });

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('病历日期与只读编号在 $scale 倍字体下标签和外框上下对齐', (tester) async {
      SyncRuntime.instance.session = null;
      SyncRuntime.instance.requiresConfiguredSession = false;
      SyncRuntime.instance.configurationRequiresRestart = false;
      await tester.binding.setSurfaceSize(const Size(1600, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final users = _Users();
      final records = _Records();
      addTearDown(users.dispose);
      addTearDown(records.dispose);
      final theme = AppTheme.lightTheme;
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<UserProvider>.value(value: users),
            ChangeNotifierProvider<MedicalRecordProvider>.value(value: records),
          ],
          child: MaterialApp(
            theme: theme.copyWith(
                textTheme: theme.textTheme.apply(fontFamily: 'NotoSansSC')),
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child ?? const SizedBox.shrink()),
            home: Scaffold(
                body: MedicalRecordFormDialog(
              patient: Patient(
                  id: 1,
                  name: '隔离患者',
                  age: 30,
                  gender: '男',
                  phone: '',
                  firstVisitDate: DateTime(2022)),
              onSave: (_) async {},
            )),
          )));
      await tester.pumpAndSettle();
      final numberInput = find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          (widget.controller?.text.startsWith('MR') ?? false));
      final numberField = find
          .ancestor(
              of: numberInput, matching: find.byType(ThemedDialogLabeledField))
          .first;
      final border = find.byWidgetPredicate((widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).border is Border);
      final dateRect = tester.getRect(find
          .descendant(
              of: find.byType(MedicalRecordFormDateField), matching: border)
          .last);
      final numberRect = tester
          .getRect(find.descendant(of: numberField, matching: border).last);
      expect(tester.getTopLeft(find.text('病历日期')).dy,
          closeTo(tester.getTopLeft(find.text('病历编号（自动生成）')).dy, 0.1));
      expect(dateRect.top, closeTo(numberRect.top, 0.1));
      expect(dateRect.bottom, closeTo(numberRect.bottom, 0.1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final editing in [false, true]) {
    testWidgets('${editing ? '编辑' : '新建'}病历编号不可删除或粘贴修改，主诉仍可编辑', (tester) async {
      SyncRuntime.instance.session = null;
      SyncRuntime.instance.requiresConfiguredSession = false;
      SyncRuntime.instance.configurationRequiresRestart = false;
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final users = _Users();
      final records = _Records();
      addTearDown(users.dispose);
      addTearDown(records.dispose);
      final original = editing
          ? PatientMedicalRecord(
              id: 7,
              patientId: 1,
              recordNumber: 'MR20220304080910',
              recordDate: DateTime(2022, 3, 4),
              chiefComplaint: '原主诉',
              createdByDoctor: '当前医生')
          : null;
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<UserProvider>.value(value: users),
            ChangeNotifierProvider<MedicalRecordProvider>.value(value: records),
          ],
          child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: MedicalRecordFormDialog(
                    patient: Patient(
                        id: 1,
                        name: '隔离患者',
                        age: 30,
                        gender: '男',
                        phone: '',
                        firstVisitDate: DateTime(2022)),
                    medicalRecord: original,
                    onSave: (_) async {}),
              ))));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final field = find.byWidgetPredicate((widget) =>
          widget is TextFormField &&
          (widget.controller?.text.startsWith('MR') ?? false));
      final editable =
          find.descendant(of: field, matching: find.byType(EditableText));
      final controller = tester.widget<TextFormField>(field).controller;
      final number = controller?.text;
      expect(number, matches(RegExp(r'^MR\d{14}$')));
      expect(tester.widget<EditableText>(editable).readOnly, isTrue);
      if (editing) expect(number, original?.recordNumber);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      expect(field.hitTestable(), findsOneWidget);
      await tester.tap(field);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(controller?.text, number);
      final state = tester.state<EditableTextState>(editable);
      expect(state.cutEnabled, isFalse);
      expect(state.pasteEnabled, isFalse);
      final chiefComplaint = find.byType(TextFormField).first;
      await tester.ensureVisible(chiefComplaint);
      await tester.pumpAndSettle();
      await tester.enterText(chiefComplaint, '本次主诉');
      await tester.pump();
      expect(tester.widget<TextFormField>(chiefComplaint).controller?.text,
          '本次主诉');
      expect(controller?.text, number);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final creator in <String?>['原创建医生', null]) {
    testWidgets('编辑医嘱保持创建时间、创建医生和原就诊日期：$creator', (tester) async {
      SyncRuntime.instance.session = null;
      SyncRuntime.instance.requiresConfiguredSession = false;
      SyncRuntime.instance.configurationRequiresRestart = false;
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final users = _Users();
      final records = _Records();
      addTearDown(users.dispose);
      addTearDown(records.dispose);
      final original = PatientMedicalRecord(
          id: 7,
          patientId: 1,
          recordNumber: 'audit-7',
          recordDate: DateTime(2022, 3, 4),
          createdAt: DateTime(2022, 3, 1, 8, 9),
          createdByDoctor: creator,
          doctorName: '原主治医生',
          chiefComplaint: '原主诉',
          presentIllness: '原现病史',
          diagnosis: '原诊断',
          treatmentPlan: '原治疗方案',
          notes: '原医嘱');
      PatientMedicalRecord? saved;
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<UserProvider>.value(value: users),
            ChangeNotifierProvider<MedicalRecordProvider>.value(value: records),
          ],
          child: MaterialApp(
            theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
            home: Scaffold(
                body: MedicalRecordFormDialog(
              patient: Patient(
                  id: 1,
                  name: '审计患者',
                  age: 40,
                  gender: '男',
                  phone: '',
                  firstVisitDate: DateTime(2022, 1, 1)),
              medicalRecord: original,
              onSave: (record) async => saved = record,
            )),
          )));
      await tester.pumpAndSettle();
      for (var step = 0; step < 4; step++) {
        await tester.tap(find.text('下一步'));
        await tester.pumpAndSettle();
      }
      final notes = find.byWidgetPredicate(
          (w) => w is TextFormField && w.controller?.text == '原医嘱');
      await tester.enterText(notes, '本次手工改医嘱');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved?.createdAt, original.createdAt);
      expect(saved?.createdByDoctor, creator);
      expect(saved?.recordDate, original.recordDate);
      expect(saved?.recordNumber, original.recordNumber);
      expect(saved?.doctorName, original.doctorName);
      expect(saved?.chiefComplaint, original.chiefComplaint);
      expect(saved?.notes, '本次手工改医嘱');
    });
  }
}
