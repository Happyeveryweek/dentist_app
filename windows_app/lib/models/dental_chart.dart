import 'package:flutter/material.dart';
import 'dart:convert';
import '../utils/datetime_formatter.dart';

// 定义牙齿图表类
class DentalChart {
  final TextEditingController topLeftController = TextEditingController();
  final TextEditingController topRightController = TextEditingController();
  final TextEditingController bottomLeftController = TextEditingController();
  final TextEditingController bottomRightController = TextEditingController();
  final TextEditingController noteController =
      TextEditingController(); // 添加备注控制器

  String topLeft = '';
  String topRight = '';
  String bottomLeft = '';
  String bottomRight = '';
  String note = ''; // 添加备注字段

  void dispose() {
    topLeftController.dispose();
    topRightController.dispose();
    bottomLeftController.dispose();
    bottomRightController.dispose();
    noteController.dispose(); // 释放备注控制器
  }
}

// 定义牙齿图表行类
class DentalChartRow {
  int index;
  DateTime date;
  String? createdByDoctor; // 创建此牙齿状况的医生姓名
  DentalChart chart1 = DentalChart();
  DentalChart chart2 = DentalChart();
  DentalChart chart3 = DentalChart();
  int? _sourceIndex;
  Map<String, dynamic>? _sourceFields;
  Map<String, String>? _sourceView;

  DentalChartRow({
    required this.index,
    required this.date,
    this.createdByDoctor,
  });

  factory DentalChartRow.fromStored(Map<String, dynamic> data, int index) {
    String text(String key) {
      final value = data['$key-$index'];
      if (value == null) return '';
      if (value is String || value is num) return value.toString();
      throw const FormatException('历史牙位字段格式无效，原记录保持不变');
    }

    final row = DentalChartRow(
        index: index,
        date: DateTimeFormatter.calendarDateFromStored(data['date-$index']),
        createdByDoctor: text('created_by_doctor'));
    final charts = [row.chart1, row.chart2, row.chart3];
    for (var n = 0; n < charts.length; n++) {
      final chart = charts[n];
      chart.topLeftController.text = text('chart${n + 1}-top-left');
      chart.topRightController.text = text('chart${n + 1}-top-right');
      chart.bottomLeftController.text = text('chart${n + 1}-bottom-left');
      chart.bottomRightController.text = text('chart${n + 1}-bottom-right');
      chart.noteController.text = text('chart${n + 1}-note');
    }
    row._sourceIndex = index;
    row._sourceFields = {
      for (final entry in data.entries)
        if (entry.key.endsWith('-$index')) entry.key: entry.value
    };
    row._sourceView = row._view();
    return row;
  }

  static Map<String, dynamic> _decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('牙位历史不是有效的记录对象');
    }
    return decoded;
  }

  static List<DentalChartRow> readRows(String? raw) {
    if (raw == null || raw.trim().isEmpty) return [];
    final data = _decode(raw);
    final indexes = <int>{};
    for (final key in data.keys) {
      final match = RegExp(r'-(\d+)$').firstMatch(key);
      if (match != null) indexes.add(int.parse(match[1]!));
    }
    if (data.isNotEmpty && indexes.isEmpty) {
      throw const FormatException('牙位历史缺少日期分组');
    }
    final rows = <DentalChartRow>[];
    try {
      for (final i in indexes) {
        rows.add(DentalChartRow.fromStored(data, i));
      }
    } on FormatException {
      for (final row in rows) {
        row.dispose();
      }
      rethrow;
    }
    return rows..sort((a, b) => b.date.compareTo(a.date));
  }

  Map<String, String> _view() {
    String pad(int value) => value.toString().padLeft(2, '0');
    final result = <String, String>{
      'date':
          '${date.year.toString().padLeft(4, '0')}-${pad(date.month)}-${pad(date.day)}',
      'created_by_doctor': createdByDoctor ?? '',
    };
    final charts = [chart1, chart2, chart3];
    for (var n = 0; n < charts.length; n++) {
      final chart = charts[n];
      result.addAll({
        'chart${n + 1}-top-left': chart.topLeftController.text,
        'chart${n + 1}-top-right': chart.topRightController.text,
        'chart${n + 1}-bottom-left': chart.bottomLeftController.text,
        'chart${n + 1}-bottom-right': chart.bottomRightController.text,
        'chart${n + 1}-note': chart.noteController.text,
      });
    }
    return result;
  }

  static String encodeRows(List<DentalChartRow> rows, {String? originalJson}) {
    final original = originalJson == null || originalJson.trim().isEmpty
        ? <String, dynamic>{}
        : _decode(originalJson);
    final result = <String, dynamic>{
      for (final entry in original.entries)
        if (!RegExp(r'-\d+$').hasMatch(entry.key)) entry.key: entry.value
    };
    var next = 0;
    for (final key in original.keys) {
      final index = int.tryParse(key.split('-').last);
      if (index != null && index >= next) next = index + 1;
    }
    for (final row in rows) {
      final index = row._sourceIndex ?? next++;
      final stored = row._sourceFields;
      if (stored != null) result.addAll(stored);
      for (final entry in row._view().entries) {
        if (stored == null || entry.value != row._sourceView?[entry.key]) {
          result['${entry.key}-$index'] = entry.value;
        }
      }
    }
    String ordered(Map<String, dynamic> map) => jsonEncode(Map.fromEntries(
        map.entries.toList()..sort((a, b) => a.key.compareTo(b.key))));
    return originalJson != null && ordered(original) == ordered(result)
        ? originalJson
        : jsonEncode(result);
  }

  void dispose() {
    chart1.dispose();
    chart2.dispose();
    chart3.dispose();
  }
}
