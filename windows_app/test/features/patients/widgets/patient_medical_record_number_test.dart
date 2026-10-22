import 'package:dentist_app_windows/features/patients/widgets/patient_form_sections.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('新增及编辑患者的病历号均不能手动输入，其他资料仍可编辑', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final number = TextEditingController();
    final name = TextEditingController();
    final age = TextEditingController();
    final doctor = TextEditingController();
    addTearDown(() {
      number.dispose();
      name.dispose();
      age.dispose();
      doctor.dispose();
    });

    for (final value in ['', '1001', '8842']) {
      number.text = value;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: PatientFormBasicSection(
            medicalRecordController: number,
            nameController: name,
            ageController: age,
            doctorController: doctor,
            nameFieldKey: GlobalKey(),
            canEditBasicInfo: true,
            gender: '男',
            firstVisitDate: DateTime(2026, 10, 21),
            onNameTap: () {},
            onNameSubmitted: (_) {},
            onGenderChanged: (_) {},
            onSelectDate: () {},
          ),
        ),
      ));

      final numberField = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.controller == number);
      await tester.tap(numberField);
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(number.text, value);
      if (value.isEmpty) {
        expect(find.text('自动生成'), findsOneWidget);
      }
      final nameField = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.controller == name);
      await tester.enterText(nameField, '测试患者');
      expect(name.text, '测试患者');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
