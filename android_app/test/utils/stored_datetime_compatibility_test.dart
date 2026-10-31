import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/utils/datetime_formatter.dart';
import 'package:dentist_app/utils/map_parser.dart';

void main() {
  test('就诊日期兼容时间尾部，但不因时区改变原日历日期', () {
    for (final raw in [
      '2024/3/5 19:29:06.434',
      '2024.3.5',
      '2024年3月5日',
      '2024-03-05T23:30:00Z',
    ]) {
      expect(
        DateTimeFormatter.calendarDateFromStored(raw),
        DateTime(2024, 3, 5),
      );
    }
  });
  test('本地当前时间不能仍标记 UTC 或被二次加时区', () {
    final now = DateTime.now();
    final local = DateTimeFormatter.nowLocal();
    expect(local.isUtc, isFalse);
    expect(local.difference(now).inSeconds.abs(), lessThan(2));
    final stored = DateTimeFormatter.fromDbString(
      DateTimeFormatter.toDbString(local),
    );
    expect(stored.difference(now).inSeconds.abs(), lessThan(2));
  });
  final supported = {
    '2024/3/5 19:29:06.434': DateTime(2024, 3, 5, 19, 29, 6, 434),
    '2024/03/05 19:29:06': DateTime(2024, 3, 5, 19, 29, 6),
    '2024-3-5': DateTime(2024, 3, 5),
    '2024.3.5': DateTime(2024, 3, 5),
    '2024年3月5日': DateTime(2024, 3, 5),
    '2024-03-05T19:29:06.123456': DateTime(2024, 3, 5, 19, 29, 6, 123, 456),
    '2024-03-05T19:29:06Z': DateTime.utc(2024, 3, 5, 19, 29, 6).toLocal(),
    '2024-03-05T19:29:06+08:00': DateTime.utc(2024, 3, 5, 11, 29, 6).toLocal(),
    '2024-03-05T19:29:06-0530': DateTime.utc(2024, 3, 6, 0, 59, 6).toLocal(),
    '2024-02-29': DateTime(2024, 2, 29),
    '2024/3/5 9:2:3': DateTime(2024, 3, 5, 9, 2, 3),
  };
  for (final entry in supported.entries) {
    test('兼容合法旧日期并保留年月日及精度：${entry.key}', () {
      expect(DateTimeFormatter.fromDbString(entry.key), entry.value);
      expect(
        MapParser({'date': entry.key}, context: 'test').dateTime('date'),
        entry.value,
      );
    });
  }
  for (final raw in <Object?>[
    null,
    '',
    'bad',
    '2025-02-30',
    '2025/13/1',
    '2024-01-01 24:00:00',
    '2024-01-01 12:60:00',
    '2024-01-01 12:00:60',
    '2024-01-01T12:00:00+24:00',
    true,
  ]) {
    test('损坏日期不能变成今天：$raw', () {
      expect(() => DateTimeFormatter.fromStored(raw), throwsFormatException);
      expect(
        () => MapParser({'date': raw}, context: 'test').dateTime('date'),
        throwsFormatException,
      );
    });
  }
  test('已有 DateTime 不重建日期，新建当前时间入口仍可用', () {
    final date = DateTime(2020, 1, 2, 3, 4, 5);
    expect(DateTimeFormatter.fromStored(date), same(date));
    expect(
      DateTimeFormatter.fromDbString(DateTimeFormatter.nowDbString()).year,
      DateTime.now().year,
    );
  });
}
