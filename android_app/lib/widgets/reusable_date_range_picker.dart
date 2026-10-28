import 'package:flutter/material.dart';

import 'modern_date_range_picker.dart';

class ReusableDateRangePicker extends StatelessWidget {
  final DateTime initialStart;
  final DateTime initialEnd;
  final void Function(DateTime start, DateTime end) onConfirm;
  final String title;

  const ReusableDateRangePicker({
    super.key,
    required this.initialStart,
    required this.initialEnd,
    required this.onConfirm,
    this.title = '选择日期范围',
  });

  static Future<DateTimeRange?> show(
    BuildContext context, {
    DateTime? start,
    DateTime? end,
    String title = '选择日期范围',
    ThemeData? theme,
  }) {
    final now = DateTime.now();
    return showPickerSheet<DateTimeRange>(
      context: context,
      builder:
          (context) => Theme(
            data: theme ?? Theme.of(context),
            child: ReusableDateRangePicker(
              initialStart: start ?? DateTime(now.year, now.month),
              initialEnd: end ?? now,
              title: title,
              onConfirm: (_, _) {},
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) => ModernDateRangePicker(
    initialStartDate: initialStart,
    initialEndDate: initialEnd,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    title: title,
    onDateRangeSelected: onConfirm,
  );
}
