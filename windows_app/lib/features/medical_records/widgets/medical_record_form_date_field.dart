import '../../../widgets/desktop_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/modern_date_picker.dart';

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tokens.textMuted,
          ),
        ),
        const SizedBox(height: 6),
        Builder(
            builder: (anchorContext) => InkWell(
                  mouseCursor: SystemMouseCursors.click,
                  borderRadius: BorderRadius.circular(10),
                  onTap: enabled
                      ? () => DesktopPicker.at(anchorContext, () async {
                            final date = await ModernDatePickerDialog.show(
                              context,
                              initialDate: value,
                              firstDate: DateTime(2000),
                              lastDate:
                                  DateTime.now().add(const Duration(days: 365)),
                            );
                            if (date != null) {
                              onChanged(date);
                            }
                          })
                      : null,
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: tokens.cardBackground,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            DateFormat('yyyy年MM月dd日').format(value),
                            style: TextStyle(
                              fontSize: 13,
                              color: enabled
                                  ? context.colors.onSurface
                                  : tokens.textMuted,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.calendar_today_rounded,
                          size: 16,
                          color: tokens.textMuted,
                        ),
                      ],
                    ),
                  ),
                )),
      ],
    );
  }
}
