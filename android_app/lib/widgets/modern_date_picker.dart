import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';
import 'picker_calendar.dart';
import 'picker_date_fields.dart';
import 'picker_sheet.dart';

export 'picker_sheet.dart' show showPickerSheet;

class ModernDatePickerDialog extends StatefulWidget {
  final DateTime initialDate;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final String? title;
  final Color? accentColor;

  const ModernDatePickerDialog({
    super.key,
    required this.initialDate,
    this.firstDate,
    this.lastDate,
    this.title,
    this.accentColor,
  });

  @override
  State<ModernDatePickerDialog> createState() => _ModernDatePickerDialogState();
}

class _ModernDatePickerDialogState extends State<ModernDatePickerDialog> {
  final _input = GlobalKey<PickerDateFieldsState>();
  late final DateTime _first;
  late final DateTime _last;
  late DateTime _selected;
  bool _manual = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _first = DateUtils.dateOnly(widget.firstDate ?? DateTime(1900));
    _last = DateUtils.dateOnly(widget.lastDate ?? DateTime(2100));
    assert(!_last.isBefore(_first));
    final initial = DateUtils.dateOnly(widget.initialDate);
    _selected =
        initial.isBefore(_first)
            ? _first
            : initial.isAfter(_last)
            ? _last
            : initial;
  }

  bool _readInput() {
    final date = _input.currentState?.read();
    if (date == null || date.isBefore(_first) || date.isAfter(_last)) {
      setState(() => _error = '请输入可选范围内的有效日期');
      return false;
    }
    _selected = date;
    return true;
  }

  void _confirm() {
    if (_manual && !_readInput()) return;
    PickerSheet.close(context, _selected);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor ?? Theme.of(context).colorScheme.primary;
    return PickerSheet(
      title: widget.title ?? '选择日期',
      subtitle: '选好后点击确定，带入当前表单',
      icon: Icons.calendar_today_outlined,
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
      summary: DateFormat('yyyy年M月d日 EEEE', 'zh_CN').format(_selected),
      confirmLabel: '确定日期',
      onConfirm: _confirm,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_manual) ...[
            PickerDateFields(
              key: _input,
              initialDate: _selected,
              label: '输入日期',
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
          ] else
            PickerCalendar(
              focusDate: _selected,
              firstDate: _first,
              lastDate: _last,
              selectedStart: _selected,
              accent: accent,
              onSelected: (date) => setState(() => _selected = date),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error ?? '',
                style: const TextStyle(
                  color: AppTheme.errorColor,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
