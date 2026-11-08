import 'dart:convert';

import '../../../models/database_models.dart';
import '../../../utils/datetime_formatter.dart';

/// 只读统计：概览按初诊日期，月度就诊包含范围内的历史复诊，按患者去重。
class PatientStatistics {
  final List<Patient> patients;
  final DateTime start;
  final DateTime end;
  late final List<Patient> firstVisits =
      patients.where((p) => contains(p.firstVisitDate)).toList();
  int invalidVisitDates = 0;
  late final Map<String, List<Patient>> monthlyVisits = _monthlyVisits();

  PatientStatistics(this.patients, DateTime start, DateTime end)
    : start = DateTime(start.year, start.month, start.day),
      end = DateTime(end.year, end.month, end.day);

  bool contains(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(start) && !day.isAfter(end);
  }

  static DateTime earliestDate(List<Patient> patients, DateTime now) {
    var earliest = DateTime(now.year, now.month, now.day);
    for (final patient in patients) {
      if (patient.firstVisitDate.isBefore(earliest)) {
        earliest = patient.firstVisitDate;
      }
      for (final date in _visitDates(patient, () {})) {
        if (date.isBefore(earliest)) earliest = date;
      }
    }
    return DateTime(earliest.year, earliest.month, earliest.day);
  }

  static String monthKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';

  Map<String, List<Patient>> _months() {
    final result = <String, List<Patient>>{};
    for (
      var month = DateTime(start.year, start.month);
      !month.isAfter(end);
      month = DateTime(month.year, month.month + 1)
    ) {
      result[monthKey(month)] = [];
    }
    return result;
  }

  Map<String, List<Patient>> get monthlyFirstVisits {
    final result = _months();
    for (final patient in firstVisits) {
      result[monthKey(patient.firstVisitDate)]?.add(patient);
    }
    return result;
  }

  Map<String, List<Patient>> _monthlyVisits() {
    final result = _months();
    for (final patient in patients) {
      final months = <String>{};
      if (contains(patient.firstVisitDate)) {
        months.add(monthKey(patient.firstVisitDate));
      }
      for (final date in _visitDates(patient, () => invalidVisitDates++)) {
        if (contains(date)) months.add(monthKey(date));
      }
      for (final month in months) {
        result[month]?.add(patient);
      }
    }
    return result;
  }

  static Iterable<DateTime> _visitDates(
    Patient patient,
    void Function() onInvalid,
  ) sync* {
    final source = patient.dentalCondition;
    if (source == null || source.trim().isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      onInvalid();
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      onInvalid();
      return;
    }
    for (final entry in decoded.entries) {
      if (!RegExp(r'^date-\d+$').hasMatch(entry.key)) continue;
      try {
        yield DateTimeFormatter.calendarDateFromStored(entry.value);
      } on FormatException {
        onInvalid();
      }
    }
  }

  Map<String, List<Patient>> get genders => _group(
    (p) => p.gender == '男' || p.gender == '女' ? p.gender : '未填写／其他',
    ['男', '女', '未填写／其他'],
  );

  Map<String, List<Patient>> get ages => _group((p) {
    if (p.age < 0) return '未知';
    if (p.age <= 18) return '0–18 岁';
    if (p.age <= 30) return '19–30 岁';
    if (p.age <= 45) return '31–45 岁';
    if (p.age <= 60) return '46–60 岁';
    return '60 岁以上';
  }, ['0–18 岁', '19–30 岁', '31–45 岁', '46–60 岁', '60 岁以上']);

  double? get averageAge {
    final known = firstVisits.where((p) => p.age >= 0).toList();
    return known.isEmpty
        ? null
        : known.fold<int>(0, (sum, p) => sum + p.age) / known.length;
  }

  Map<String, List<Patient>> get addresses =>
      _group((p) => mainAddress(p.address));

  static String mainAddress(String? value) {
    final address = value?.trim() ?? '';
    if (address.isEmpty) return '未填写';
    for (final suffix in ['市', '区', '县']) {
      final index = address.indexOf(suffix);
      if (index >= 0) return address.substring(0, index + 1);
    }
    return address;
  }

  Map<String, List<Patient>> _group(
    String Function(Patient) key, [
    List<String> initial = const [],
  ]) {
    final result = {for (final label in initial) label: <Patient>[]};
    for (final patient in firstVisits) {
      result.putIfAbsent(key(patient), () => []).add(patient);
    }
    return result;
  }
}
