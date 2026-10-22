import 'package:flutter_test/flutter_test.dart';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';

void main() {
  final year = DateTime.now().year;

  group('预约日期写法', () {
    test('带年份：YYYYMMDD 与 YYYY,M,D 各种分隔符', () {
      for (final raw in [
        '20261011',
        '2026,10,11',
        '2026，10，11',
        '2026.10.11',
        '2026/10/11',
        '2026-10-11',
        '2026年10月11日',
      ]) {
        expect(parseDateOnly(raw), DateTime(2026, 10, 11), reason: raw);
      }
    });

    test('不带年份按今年：M,D 与其他分隔符', () {
      for (final raw in [
        '10,11',
        '10，11',
        '10.11',
        '10/11',
        '10-11',
        '10月11日',
      ]) {
        expect(parseDateOnly(raw), DateTime(year, 10, 11), reason: raw);
      }
    });

    test('年份 + MMDD：2026,1011／2026 1011／全角逗号', () {
      for (final raw in ['2026,1011', '2026，1011', '2026 1011']) {
        expect(parseDateOnly(raw), DateTime(2026, 10, 11), reason: raw);
      }
    });

    test('年份 + 3 位月日有歧义：返回 null 交给用户', () {
      expect(parseDateOnly('2026,111'), isNull);
      expect(parseDateOnly('2026，111'), isNull);
    });

    test('非法日期返回 null', () {
      expect(parseDateOnly('20261332'), isNull);
      expect(parseDateOnly('2,30'), isNull);
      expect(parseDateOnly('下周二'), isNull);
    });
  });

  group('预约日期早于就诊日期需确认（不自动跨年）', () {
    final today = DateTime(2026, 10, 21);

    test('无年份且早于就诊日期：保持今年并标记', () {
      final date = parseDateOnly('3,5', defaultYear: 2026)!;
      expect(date, DateTime(2026, 3, 5));
      expect(appointmentDateBeforeVisit(date, '10.21', today: today), isTrue);
    });

    test('晚于或等于就诊日期不标记', () {
      expect(
        appointmentDateBeforeVisit(
          DateTime(2026, 10, 28),
          '10.21',
          today: today,
        ),
        isFalse,
      );
      expect(
        appointmentDateBeforeVisit(
          DateTime(2026, 10, 21),
          '10.21',
          today: today,
        ),
        isFalse,
      );
    });

    test('没有就诊日期时与今天比较', () {
      expect(
        appointmentDateBeforeVisit(DateTime(2026, 10, 20), null, today: today),
        isTrue,
      );
      expect(
        appointmentDateBeforeVisit(DateTime(2026, 10, 22), null, today: today),
        isFalse,
      );
    });
  });
}
