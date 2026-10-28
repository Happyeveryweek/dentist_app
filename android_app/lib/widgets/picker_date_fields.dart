import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

class PickerDateFields extends StatefulWidget {
  const PickerDateFields({
    super.key,
    required this.initialDate,
    required this.label,
    required this.accent,
    required this.onSubmitted,
  });

  final DateTime initialDate;
  final String label;
  final Color accent;
  final VoidCallback onSubmitted;

  @override
  State<PickerDateFields> createState() => PickerDateFieldsState();
}

class PickerDateFieldsState extends State<PickerDateFields> {
  late final List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers =
        [
              widget.initialDate.year,
              widget.initialDate.month,
              widget.initialDate.day,
            ]
            .map((value) => TextEditingController(text: value.toString()))
            .toList();
  }

  DateTime? read() {
    final parts = _controllers.map((c) => int.tryParse(c.text.trim())).toList();
    final year = parts[0], month = parts[1], day = parts[2];
    if (year == null ||
        month == null ||
        day == null ||
        year < 1 ||
        year > 9999 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31) {
      return null;
    }
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        widget.label,
        style: const TextStyle(fontSize: 13, color: AppTheme.secondaryText),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              flex: i == 0 ? 4 : 3,
              child: TextField(
                key: ValueKey('${widget.label}-${['年', '月', '日'][i]}'),
                controller: _controllers[i],
                keyboardType: TextInputType.number,
                textInputAction:
                    i == 2 ? TextInputAction.done : TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(i == 0 ? 4 : 2),
                ],
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20),
                decoration: InputDecoration(
                  labelText: ['年', '月', '日'][i],
                  filled: true,
                  fillColor: AppTheme.managementField,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppTheme.managementBorder,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: widget.accent),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 18,
                  ),
                ),
                onSubmitted: (_) {
                  if (i == 2) {
                    widget.onSubmitted();
                  } else {
                    FocusScope.of(context).nextFocus();
                  }
                },
              ),
            ),
          ],
        ],
      ),
    ],
  );
}
