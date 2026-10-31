import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/features/appointments/widgets/appointment_form_dialog.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';

final patient = Patient(
    id: 1,
    name: '隔离患者',
    age: 40,
    gender: '男',
    phone: '',
    firstVisitDate: DateTime(2022, 1, 1));

class _Patients extends PatientProvider {
  @override
  Future<List<Patient>> getAllPatientsInDataSource(String type) async =>
      [patient];
  @override
  Future<Patient?> resolvePatientForDataSource(Patient source,
          {required String targetDataSourceType}) async =>
      patient;
}

class _Appointments extends AppointmentProvider {
  Appointment? saved;
  @override
  Future<List<Appointment>> getAllAppointments(
          {bool forceRefresh = false}) async =>
      [];
}

void main() {
  testWidgets('只改预约备注，不改原秒数／治疗文本／状态／创建时间／空金额', (tester) async {
    SharedPreferences.setMockInitialValues({});
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
    await tester.binding.setSurfaceSize(const Size(1100, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final patients = _Patients();
    final appointments = _Appointments();
    addTearDown(patients.dispose);
    addTearDown(appointments.dispose);
    final original = Appointment(
        id: 7,
        patientId: 1,
        appointmentDate: DateTime(2024, 3, 5, 9, 30, 17, 350),
        status: '已预约',
        treatmentType: '复查',
        notes: '原备注',
        cost: null,
        createdAt: DateTime(2022, 1, 2));
    Appointment? saved;
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<PatientProvider>.value(value: patients),
          ChangeNotifierProvider<AppointmentProvider>.value(
              value: appointments),
        ],
        child: MaterialApp(
            theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => AppointmentFormDialog(
                                initialDate: original.appointmentDate,
                                appointment: original,
                                preselectedPatient: patient,
                                onSave: (appointment) async {
                                  saved = appointment;
                                })),
                        child: const Text('打开')))))));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final notes = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '原备注');
    await tester.ensureVisible(notes);
    await tester.enterText(notes, '本次只改备注');
    await tester.ensureVisible(find.text('保存修改'));
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    saved ??= appointments.saved;
    expect(saved, isNotNull);
    expect(saved?.notes, '本次只改备注');
    expect(saved?.appointmentDate, original.appointmentDate);
    expect(saved?.createdAt, original.createdAt);
    expect(saved?.treatmentType, original.treatmentType);
    expect(saved?.status, original.status);
    expect(saved?.cost, isNull);
  });
}
