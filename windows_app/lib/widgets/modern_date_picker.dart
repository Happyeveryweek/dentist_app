import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/theme_context_extensions.dart';
import 'desktop_picker.dart';

class ModernDatePickerDialog extends StatefulWidget {
  const ModernDatePickerDialog(
      {super.key,
      required this.initialDate,
      this.firstDate,
      this.lastDate,
      this.title});
  final DateTime initialDate;
  final DateTime? firstDate, lastDate;
  final String? title;
  static Future<DateTime?> show(BuildContext context,
          {required DateTime initialDate,
          DateTime? firstDate,
          DateTime? lastDate,
          String? title}) =>
      DesktopPicker.show<DateTime>(context,
          width: 320,
          height: 450,
          child: ModernDatePickerDialog(
              initialDate: initialDate,
              firstDate: firstDate,
              lastDate: lastDate,
              title: title));
  @override
  State<ModernDatePickerDialog> createState() => _ModernDatePickerDialogState();
}

class _ModernDatePickerDialogState extends State<ModernDatePickerDialog> {
  late DateTime _month =
      DateTime(widget.initialDate.year, widget.initialDate.month);
  late final _input = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(widget.initialDate));
  String? _error;
  bool _valid(DateTime date) =>
      !date.isBefore(DateUtils.dateOnly(widget.firstDate ?? DateTime(1900))) &&
      !date.isAfter(
          DateUtils.dateOnly(widget.lastDate ?? DateTime(2100, 12, 31)));
  void _pick(DateTime date) {
    if (!_valid(date)) {
      setState(() => _error = '日期不在可选范围内');
      return;
    }
    DesktopPicker.close(context, date);
  }

  void _submit() {
    final date = DesktopPicker.parseDate(_input.text);
    if (date == null) {
      setState(() => _error = '请输入有效日期，例如 2026-10-27');
      return;
    }
    _pick(date);
  }

  @override
  Widget build(BuildContext context) => DesktopPickerPanel(
          title: widget.title ?? '选择日期',
          footer: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(children: [
                TextButton(
                    onPressed: _valid(DateUtils.dateOnly(DateTime.now()))
                        ? () => _pick(DateUtils.dateOnly(DateTime.now()))
                        : null,
                    child: const Text('今天', style: TextStyle(fontSize: 11))),
                Expanded(
                    child: Text('点击日期直接带入',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 10, color: context.tokens.textMuted))),
                TextButton(
                    onPressed: () => DesktopPicker.close(context),
                    child: const Text('取消', style: TextStyle(fontSize: 11))),
              ])),
          children: [
            DesktopCalendar(
                month: _month,
                selected: DateUtils.dateOnly(widget.initialDate),
                firstDate: widget.firstDate,
                lastDate: widget.lastDate,
                onMonthChanged: (value) => setState(() => _month = value),
                onSelect: _pick),
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: TextField(
                    controller: _input,
                    style: const TextStyle(fontSize: 12),
                    decoration: InputDecoration(
                        isDense: true,
                        labelText: '输入日期',
                        hintText: 'YYYY-MM-DD',
                        errorText: _error,
                        prefixIcon:
                            const Icon(Icons.edit_calendar_outlined, size: 17),
                        contentPadding: const EdgeInsets.all(10)),
                    onSubmitted: (_) => _submit())),
          ]);
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }
}
