import 'dart:convert';
import 'package:dentist_app_windows/features/patients/widgets/patient_form_dialog.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Patients extends PatientProvider {
  @override
  Future<bool> checkPatientNameExists(String name, [int? excludeId]) async =>
      false;
  @override
  Future<bool> checkMedicalRecordExists(int number, [int? excludeId]) async =>
      false;
  @override
  Future<int> updatePatient(Patient patient) async => 1;
}

class _Appointments extends AppointmentProvider {
  @override
  Future<List<Appointment>> getAllAppointments(
          {bool forceRefresh = false}) async =>
      [];
}

class _Users extends UserProvider {
  @override
  User get currentUser => User(
      id: 1,
      username: 'test',
      password: 'test-only',
      role: 'admin',
      doctor: '本次医生');
}

void main() {
  for (final append in [false, true]) {
    testWidgets('实际患者表单仅改地址／新增记录保留全部旧牙位字段：$append', (tester) async {
      SyncRuntime.instance.session = null;
      SyncRuntime.instance.requiresConfiguredSession = false;
      SyncRuntime.instance.configurationRequiresRestart = false;
      await tester.binding.setSurfaceSize(const Size(1200, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final patients = _Patients();
      final appointments = _Appointments();
      final users = _Users();
      addTearDown(patients.dispose);
      addTearDown(appointments.dispose);
      addTearDown(users.dispose);
      final history = {
        'date-0': '2022/7/27 00:00:00',
        'created_by_doctor-0': null,
        'chart1-top-right-0': '123',
        'chart1-note-0': '烤瓷',
        'chart2-note-0': null,
        'date-3': '2024/3/5 19:29:06.434',
        'chart1-bottom-right-3': '5',
        'chart1-note-3': '拔除'
      };
      final raw = const JsonEncoder.withIndent('  ').convert(history);
      final original = Patient(
          id: 1,
          name: '隔离患者',
          age: 40,
          gender: '男',
          phone: '',
          firstVisitDate: DateTime(2022, 7, 27),
          address: '原地址',
          dentalCondition: raw,
          doctor: '原医生');
      Patient? saved;
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<PatientProvider>.value(value: patients),
            ChangeNotifierProvider<AppointmentProvider>.value(
                value: appointments),
            ChangeNotifierProvider<UserProvider>.value(value: users),
          ],
          child: MaterialApp(
              theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
              home: Scaffold(
                  body: Builder(
                      builder: (context) => TextButton(
                          onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => PatientFormDialog(
                                  patient: original,
                                  onSave: (patient) => saved = patient)),
                          child: const Text('打开')))))));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final address = find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '原地址');
      await tester.ensureVisible(address);
      await tester.enterText(address, '本次改地址');
      if (append) {
        await tester.ensureVisible(find.text('添加记录'));
        await tester.tap(find.text('添加记录'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('更新'));
      await tester.tap(find.text('更新'));
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved?.address, '本次改地址');
      if (!append) {
        expect(saved?.dentalCondition, raw);
      } else {
        final after = jsonDecode(saved!.dentalCondition!) as Map;
        for (final entry in history.entries) {
          expect(after[entry.key], entry.value, reason: entry.key);
        }
        expect(after['date-4'], isNotNull);
      }
    });
  }
}
