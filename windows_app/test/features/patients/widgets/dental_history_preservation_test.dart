import 'dart:convert';
import 'package:dentist_app_windows/models/dental_chart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final date in ['2024/3/5 19:29:06.434', '2024-03-05', '2024.3.5']) {
    test('未编辑历史原文、NULL、扩展字段和分组编号保留：$date', () {
      final data = {
        'schema': 1,
        'date-1': date,
        'created_by_doctor-1': null,
        'chart2-top-left-1': ' 6 ',
        'chart2-note-1': '旧治疗',
        'chart1-top-right-1': null,
        'custom-1': {'source': 'legacy'},
        'date-10': '2025-01-02',
        'chart1-note-10': '其他旧记录'
      };
      final raw = const JsonEncoder.withIndent('  ').convert(data);
      final rows = DentalChartRow.readRows(raw);
      addTearDown(() {
        for (final row in rows) {
          row.dispose();
        }
      });
      expect(DentalChartRow.encodeRows(rows, originalJson: raw), raw);
      rows.first.index = 0;
      rows.last.index = 1;
      final added = DentalChartRow(
          index: 0, date: DateTime(2026, 10, 31), createdByDoctor: '本次医生');
      addTearDown(added.dispose);
      added.chart1.noteController.text = '新增就诊';
      final appended = jsonDecode(
              DentalChartRow.encodeRows([added, ...rows], originalJson: raw))
          as Map;
      for (final entry in data.entries) {
        expect(appended[entry.key], entry.value, reason: entry.key);
      }
      expect(appended['date-11'], '2026-10-31');
      rows.last.chart2.noteController.text = '只改这条治疗';
      final edited =
          jsonDecode(DentalChartRow.encodeRows(rows, originalJson: raw)) as Map;
      expect(edited['chart2-note-1'], '只改这条治疗');
      for (final entry in data.entries.where((e) => e.key != 'chart2-note-1')) {
        expect(edited[entry.key], entry.value, reason: entry.key);
      }
      final removed =
          jsonDecode(DentalChartRow.encodeRows([rows.first], originalJson: raw))
              as Map;
      expect(removed['date-10'], '2025-01-02');
      expect(removed['date-1'], isNull);
    });
  }
  for (final raw in [
    'broken JSON',
    '[]',
    '{"date-2":"2025-02-30","chart1-note-2":"保留"}',
    '{"chart1-note-8":"缺日期的旧记录"}'
  ]) {
    test('无效历史不能补今天或降成空历史：$raw', () {
      expect(() => DentalChartRow.readRows(raw), throwsFormatException);
    });
  }
}
