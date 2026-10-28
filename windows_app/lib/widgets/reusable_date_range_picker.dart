import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/theme_context_extensions.dart';
import 'desktop_picker.dart';

class ReusableDateRangePicker extends StatefulWidget {
  const ReusableDateRangePicker(
      {super.key,
      required this.initialStart,
      required this.initialEnd,
      this.title = '选择日期范围'});
  final DateTime initialStart, initialEnd;
  final String title;
  static Future<DateTimeRange?> show(BuildContext context,
      {DateTime? start, DateTime? end, String title = '选择日期范围'}) {
    final now = DateTime.now();
    return DesktopPicker.show<DateTimeRange>(context,
        width: 646,
        height: 490,
        alignEnd: true,
        child: ReusableDateRangePicker(
            initialStart: start ?? DateTime(now.year, now.month),
            initialEnd: end ?? now,
            title: title));
  }

  @override
  State<ReusableDateRangePicker> createState() =>
      _ReusableDateRangePickerState();
}

class _ReusableDateRangePickerState extends State<ReusableDateRangePicker> {
  late DateTime _start = DateUtils.dateOnly(widget.initialStart),
      _end = DateUtils.dateOnly(widget.initialEnd);
  late DateTime _month = DateTime(_start.year, _start.month);
  late final _startText =
      TextEditingController(text: DateFormat('yyyy-MM-dd').format(_start));
  late final _endText =
      TextEditingController(text: DateFormat('yyyy-MM-dd').format(_end));
  bool _selectingEnd = false;
  String? _error, _preset;
  void _sync() {
    _startText.text = DateFormat('yyyy-MM-dd').format(_start);
    _endText.text = DateFormat('yyyy-MM-dd').format(_end);
    _error = null;
  }

  void _pick(DateTime date) {
    setState(() {
      _preset = null;
      if (!_selectingEnd) {
        _start = date;
        _end = date;
        _selectingEnd = true;
      } else {
        if (date.isBefore(_start)) {
          _end = _start;
          _start = date;
        } else {
          _end = date;
        }
        _selectingEnd = false;
      }
      _sync();
    });
  }

  void _apply() {
    final start = DesktopPicker.parseDate(_startText.text),
        end = DesktopPicker.parseDate(_endText.text);
    if (start == null || end == null || start.isAfter(end)) {
      setState(() => _error = '请输入有效的起止日期，开始日期不能晚于结束日期');
      return;
    }
    DesktopPicker.close(context, DateTimeRange(start: start, end: end));
  }

  void _choosePreset(String preset) {
    final now = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _preset = preset;
      _end = now;
      switch (preset) {
        case '本月':
          _start = DateTime(now.year, now.month);
        case '上月':
          _start = DateTime(now.year, now.month - 1);
          _end = DateTime(now.year, now.month, 0);
        case '近30天':
          _start = now.subtract(const Duration(days: 29));
        case '近6月':
          _start = DateTime(now.year, now.month - 5);
        case '今年':
          _start = DateTime(now.year);
        case '去年':
          _start = DateTime(now.year - 1);
          _end = DateTime(now.year - 1, 12, 31);
      }
      _month = DateTime(_start.year, _start.month);
      _selectingEnd = false;
      _sync();
    });
  }

  Widget _calendar(DateTime month) => DesktopCalendar(
      month: month,
      start: _start,
      end: _end,
      onMonthChanged: (next) => setState(() => _month = DateTime(
          next.year,
          next.month -
              (month.month == _month.month && month.year == _month.year
                  ? 0
                  : 1))),
      onSelect: _pick,
      allowMonthSelection: false);
  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DesktopPickerPanel(
        title: widget.title,
        footer: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Expanded(
                  child: Text(_selectingEnd ? '请选择结束日期' : '点击开始日期，再选择结束日期',
                      style: TextStyle(fontSize: 10, color: tokens.textMuted))),
              TextButton(
                  onPressed: () => DesktopPicker.close(context),
                  style: DesktopPicker.actionStyle,
                  child: const Text('取消', style: TextStyle(fontSize: 12))),
              const SizedBox(width: 6),
              FilledButton(
                  onPressed: _apply,
                  style: DesktopPicker.actionStyle,
                  child: const Text('应用', style: TextStyle(fontSize: 12)))
            ])),
        children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final preset in ['本月', '上月', '近30天', '近6月', '今年', '去年'])
                  OutlinedButton(
                      onPressed: () => _choosePreset(preset),
                      style: DesktopPicker.optionStyle(context,
                          selected: _preset == preset),
                      child: Text(preset, style: const TextStyle(fontSize: 11)))
              ])),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                    child: TextField(
                        controller: _startText,
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(
                            isDense: true,
                            labelText: '开始日期',
                            contentPadding: EdgeInsets.all(10)))),
                const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('至')),
                Expanded(
                    child: TextField(
                        controller: _endText,
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(
                            isDense: true,
                            labelText: '结束日期',
                            contentPadding: EdgeInsets.all(10)))),
              ])),
          LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth >= 600
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          Expanded(child: _calendar(_month)),
                          Expanded(
                              child: _calendar(
                                  DateTime(_month.year, _month.month + 1)))
                        ])
                  : _calendar(_month)),
          if (_error case final error?)
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(error,
                    style: TextStyle(fontSize: 11, color: tokens.error))),
        ]);
  }

  @override
  void dispose() {
    _startText.dispose();
    _endText.dispose();
    super.dispose();
  }
}
