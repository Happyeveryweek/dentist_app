import 'dart:convert';

import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/features/patients/services/medical_record_number.dart';
import 'package:dentist_app/features/patients/services/treatment_preset_store.dart';
import 'package:dentist_app/features/patients/widgets/dental_cross_view.dart';
import 'package:dentist_app/features/patients/widgets/patient_dental_condition_display.dart';
import 'package:dentist_app/features/patients/widgets/patient_dental_editor.dart';
import 'package:dentist_app/features/patients/widgets/patient_form_sheet.dart';
import 'package:dentist_app/features/patients/widgets/tooth_picker_sheet.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('dental condition json', () {
    test('line-only chart kept, empty chart and empty visit dropped', () {
      final json = encodeDentalCondition([
        DentalVisit(
          date: DateTime(2026, 10, 20),
          createdByDoctor: '王医生',
          charts: [
            DentalChartData(),
            DentalChartData(treatment: '洁牙'),
            DentalChartData(teeth: {DentalQuadrant.topLeft: '76'}),
          ],
        ),
        DentalVisit(date: DateTime(2026, 9, 2), charts: [DentalChartData()]),
      ]);
      final map = jsonDecode(json) as Map<String, dynamic>;
      expect(map['date-0'], '2026-10-20');
      expect(map['created_by_doctor-0'], '王医生');
      expect(map['chart1-note-0'], '洁牙');
      expect(map['chart2-top-left-0'], '76');
      expect(map['chart3-note-0'], '');
      expect(map.containsKey('date-1'), isFalse);

      final visits = parseDentalCondition(json);
      expect(visits, hasLength(1));
      expect(visits.single.charts, hasLength(2));
      expect(visits.single.charts.first.treatment, '洁牙');
    });

    test('all empty encodes to empty string', () {
      expect(encodeDentalCondition([]), '');
      expect(
        encodeDentalCondition([
          DentalVisit(date: DateTime(2026), charts: [DentalChartData()]),
        ]),
        '',
      );
    });

    test('legacy placeholder note ignored, sorted newest first', () {
      final visits = parseDentalCondition(
        jsonEncode({
          'date-0': '2025/01/02',
          'chart1-top-left-0': '6',
          'chart1-note-0': '请在此输入图表1的备注',
          'date-1': '2026-03-04',
          'chart1-note-1': '补牙',
        }),
      );
      expect(visits.map((v) => v.dateLabel), ['2026-03-04', '2025-01-02']);
      expect(visits.last.charts.single.treatment, '');
      expect(() => parseDentalCondition('not json'), throwsFormatException);
    });

    test('tooth text split/compose', () {
      final s = splitToothText('76E');
      expect(s.digits, {7, 6});
      expect(s.extra, 'E');
      expect(composeToothText(DentalQuadrant.topLeft, {6, 7}, 'E'), '76E');
      expect(composeToothText(DentalQuadrant.topRight, {6, 7}, ''), '67');
    });
  });

  group('form rules', () {
    test('age validation', () {
      expect(validatePatientAge(''), isNotNull);
      expect(validatePatientAge('abc'), isNotNull);
      expect(validatePatientAge('-1'), isNotNull);
      expect(validatePatientAge('200'), isNotNull);
      expect(validatePatientAge(' 45 '), isNull);
    });

    test('phones drop empties', () {
      expect(encodePatientPhones(['', ' ']), '[]');
      expect(encodePatientPhones(['', '13800138000']), '["13800138000"]');
    });

    test('record number never duplicates', () {
      expect(resolveNewMedicalRecordNumber(candidate: 1, max: 1023), 1024);
      expect(resolveNewMedicalRecordNumber(candidate: null, max: 5), 6);
      expect(resolveNewMedicalRecordNumber(candidate: 1030, max: 1023), 1030);
    });

    test('gender 未填 survives model round trip', () {
      expect(normalizePatientGender('未知'), '未填');
      expect(normalizePatientGender('女'), '女');
      final p = Patient(
        name: 'a',
        age: 1,
        gender: '未填',
        phone: '[]',
        firstVisitDate: DateTime(2026),
      );
      expect(Patient.fromMap(p.toMap()).gender, '未填');
    });
  });

  testWidgets('treatment presets persist custom items', (tester) async {
    SharedPreferences.setMockInitialValues({});
    expect(await TreatmentPresetStore.load(), TreatmentPresetStore.builtIn);
    await TreatmentPresetStore.save(['补牙', ' 自定义 ', '补牙', '']);
    expect(await TreatmentPresetStore.load(), ['补牙', '自定义']);
  });

  testWidgets('tooth picker returns selected teeth and treatment', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    DentalChartData? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await ToothPickerSheet.show(
                      context,
                      chart: DentalChartData(),
                      chartNumber: 1,
                    );
                  },
                  child: const Text('open'),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tooth-7')));
    await tester.tap(find.byKey(const ValueKey('tooth-6')));
    await tester.pump();
    await tester.tap(find.text('洁牙'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('picker-done')));
    await tester.pumpAndSettle();
    expect(result!.tooth(DentalQuadrant.topLeft), '76');
    expect(result!.treatment, '洁牙');
  });

  testWidgets('detail display groups by date with doctor chip', (tester) async {
    final json = encodeDentalCondition([
      DentalVisit(
        date: DateTime(2026, 10, 20),
        createdByDoctor: '会话医生',
        charts: [
          DentalChartData(
            teeth: {DentalQuadrant.bottomLeft: '6'},
            treatment: '种植一期',
          ),
          DentalChartData(treatment: '只写横线'),
        ],
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PatientDentalConditionDisplay(dentalConditionJson: json),
          ),
        ),
      ),
    );
    expect(find.text('2026-10-20'), findsOneWidget);
    expect(find.text('创建医生：会话医生'), findsOneWidget);
    expect(find.text('种植一期'), findsOneWidget);
    expect(find.text('只写横线'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('牙齿页无记录时默认今天一个空十字图，且不产生保存内容', (tester) async {
    List<DentalVisit>? changed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientDentalEditor(
            initialVisits: const [],
            currentDoctor: '王医生',
            onChanged: (v) => changed = v,
          ),
        ),
      ),
    );
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    expect(find.text(today), findsOneWidget);
    expect(find.byType(DentalCrossView), findsOneWidget);
    expect(changed, isNull);
    expect(
      encodeDentalCondition([
        DentalVisit(date: now, charts: [DentalChartData()]),
      ]),
      '',
    );
  });

  testWidgets('横线治疗文字居中', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DentalCrossView(chart: DentalChartData(treatment: '种植一期')),
        ),
      ),
    );
    expect(tester.widget<Text>(find.text('种植一期')).textAlign, TextAlign.center);
  });
}
