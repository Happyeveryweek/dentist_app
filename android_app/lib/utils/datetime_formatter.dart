import 'package:intl/intl.dart';

/// 统一的时间格式处理工具类
/// 统一使用 YYYY-MM-DD HH:MM:SS 格式，兼容MySQL和SQLite
class DateTimeFormatter {
  // 统一的数据库时间格式：YYYY-MM-DD HH:MM:SS
  static final DateFormat _dbFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  /// 将DateTime转换为数据库标准格式字符串
  /// 返回格式：2025-10-23 18:02:32
  /// 确保使用本地时间而不是UTC时间
  static String toDbString(DateTime dateTime) {
    // 如果是UTC时间，转换为本地时间
    final localDateTime = dateTime.isUtc ? dateTime.toLocal() : dateTime;
    return _dbFormat.format(localDateTime);
  }

  /// 读取已有日期，兼容旧斜杠／点分日期、单数字月日、毫秒和 ISO 时间。
  /// 无效输入不能生成一个可被写回的当前日期。
  static DateTime fromStored(Object? value) {
    if (value is DateTime) return value;
    if (value is! String || value.trim().isEmpty) {
      throw const FormatException('原记录日期未填写或类型无效，请核对原始数据');
    }
    return fromDbString(value);
  }

  /// 就诊等业务日期保留纸面日历日期，不因时间尾部的时区跨天。
  static DateTime calendarDateFromStored(Object? value) {
    final parsed = fromStored(value);
    if (value is String) {
      return fromDbString(value.trim().split(RegExp('[ Tt]')).first);
    }
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  static DateTime fromDbString(String value) {
    final text = value
        .trim()
        .replaceAll('年', '-')
        .replaceAll('月', '-')
        .replaceAll('日', '');
    final match = RegExp(
      r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2})(?:[.,](\d{1,9}))?)?(Z|[+-]\d{2}:?\d{2})?)?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) throw const FormatException('原记录日期格式无效，请核对原始数据');
    int part(int group) => int.parse(match[group] ?? '0');
    final year = part(1), month = part(2), day = part(3);
    final hour = part(4), minute = part(5), second = part(6);
    final date = DateTime(year, month, day);
    if (year < 1 ||
        date.year != year ||
        date.month != month ||
        date.day != day ||
        hour > 23 ||
        minute > 59 ||
        second > 59) {
      throw const FormatException('原记录包含不存在的日期或时间，请核对原始数据');
    }
    final zone = match[8] ?? '';
    if (zone.isNotEmpty && zone.toUpperCase() != 'Z') {
      final digits = zone.substring(1).replaceAll(':', '');
      if (int.parse(digits.substring(0, 2)) > 23 ||
          int.parse(digits.substring(2)) > 59) {
        throw const FormatException('原记录时区无效，请核对原始数据');
      }
    }
    String pad(int n) => n.toString().padLeft(2, '0');
    final fraction = match[7];
    final normalized =
        '${year.toString().padLeft(4, '0')}-${pad(month)}-${pad(day)}'
        'T${pad(hour)}:${pad(minute)}:${pad(second)}'
        '${fraction == null ? '' : '.$fraction'}$zone';
    final parsed = DateTime.parse(normalized);
    return parsed.isUtc ? parsed.toLocal() : parsed;
  }

  /// 获取当前时间的数据库格式字符串
  /// 确保使用本地时间
  static String nowDbString() {
    return toDbString(DateTime.now()); // DateTime.now() 默认返回本地时间
  }

  /// 系统本地时间；不能手工偏移 UTC 后再次按本地时区格式化。
  static DateTime nowLocal() => DateTime.now();
}
