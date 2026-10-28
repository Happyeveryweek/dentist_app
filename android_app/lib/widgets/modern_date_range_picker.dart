import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';
import 'picker_calendar.dart';
import 'picker_date_fields.dart';
import 'picker_sheet.dart';

export 'picker_sheet.dart' show showPickerSheet;

class ModernDateRangePicker extends StatefulWidget {
  final Color? accentColor;
  final String title;
  final DateTime initialStartDate;
  final DateTime initialEndDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final void Function(DateTime startDate, DateTime endDate) onDateRangeSelected;

  const ModernDateRangePicker({
    super.key,
    this.accentColor,
    this.title = '选择日期范围',
    required this.initialStartDate,
    required this.initialEndDate,
    required this.firstDate,
    required this.lastDate,
    required this.onDateRangeSelected,
  });

  @override
  State<ModernDateRangePicker> createState() => _ModernDateRangePickerState();
}

class _ModernDateRangePickerState extends State<ModernDateRangePicker> {
  final _startInput = GlobalKey<PickerDateFieldsState>();
  final _endInput = GlobalKey<PickerDateFieldsState>();
  late final DateTime _first;
  late final DateTime _last;
  late DateTime _start;
  DateTime? _end;
  late DateTime _focus;
  bool _selectingStart = true;
  bool _manual = false;
  String? _error;
  String? _preset;

  DateTime _clamp(DateTime date) {
    final day = DateUtils.dateOnly(date);
    return day.isBefore(_first)
        ? _first
        : day.isAfter(_last)
        ? _last
        : day;
  }

  @override
  void initState() {
    super.initState();
    _first = DateUtils.dateOnly(widget.firstDate);
    _last = DateUtils.dateOnly(widget.lastDate);
    assert(!_last.isBefore(_first));
    _start = _clamp(widget.initialStartDate);
    final end = _clamp(widget.initialEndDate);
    _end = end.isBefore(_start) ? _start : end;
    _focus = _start;
  }

  void _select(DateTime date) => setState(() {
    _preset = null;
    _error = null;
    _focus = date;
    if (_selectingStart || date.isBefore(_start)) {
      _start = date;
      _end = null;
    } else {
      _end = date;
    }
    _selectingStart = false;
  });

  bool _readInput() {
    final start = _startInput.currentState?.read();
    final end = _endInput.currentState?.read();
    if (start == null ||
        end == null ||
        start.isBefore(_first) ||
        end.isAfter(_last) ||
        end.isBefore(start)) {
      setState(() => _error = '请输入有效的起止日期，开始日期不能晚于结束日期');
      return false;
    }
    _start = start;
    _end = end;
    _focus = start;
    _preset = null;
    return true;
  }

  void _confirm() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (_manual && !_readInput()) return;
    final end = _end;
    if (end == null) return;
    PickerSheet.close(context, DateTimeRange(start: _start, end: end));
    widget.onDateRangeSelected(_start, end);
  }

  (DateTime, DateTime) _presetDates(String name) {
    final now = DateUtils.dateOnly(DateTime.now());
    return switch (name) {
      '上月' => (
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month, 0),
      ),
      '近30天' => (DateTime(now.year, now.month, now.day - 29), now),
      '近6月' => (DateTime(now.year, now.month - 5), now),
      '今年' => (DateTime(now.year), now),
      _ => (DateTime(now.year, now.month), now),
    };
  }

  Widget _dateTab(String label, DateTime? date, bool start, Color accent) {
    final active = _selectingStart == start;
    return Expanded(
      child: OutlinedButton(
        key: ValueKey('picker-range-${start ? 'start' : 'end'}'),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          backgroundColor:
              active ? accent.withValues(alpha: .08) : AppTheme.managementField,
          side: BorderSide(
            color:
                active
                    ? accent.withValues(alpha: .25)
                    : AppTheme.managementBorder,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed:
            () => setState(() {
              _selectingStart = start;
              _focus = start ? _start : _end ?? _start;
            }),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: active ? accent : AppTheme.secondaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              date == null ? '待选择' : DateFormat('yyyy-MM-dd').format(date),
              style: TextStyle(
                fontSize: 14,
                color: active ? accent : AppTheme.primaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor ?? Theme.of(context).colorScheme.primary;
    final end = _end;
    return PickerSheet(
      title: widget.title,
      subtitle: _selectingStart ? '先选择开始日期' : '再选择结束日期',
      icon: Icons.date_range_outlined,
      accent: accent,
      inputMode: _manual,
      onToggleInput: () {
        if (_manual && !_readInput()) return;
        FocusScope.of(context).unfocus();
        setState(() {
          _manual = !_manual;
          _error = null;
        });
      },
      summary:
          end == null
              ? '请选择结束日期'
              : '${DateFormat('yyyy-MM-dd').format(_start)} 至 ${DateFormat('yyyy-MM-dd').format(end)}',
      confirmLabel: '应用范围',
      onConfirm: end != null || _manual ? _confirm : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_manual) ...[
            PickerDateFields(
              key: _startInput,
              initialDate: _start,
              label: '开始日期',
              accent: accent,
              onSubmitted: _confirm,
            ),
            const SizedBox(height: 18),
            PickerDateFields(
              key: _endInput,
              initialDate: end ?? _start,
              label: '结束日期',
              accent: accent,
              onSubmitted: _confirm,
            ),
            const SizedBox(height: 14),
            Text(
              '可选日期：${DateFormat('yyyy-MM-dd').format(_first)} 至 ${DateFormat('yyyy-MM-dd').format(_last)}',
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.secondaryText,
              ),
            ),
          ] else ...[
            Row(
              children: [
                _dateTab('开始日期', _start, true, accent),
                const SizedBox(width: 10),
                _dateTab('结束日期', end, false, accent),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final name in ['本月', '上月', '近30天', '近6月', '今年'])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          backgroundColor:
                              _preset == name
                                  ? accent.withValues(alpha: .08)
                                  : AppTheme.managementField,
                          foregroundColor:
                              _preset == name ? accent : AppTheme.secondaryText,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () {
                          final (start, end) = _presetDates(name);
                          setState(() {
                            _start = _clamp(start);
                            _end = _clamp(end);
                            _focus = _start;
                            _preset = name;
                            _selectingStart = true;
                          });
                        },
                        child: Text(name, style: const TextStyle(fontSize: 11)),
                      ),
                    ),
                ],
              ),
            ),
            PickerCalendar(
              focusDate: _focus,
              firstDate: _first,
              lastDate: _last,
              selectedStart: _start,
              selectedEnd: end,
              accent: accent,
              onSelected: _select,
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error ?? '',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.errorColor,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
