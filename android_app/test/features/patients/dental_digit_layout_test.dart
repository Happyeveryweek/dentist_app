import 'dart:convert';

import 'package:dentist_app/features/appointments/widgets/appointment_teeth_crosses.dart';
import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/features/patients/widgets/dental_cross_view.dart';
import 'package:dentist_app/features/patients/widgets/dental_quadrant_selector.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/models/patient_medical_record.dart';
import 'package:dentist_app/screens/medical_record_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _teeth = {
  DentalQuadrant.topLeft: '87654321',
  DentalQuadrant.topRight: '12345678',
  DentalQuadrant.bottomLeft: 'EDCBA',
  DentalQuadrant.bottomRight: '12345678ABCDE',
};

void _expectSingleLine(WidgetTester tester) {
  for (final value in _teeth.values) {
    final text = find.text(value);
    expect(text, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    expect(paragraph.text.toPlainText(), value);
    expect(
      paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: value.length),
      ),
      hasLength(1),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    final fitted = find.ancestor(of: text, matching: find.byType(FittedBox));
    expect(fitted, findsOneWidget);
    final box = tester.renderObject<RenderBox>(fitted);
    final start = paragraph.localToGlobal(Offset.zero, ancestor: box);
    final end = paragraph.localToGlobal(
      paragraph.size.bottomRight(Offset.zero),
      ancestor: box,
    );
    expect(start.dx, greaterThanOrEqualTo(-0.01));
    expect(start.dy, greaterThanOrEqualTo(-0.01));
    expect(end.dx, lessThanOrEqualTo(box.size.width + 0.01));
    expect(end.dy, lessThanOrEqualTo(box.size.height + 0.01));
  }
  expect(tester.takeException(), isNull);
}

void main() {
  for (final scale in [1.0, 2.0]) {
    for (final mode in ['调整象限', '患者详情', '患者编辑', '预约双十字']) {
      testWidgets('$mode 长牙位在窄屏 $scale 倍字体下完整单行显示', (tester) async {
        final chart = DentalChartData(teeth: _teeth, treatment: '拔除');
        final child = switch (mode) {
          '调整象限' => DentalQuadrantSelector(
            teeth: _teeth,
            selected: DentalQuadrant.bottomRight,
            onSelected: (_) {},
          ),
          '预约双十字' => AppointmentTeethCrosses(
            teethData: [
              {for (final entry in _teeth.entries) entry.key.name: entry.value},
              {for (final q in DentalQuadrant.values) q.name: ''},
            ],
          ),
          _ => DentalCrossView(
            chart: chart,
            compact: mode == '患者详情',
            onQuadrantTap: mode == '患者编辑' ? (_) {} : null,
          ),
        };
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SizedBox(width: mode == '患者详情' ? 104 : 320, child: child),
              ),
            ),
          ),
        );
        _expectSingleLine(tester);
        if (mode == '调整象限') {
          await tester.tap(find.byKey(const ValueKey('select-top-left')));
        } else if (mode == '患者编辑') {
          expect(
            find.byKey(const ValueKey('quadrant-top-left')),
            findsOneWidget,
          );
        }
      });
    }
  }

  testWidgets('病历详情关联牙位完整单行显示，原日期和象限不变', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dental = jsonEncode({
      'date-0': '2026-10-28',
      for (final entry in _teeth.entries)
        'chart1-${entry.key.key}-0': entry.value,
      'chart1-note-0': '拔除',
    });
    final patient = Patient(
      id: 1,
      name: '测试患者',
      age: 30,
      gender: '女',
      phone: '',
      dentalCondition: dental,
    );
    final record = PatientMedicalRecord(
      patientId: 1,
      recordNumber: '1',
      recordDate: DateTime(2026, 10, 28),
      selectedDentalConditionDate: '2026-10-28',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MedicalRecordDetailScreen(patient: patient, record: record),
      ),
    );
    _expectSingleLine(tester);
    expect(patient.dentalCondition, dental);
    expect(record.selectedDentalConditionDate, '2026-10-28');
  });
}
