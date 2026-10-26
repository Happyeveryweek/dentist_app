import 'package:dentist_app_windows/features/patients/widgets/patient_list_item.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/data_list/data_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget item(Patient patient) => DataListCard(
    columns: patientListColumns,
    itemCount: 1,
    itemBuilder: (_, __) => PatientListItem(
        patient: patient,
        canEdit: true,
        canDelete: true,
        onView: () {},
        onEdit: () {},
        onDelete: () {},
        onEditPermissionDenied: () {},
        onDeletePermissionDenied: () {}));

void main() {
  testWidgets('患者列表区分初诊与更新时间，窄窗口无溢出，刷新显示新的更新时间', (tester) async {
    final patient = Patient(
        id: 1,
        name: '测试患者',
        age: 35,
        gender: '男',
        phone: '13800000001',
        medicalRecordNumber: 123,
        address: '一段用于验证窄窗口显示的较长地址',
        firstVisitDate: DateTime(2026, 10, 18),
        updatedAt: DateTime(2026, 10, 20, 16, 40, 35));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [1440.0, 800.0, 600.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme, home: Scaffold(body: item(patient))));
      await tester.pumpAndSettle();
      expect(find.text('测试患者'), findsOneWidget);
      if (width >= 1440) {
        expect(find.text('2026-10-18'), findsOneWidget);
        expect(find.text('2026-10-20 16:40'), findsOneWidget);
        expect(find.byTooltip('2026-10-20 16:40:35'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(const Size(1440, 800));
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: item(
                patient.copyWith(updatedAt: DateTime(2026, 10, 21, 9, 15))))));
    await tester.pumpAndSettle();
    expect(find.text('2026-10-21 09:15'), findsOneWidget);
    expect(find.text('2026-10-18'), findsOneWidget);
  });
}
