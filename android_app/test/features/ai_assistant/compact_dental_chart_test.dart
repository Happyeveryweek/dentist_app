import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/widgets/compact_dental_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final json = jsonEncode({
    'date-1': '2026-10-01',
    'chart1-top-left-1': '6',
    'chart1-note-1': '龋齿',
    'chart2-note-1': '请在此输入图表2的备注',
    'date-2': '2026-10-15',
    'created_by_doctor-2': '王医生',
    'chart1-top-right-2': '7',
    'chart3-bottom-left-2': '5',
    'date-3': '2026-09-01',
  });

  test('只保留有内容的日期和十字图，按日期倒序', () {
    final visits = parseDentalVisits(json);
    expect(visits.map((v) => v.date), ['2026-10-15', '2026-10-01']);
    expect(visits.first.charts, hasLength(2));
    expect(visits.first.doctor, '王医生');
    expect(visits.last.charts.single.note, '龋齿');
  });

  testWidgets('窄屏 3 个十字不溢出', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: CompactDentalChart(dentalConditionJson: json),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('龋齿'), findsOneWidget);
    expect(find.text('王医生'), findsOneWidget);
  });

  testWidgets('highlight 标出本次新增的十字', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: CompactDentalChart(
              dentalConditionJson: json,
              highlight: const {'2:3'},
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('compact-cross-new')), findsOneWidget);
    expect(parseDentalVisits(json).first.charts.last.slot, '2:3');
  });

  testWidgets('只有本次新增的十字淡蓝底，已有十字不高亮', (tester) async {
    final data = jsonEncode({
      'date-1': '2026-10-18',
      'chart1-top-left-1': '6',
      'chart2-note-1': '旧备注',
      'date-2': '2026-10-20',
      'chart1-top-right-2': '7',
      'chart2-bottom-left-2': '5',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CompactDentalChart(
            dentalConditionJson: data,
            highlight: const {'2:2'},
          ),
        ),
      ),
    );
    final isNew = find.byKey(const ValueKey('compact-cross-new'));
    expect(isNew, findsOneWidget);
    expect(
      find.descendant(of: isNew, matching: find.text('5')),
      findsOneWidget,
    );
    for (final old in ['6', '旧备注', '7']) {
      expect(find.ancestor(of: find.text(old), matching: isNew), findsNothing);
    }
    expect(find.text('新'), findsOneWidget);
  });
}
