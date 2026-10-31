import 'dart:convert';

import 'package:intl/intl.dart';
import '../../../utils/datetime_formatter.dart';

/// 十字图四个象限（医生视角：左上=患者右上）。
enum DentalQuadrant { topLeft, topRight, bottomLeft, bottomRight }

extension DentalQuadrantKey on DentalQuadrant {
  String get key => switch (this) {
    DentalQuadrant.topLeft => 'top-left',
    DentalQuadrant.topRight => 'top-right',
    DentalQuadrant.bottomLeft => 'bottom-left',
    DentalQuadrant.bottomRight => 'bottom-right',
  };

  String get label => switch (this) {
    DentalQuadrant.topLeft => '左上',
    DentalQuadrant.topRight => '右上',
    DentalQuadrant.bottomLeft => '左下',
    DentalQuadrant.bottomRight => '右下',
  };

  /// 左侧象限牙位从 8 到 1 排列（靠中线为 1）。
  bool get isLeft =>
      this == DentalQuadrant.topLeft || this == DentalQuadrant.bottomLeft;
}

/// 旧版默认备注占位文字，读取时视为空。
bool isLegacyNotePlaceholder(String text) =>
    RegExp(r'^请在此输入图表\d的备注$').hasMatch(text.trim());

/// 单个十字图：四象限牙位 + 横线上的治疗文字（存于 chartN-note）。
class DentalChartData {
  final Map<DentalQuadrant, String> teeth;
  final String treatment;

  DentalChartData({Map<DentalQuadrant, String>? teeth, this.treatment = ''})
    : teeth = {
        for (final q in DentalQuadrant.values) q: (teeth?[q] ?? '').trim(),
      };

  String tooth(DentalQuadrant q) => teeth[q] ?? '';

  bool get hasTeeth => teeth.values.any((v) => v.isNotEmpty);

  /// 只有横线文字也算有效；全部为空才不保存。
  bool get isEmpty => !hasTeeth && treatment.trim().isEmpty;

  DentalChartData copyWith({
    Map<DentalQuadrant, String>? teeth,
    String? treatment,
  }) => DentalChartData(
    teeth: teeth ?? this.teeth,
    treatment: treatment ?? this.treatment,
  );

  @override
  bool operator ==(Object other) =>
      other is DentalChartData &&
      other.treatment.trim() == treatment.trim() &&
      DentalQuadrant.values.every((q) => other.tooth(q) == tooth(q));

  @override
  int get hashCode => Object.hash(
    treatment.trim(),
    Object.hashAll(DentalQuadrant.values.map(tooth)),
  );
}

/// 一次就诊（一个日期）最多 3 个十字图。
class DentalVisit {
  static const int maxCharts = 3;

  final DateTime date;
  final String createdByDoctor;
  final List<DentalChartData> charts;
  _DentalVisitSource? _source;

  DentalVisit({
    required this.date,
    this.createdByDoctor = '',
    List<DentalChartData>? charts,
  }) : charts = List.of(charts ?? const []);

  List<DentalChartData> get nonEmptyCharts =>
      charts.where((c) => !c.isEmpty).take(maxCharts).toList();

  String get dateLabel => DateFormat('yyyy-MM-dd').format(date);

  DentalVisit copyWith({
    DateTime? date,
    String? createdByDoctor,
    List<DentalChartData>? charts,
  }) => DentalVisit(
    date: date ?? this.date,
    createdByDoctor: createdByDoctor ?? this.createdByDoctor,
    charts: charts ?? this.charts,
  ).._source = _source;
}

class _DentalVisitSource {
  _DentalVisitSource(this.index, this.fields, DentalVisit visit, this.slots)
    : date = visit.date,
      doctor = visit.createdByDoctor,
      charts = List.of(visit.charts);

  final int index;
  final Map<String, dynamic> fields;
  final DateTime date;
  final String doctor;
  final List<DentalChartData> charts;
  final List<int> slots;
}

DateTime? _parseDate(String raw) {
  try {
    return DateTimeFormatter.calendarDateFromStored(raw);
  } on FormatException {
    return null;
  }
}

/// 解析扁平 JSON（date-i / created_by_doctor-i / chartN-xxx-i / chartN-note-i），
/// 与 Windows 端格式一致。返回按日期倒序的就诊列表。
List<DentalVisit> parseDentalCondition(String? json) {
  if (json == null || json.trim().isEmpty) return [];
  final decoded = jsonDecode(json);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('牙位历史不是有效的记录对象');
  }
  final data = decoded;
  String value(String key) => data[key]?.toString() ?? '';

  final indexes = <int>{};
  for (final key in data.keys) {
    final idx = int.tryParse(key.split('-').last);
    if (idx != null) indexes.add(idx);
  }
  final visits = <DentalVisit>[];
  for (final i in indexes.toList()..sort()) {
    final charts = <DentalChartData>[];
    for (var n = 1; n <= DentalVisit.maxCharts; n++) {
      final note = value('chart$n-note-$i');
      charts.add(
        DentalChartData(
          teeth: {
            for (final q in DentalQuadrant.values)
              q: value('chart$n-${q.key}-$i'),
          },
          treatment: isLegacyNotePlaceholder(note) ? '' : note.trim(),
        ),
      );
    }
    final date = _parseDate(value('date-$i'));
    final nonEmpty = charts.where((c) => !c.isEmpty).toList();
    if (date == null) {
      throw FormatException('第 ${i + 1} 组历史牙位日期无效，已保留原数据');
    }
    final visit = DentalVisit(
      date: date,
      createdByDoctor: value('created_by_doctor-$i').trim(),
      charts: nonEmpty,
    );
    visit._source = _DentalVisitSource(
      i,
      {
        for (final entry in data.entries)
          if (entry.key.endsWith('-$i') ||
              !RegExp(r'-\d+$').hasMatch(entry.key))
            entry.key: entry.value,
      },
      visit,
      [
        for (var n = 0; n < charts.length; n++)
          if (!charts[n].isEmpty) n + 1,
      ],
    );
    visits.add(visit);
  }
  visits.sort((a, b) => b.date.compareTo(a.date));
  return visits;
}

