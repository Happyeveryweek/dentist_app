import '../../../widgets/desktop_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 病历表单日期字段（材料风格：标签在上 + 单层外框）
class MedicalRecordFormDateField extends StatelessWidget {
  final String label;
  final DateTime value;
  final Function(DateTime) onChanged;
  final bool enabled;

  const MedicalRecordFormDateField({
    Key? key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogLabeledField(
      label: label,
      icon: Icons.calendar_today_rounded,
      child: Builder(
        builder: (anchorContext) => TextFormField(
          key: ValueKey(value),
          initialValue: DateFormat('yyyy年MM月dd日').format(value),
          readOnly: true,
          enabled: enabled,
          mouseCursor:
              enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: enabled ? context.colors.onSurface : tokens.textMuted,
          ),
          decoration: ThemedDialogLabeledField.decoration(
            context,
            hint: '选择日期',
            suffixIcon: Icon(Icons.calendar_today_rounded,
                size: 16, color: tokens.textMuted),
          ).copyWith(suffixIconConstraints: const BoxConstraints(minWidth: 32)),
          onTap: enabled
              ? () => DesktopPicker.at(anchorContext, () async {
                    final date = await ModernDatePickerDialog.show(
                      context,
                      initialDate: value,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (date != null) onChanged(date);
                  })
              : null,
        ),
      ),
    );
  }
}
