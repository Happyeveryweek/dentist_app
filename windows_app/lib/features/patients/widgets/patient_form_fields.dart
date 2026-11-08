import '../../../widgets/desktop_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 单层外框文本输入（label 在上）。
class PatientFormTextField extends StatelessWidget {
  final TextEditingController controller;
  final String labelText;
  final String hintText;
  final IconData? icon;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onEditingComplete;
  final ValueChanged<String>? onFieldSubmitted;
  final int maxLines;
  final TextAlignVertical? textAlignVertical;
  final bool enabled;
  final bool requiredField;
  final bool showLabel;

  const PatientFormTextField({
    Key? key,
    required this.controller,
    required this.labelText,
    required this.hintText,
    this.icon,
    this.keyboardType,
    this.validator,
    this.onTap,
    this.onChanged,
    this.onEditingComplete,
    this.onFieldSubmitted,
    this.maxLines = 1,
    this.textAlignVertical,
    this.enabled = true,
    this.requiredField = false,
    this.showLabel = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogLabeledField(
      label: labelText,
      showLabel: showLabel,
      icon: icon,
      requiredField: requiredField,
      child: Opacity(
        opacity: enabled ? 1 : 0.72,
        child: TextFormField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          validator: validator,
          onTap: onTap,
          onChanged: onChanged,
          onEditingComplete: onEditingComplete,
          onFieldSubmitted: onFieldSubmitted,
          maxLines: maxLines,
          textAlignVertical: textAlignVertical ??
              (maxLines > 1 ? TextAlignVertical.top : TextAlignVertical.center),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: enabled ? context.colors.onSurface : tokens.disabledText,
            height: 1.25,
          ),
          decoration: ThemedDialogLabeledField.decoration(
            context,
            hint: hintText,
          ).copyWith(
            contentPadding: maxLines > 1
                ? const EdgeInsets.symmetric(horizontal: 11, vertical: 10)
                : const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          ),
        ),
      ),
    );
  }
}

class PatientFormDropdown extends StatelessWidget {
  final String value;
  final String labelText;
  final IconData? icon;
  final List<CompactDropdownItem<String>> items;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final bool requiredField;

  const PatientFormDropdown({
    Key? key,
    required this.value,
    required this.labelText,
    this.icon,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.requiredField = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ThemedDialogLabeledField(
      label: labelText,
      icon: icon,
      requiredField: requiredField,
      child: Opacity(
        opacity: enabled ? 1 : 0.72,
        child: CompactDropdownFormField<String>(
          value: value,
          itemHeight: 36,
          menuMaxHeight: 88,
          decoration: ThemedDialogLabeledField.decoration(
            context,
            hint: labelText,
          ),
          items: items,
          enabled: enabled,
          selectedItemBuilder: (context, selectedValue) => Text(
            selectedValue,
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class PatientFormDateField extends StatelessWidget {
  final String labelText;
  final DateTime date;
  final VoidCallback onTap;
  final bool enabled;
  final bool requiredField;

  const PatientFormDateField({
    Key? key,
    required this.labelText,
    required this.date,
    required this.onTap,
    this.enabled = true,
    this.requiredField = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogLabeledField(
      label: labelText,
      icon: Icons.calendar_today_outlined,
      requiredField: requiredField,
      child: Builder(
          builder: (anchorContext) => InkWell(
                mouseCursor: enabled
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                onTap: enabled
                    ? () => DesktopPicker.at(anchorContext, onTap)
                    : null,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          DateFormat('yyyy-MM-dd').format(date),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: enabled
                                ? context.colors.onSurface
                                : tokens.disabledText,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.event_outlined,
                        size: 16,
                        color: enabled ? tokens.textMuted : tokens.disabledText,
                      ),
                    ],
                  ),
                ),
              )),
    );
  }
}

class ExistingPatientInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const ExistingPatientInfoRow({
    Key? key,
    required this.label,
    required this.value,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 50,
            child: Text(
              '$label:',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: colors.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
