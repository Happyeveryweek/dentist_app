import 'package:dentist_app_windows/features/medical_records/widgets/medical_record_form_dialog.dart';
import 'package:dentist_app_windows/models/medical_record_template.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/patient_medical_record.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/providers/medical_record_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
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
      expect(saved?.doctorName, original.doctorName);
      expect(saved?.chiefComplaint, original.chiefComplaint);
      expect(saved?.notes, '本次手工改医嘱');
    });
  }
}
