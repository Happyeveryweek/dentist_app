import '../../../widgets/desktop_picker.dart';
import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

class AppointmentDateTimeSection extends StatelessWidget {
  final DateTime date;
  final TimeOfDay time;
  final VoidCallback onSelectDate;
  final VoidCallback onSelectTime;

  const AppointmentDateTimeSection({
    Key? key,
    required this.date,
    required this.time,
    required this.onSelectDate,
    required this.onSelectTime,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.schedule_rounded,
      iconColor: tokens.warning,
      title: '预约时间',
      child: Row(
        children: [
          Expanded(
            child: _LabeledTapField(
              label: '日期',
              requiredMark: true,
              icon: Icons.calendar_today_outlined,
              value:
                  '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
              onTap: onSelectDate,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _LabeledTapField(
              label: '时间',
              requiredMark: true,
              icon: Icons.schedule_outlined,
              value:
                  '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
              onTap: onSelectTime,
            ),
          ),
        ],
      ),
    );
  }
}

class _LabeledTapField extends StatelessWidget {
  final String label;
  final bool requiredMark;
  final IconData icon;
  final String value;
  final VoidCallback onTap;

  const _LabeledTapField({
    required this.label,
    this.requiredMark = false,
    required this.icon,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.colors.onSurface)),
            if (requiredMark)
              Text(' *', style: TextStyle(color: tokens.error, fontSize: 11.5)),
          ],
        ),
        const SizedBox(height: 5),
        Material(
          color: Colors.transparent,
          child: Builder(
              builder: (anchorContext) => InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: () => DesktopPicker.at(anchorContext, onTap),
                    borderRadius: BorderRadius.circular(10),
                    child: Ink(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: tokens.inputBackground,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Row(
                        children: [
                          Icon(icon, size: 16, color: tokens.textMuted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(value,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: context.colors.onSurface)),
                          ),
                        ],
                      ),
                    ),
                  )),
        ),
      ],
    );
  }
}
