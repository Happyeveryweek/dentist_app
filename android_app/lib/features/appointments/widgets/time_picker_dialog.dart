import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/picker_sheet.dart';

class CustomTimePickerDialog extends StatefulWidget {
  final TimeOfDay initialTime;

  const CustomTimePickerDialog({super.key, required this.initialTime});

  @override
  State<CustomTimePickerDialog> createState() => CustomTimePickerDialogState();
}

class CustomTimePickerDialogState extends State<CustomTimePickerDialog> {
  late int hour;
  late int minute;
  late final List<int> _minutes;
  late final FixedExtentScrollController _hoursScroll;
  late final FixedExtentScrollController _minutesScroll;
  late final TextEditingController _hourInput;
  late final TextEditingController _minuteInput;
  bool _manual = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    hour = widget.initialTime.hour;
    minute = widget.initialTime.minute;
    _minutes = {...List.generate(12, (i) => i * 5), minute}.toList()..sort();
    _hoursScroll = FixedExtentScrollController(initialItem: hour);
    _minutesScroll = FixedExtentScrollController(
      initialItem: _minutes.indexOf(minute),
    );
    _hourInput = TextEditingController(text: _pad(hour));
    _minuteInput = TextEditingController(text: _pad(minute));
  }

  String _pad(int value) => value.toString().padLeft(2, '0');

  @override
  void dispose() {
    _hoursScroll.dispose();
    _minutesScroll.dispose();
    _hourInput.dispose();
    _minuteInput.dispose();
    super.dispose();
  }

  bool _readInput() {
    final h = int.tryParse(_hourInput.text.trim());
    final m = int.tryParse(_minuteInput.text.trim());
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      setState(() => _error = '请输入有效时间：小时 00–23，分钟 00–59');
      return false;
    }
    hour = h;
    minute = m;
    return true;
  }

  void _confirm() {
    if (_manual && !_readInput()) return;
    PickerSheet.close(context, TimeOfDay(hour: hour, minute: minute));
  }

  Widget _input(String label, TextEditingController controller) => Expanded(
    child: TextField(
      key: ValueKey('picker-time-$label'),
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(2),
      ],
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 26),
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppTheme.managementField,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onSubmitted: (_) => _confirm(),
    ),
  );

  Widget _wheel(
    String label,
    List<int> values,
    int selected,
    FixedExtentScrollController controller,
    ValueChanged<int> changed,
  ) => Expanded(
    child: Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 188,
          child: ListWheelScrollView.useDelegate(
            key: ValueKey('picker-wheel-$label'),
            controller: controller,
            itemExtent: 48,
            physics: const FixedExtentScrollPhysics(),
            perspective: .002,
            diameterRatio: 2.5,
            onSelectedItemChanged: (index) => changed(values[index]),
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: values.length,
              builder: (context, index) {
                if (index < 0 || index >= values.length) return null;
                final active = values[index] == selected;
                return Center(
                  child: Container(
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color:
                          active
                              ? AppTheme.pageAppointment.withValues(alpha: .08)
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _pad(values[index]),
                      style: TextStyle(
                        fontSize: 22,
                        color:
                            active
                                ? AppTheme.pageAppointment
                                : AppTheme.lightText,
                        fontWeight:
                            active ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => PickerSheet(
    title: '选择预约时间',
    subtitle: '24 小时制 · 每 5 分钟快捷选择',
    icon: Icons.schedule_outlined,
    accent: AppTheme.pageAppointment,
    inputMode: _manual,
    onToggleInput: () {
      if (_manual && !_readInput()) return;
      FocusScope.of(context).unfocus();
      setState(() {
        if (!_manual) {
          _hourInput.text = _pad(hour);
          _minuteInput.text = _pad(minute);
        } else if (!_minutes.contains(minute)) {
          _minutes.add(minute);
          _minutes.sort();
        }
        _manual = !_manual;
        _error = null;
      });
      if (!_manual) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_hoursScroll.hasClients) _hoursScroll.jumpToItem(hour);
          if (_minutesScroll.hasClients) {
            _minutesScroll.jumpToItem(_minutes.indexOf(minute));
          }
        });
      }
    },
    summary: '${_pad(hour)}:${_pad(minute)}',
    confirmLabel: '确定时间',
    onConfirm: _confirm,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_manual) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              _input('小时', _hourInput),
              const SizedBox(width: 18),
              _input('分钟', _minuteInput),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            '24 小时制，小时 00–23，分钟 00–59。',
            style: TextStyle(fontSize: 12, color: AppTheme.secondaryText),
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              '${_pad(hour)} : ${_pad(minute)}',
              style: const TextStyle(
                fontSize: 36,
                color: AppTheme.pageAppointment,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                _wheel(
                  '小时',
                  List.generate(24, (i) => i),
                  hour,
                  _hoursScroll,
                  (value) => setState(() => hour = value),
                ),
                const SizedBox(width: 20),
                _wheel(
                  '分钟',
                  _minutes,
                  minute,
                  _minutesScroll,
                  (value) => setState(() => minute = value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            '上下滑动选择，其他分钟可手动输入',
            style: TextStyle(fontSize: 12, color: AppTheme.secondaryText),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error ?? '',
              style: const TextStyle(fontSize: 12, color: AppTheme.errorColor),
            ),
          ),
      ],
    ),
  );
}
