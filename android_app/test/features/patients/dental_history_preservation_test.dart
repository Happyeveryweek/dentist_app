import 'dart:convert';

import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final raw in [
    '2022/7/27 00:00:00',
    '2022/12/4 00:00:00',
    '2024/3/5 19:29:06.434',
    '2025/11/6 00:00:00',
    '2025-11-06',
    '2025-11-06T12:00:00.000Z',
  ]) {
    test('旧日期正确显示且新增／编辑其他就诊不改变原文：$raw', () {
      final parts =
          raw
              .split(RegExp('[ T]'))
              .first
              .split(RegExp('[-/]'))
              .map(int.parse)
              .toList();
      final original = {
        'date-3': raw,
        'created_by_doctor-3': null,
        'chart2-top-left-3': ' 6 ',
        'chart2-top-right-3': null,
        'chart2-note-3': '治疗',
        'custom-3': '保留的扩展字段',
      };
      final visits = parseDentalCondition(jsonEncode(original));
      expect(visits.single.date, DateTime(parts[0], parts[1], parts[2]));
      expect(jsonDecode(encodeDentalCondition(visits)), original);
      final appended =
          jsonDecode(
                encodeDentalCondition([
                  ...visits.map((v) => v.copyWith()),
                  DentalVisit(
                    date: DateTime(2026, 10, 31),
                    charts: [DentalChartData(treatment: '新就诊')],
                  ),
                ]),
              )
              as Map<String, dynamic>;
      for (final entry in original.entries) {
        expect(appended.containsKey(entry.key), isTrue);
        expect(appended[entry.key], entry.value);
      }
      expect(appended['date-4'], '2026-10-31');
      final edited = visits.single.copyWith(
        charts: [visits.single.charts.single.copyWith(treatment: '手工修改')],
      );
      final saved =
          jsonDecode(encodeDentalCondition([edited])) as Map<String, dynamic>;
      expect(saved['date-3'], raw);
      expect(saved['chart2-top-left-3'], ' 6 ');
      expect(saved['chart2-note-3'], '手工修改');
      expect(saved.keys.toSet(), original.keys.toSet());
      final sameDay = jsonDecode(
        encodeDentalCondition([
          visits.single.copyWith(
            charts: [
              ...visits.single.charts,
              DentalChartData(treatment: '同日新增'),
            ],
          ),
        ]),
      );
      for (final entry in original.entries) {
        expect(sameDay[entry.key], entry.value, reason: '同日新增不能移动或改写旧槽位');
      }
      expect(sameDay['chart1-note-3'], '同日新增');
    });
  }
  for (final raw in ['2025-02-30', 'not a date', '']) {
    test('无效旧日期显式报错，不能替换成今天：$raw', () {
      expect(
        () => parseDentalCondition(
          jsonEncode({'date-0': raw, 'chart1-note-0': '旧记录'}),
        ),
        throwsFormatException,
      );
    });
  }
  test('追加同日十字不改其他旧日期和内容', () {
    final raw = jsonEncode({
      'date-0': '2022/7/27 00:00:00',
      'chart1-note-0': '原治疗',
      'date-2': '2025-01-01',
      'chart1-note-2': '另一组',
    });
    final visits = parseDentalCondition(raw);
    final target = visits.last;
    final saved = jsonDecode(
      encodeDentalCondition([
        visits.first,
        target.copyWith(
          charts: [...target.charts, DentalChartData(treatment: '手动新增')],
        ),
      ]),
    );
    expect(saved['date-0'], '2022/7/27 00:00:00');
    expect(saved['chart1-note-0'], '原治疗');
    expect(saved['chart2-note-0'], '手动新增');
    expect(saved['date-2'], '2025-01-01');
    expect(saved['chart1-note-2'], '另一组');
  });
}