/// 序列化：跳过完全为空的图表与没有任何图表的就诊；只有横线文字的图表保留。
/// 有效图表依次写入 chart1..chart3，其余槽位写空串（Windows 端按固定 3 槽读取）。
String encodeDentalCondition(List<DentalVisit> visits) {
  final sorted = [
    for (final v in visits)
      if (v._source != null || v.nonEmptyCharts.isNotEmpty) v,
  ]..sort((a, b) => b.date.compareTo(a.date));
  if (sorted.isEmpty) return '';
  final result = <String, dynamic>{};
  var nextIndex = 0;
  for (final visit in sorted) {
    final index = visit._source?.index;
    if (index != null && index >= nextIndex) nextIndex = index + 1;
  }
  for (final visit in sorted) {
    final source = visit._source;
    final i = source?.index ?? nextIndex++;
    if (source != null) result.addAll(source.fields);
    final charts = visit.nonEmptyCharts;
    if (source == null || visit.date != source.date) {
      result['date-$i'] = visit.dateLabel;
    }
    if (source == null || visit.createdByDoctor != source.doctor) {
      result['created_by_doctor-$i'] = visit.createdByDoctor;
    }
    if (source != null) {
      final assigned = <int, DentalChartData>{};
      final matched = <int>{};
      // 先固定未改动的旧十字；新增／移除不会挪动其他旧十字的槽位。
      for (var n = 0; n < charts.length; n++) {
        for (var old = 0; old < source.charts.length; old++) {
          final slot = source.slots[old];
          if (!assigned.containsKey(slot) && charts[n] == source.charts[old]) {
            assigned[slot] = charts[n];
            matched.add(n);
            break;
          }
        }
      }
      for (var n = 0; n < charts.length; n++) {
        if (matched.contains(n)) continue;
        final originalSlot = n < source.slots.length ? source.slots[n] : null;
        final slot =
            originalSlot != null && !assigned.containsKey(originalSlot)
                ? originalSlot
                : [
                  for (var s = 1; s <= DentalVisit.maxCharts; s++)
                    if (!assigned.containsKey(s)) s,
                ].first;
        assigned[slot] = charts[n];
      }
      for (var slot = 1; slot <= DentalVisit.maxCharts; slot++) {
        final chart = assigned[slot];
        final old = source.slots.indexOf(slot);
        final previous = old < 0 ? null : source.charts[old];
        if (chart == null && previous == null) continue;
        for (final q in DentalQuadrant.values) {
          if (chart?.tooth(q) != previous?.tooth(q)) {
            result['chart$slot-${q.key}-$i'] = chart?.tooth(q) ?? '';
          }
        }
        if (chart?.treatment.trim() != previous?.treatment.trim()) {
          result['chart$slot-note-$i'] = chart?.treatment.trim() ?? '';
        }
      }
      continue;
    }
    for (var n = 1; n <= DentalVisit.maxCharts; n++) {
      final chart = n <= charts.length ? charts[n - 1] : null;
      for (final q in DentalQuadrant.values) {
        result['chart$n-${q.key}-$i'] = chart?.tooth(q) ?? '';
      }
      result['chart$n-note-$i'] = chart?.treatment.trim() ?? '';
    }
  }
  return jsonEncode(result);
}

/// 按牙位文本拆出数字 1-8 与其他内容（字母、自由文本）。
({Set<int> digits, String extra}) splitToothText(String text) {
  final digits = <int>{};
  final extra = StringBuffer();
  for (final ch in text.split('')) {
    final d = int.tryParse(ch);
    if (d != null && d >= 1 && d <= 8) {
      digits.add(d);
    } else if (ch.trim().isNotEmpty) {
      extra.write(ch);
    }
  }
  return (digits: digits, extra: extra.toString());
}

/// 组合牙位文本：左侧象限按 8→1，右侧按 1→8，然后拼接其他内容。
String composeToothText(DentalQuadrant q, Set<int> digits, String extra) {
  final ordered = digits.toList()..sort();
  final list = q.isLeft ? ordered.reversed : ordered;
  return '${list.join()}${extra.trim()}';
}
