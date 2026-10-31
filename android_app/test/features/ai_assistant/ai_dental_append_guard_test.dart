import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('识别日期不将不存在的日期自动滚动成另一天', () {
    expect(parseDateOnly('2025-02-30'), isNull);
    expect(parseDateOnly('2025/13/1'), isNull);
    expect(parseDateOnly('2024/2/29 00:00:00'), DateTime(2024, 2, 29));
  });
  const before = {
    'date-0': '2022/7/27 00:00:00',
    'created_by_doctor-0': null,
    'chart1-top-right-0': '123',
    'chart1-top-left-0': '',
    'chart1-note-0': '烤瓷',
    'chart2-top-left-0': '',
    'chart2-note-0': '',
  };
  test('同日追加仅使用全空十字，旧日期和原字段保持原样', () {
    final result = mergeDentalCrosses(
      existingJson: jsonEncode(before),
      date: '2022-07-27',
      incoming: const [ToothCross(topLeft: '6', note: '新增')],
    );
    expect(preservesDentalHistory(jsonEncode(before), result.json), isTrue);
    final after = jsonDecode(result.json);
    for (final entry in before.entries) {
      if (!entry.key.startsWith('chart2-')) {
        expect(after[entry.key], entry.value);
      }
    }
    expect(after['chart2-top-left-0'], '6');
  });
  test('不允许改日期、医生、旧牙位、旧项目或补写已有十字的空象限', () {
    for (final patch in [
      {'date-0': '2026-10-31'},
      {'created_by_doctor-0': '另一位医生'},
      {'chart1-top-right-0': '124'},
      {'chart1-note-0': '新项目'},
      {'chart1-top-left-0': '6'},
    ]) {
      expect(
        preservesDentalHistory(
          jsonEncode(before),
          jsonEncode({...before, ...patch}),
        ),
        isFalse,
      );
    }
    expect(preservesDentalHistory(jsonEncode(before), '{}'), isFalse);
  });
  test('损坏或非对象历史不能降为空库再写入', () {
    for (final raw in ['not-json', '[]', 'null']) {
      expect(
        () => mergeDentalCrosses(
          existingJson: raw,
          date: '2026-10-31',
          incoming: const [ToothCross(note: '新增')],
        ),
        throwsFormatException,
      );
      expect(() => preservesDentalHistory(raw, '{}'), throwsFormatException);
    }
  });
  test('缺日期的历史分组也不能被新分组编号覆盖', () {
    final raw = jsonEncode({'chart1-note-8': '缺日期但必须保留'});
    final result = mergeDentalCrosses(
      existingJson: raw,
      date: '2026-10-31',
      incoming: const [ToothCross(note: '新增')],
    );
    expect(jsonDecode(result.json)['chart1-note-8'], '缺日期但必须保留');
    expect(jsonDecode(result.json)['date-9'], '2026-10-31');
  });
}
