import 'package:flutter/material.dart';
import '../../../theme/theme_context_extensions.dart';

/// 材料表单紧凑字段（对齐 materials_dialog_proto 双列布局）。
class MaterialFormField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool isRequired;
  final bool isReadOnly;
  final TextInputType? keyboardType;
  final String? prefix;
  final int maxLines;
  final String? labelHint;

  const MaterialFormField({
    Key? key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.isRequired = false,
    this.isReadOnly = false,
    this.keyboardType,
    this.prefix,
    this.maxLines = 1,
    this.labelHint,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fill = isReadOnly ? tokens.mutedBackground : tokens.inputBackground;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: tokens.primaryAccent),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: context.colors.onSurface,
              ),
            ),
            if (isRequired) ...[
              const SizedBox(width: 3),
              Text(
                '*',
                style: TextStyle(
                  color: tokens.error,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            if (labelHint != null) ...[
              const Spacer(),
              Text(
                labelHint!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        TextField(
          controller: controller,
          readOnly: isReadOnly,
          keyboardType: keyboardType,
          maxLines: maxLines,
          style: TextStyle(
            fontSize: 13,
            height: 1.25,
            color: context.colors.onSurface,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
            prefixText: prefix,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.primaryAccent, width: 1.5),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.border),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: tokens.border),
            ),
            filled: true,
            fillColor: fill,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 11,
              vertical: maxLines > 1 ? 10 : 10,
            ),
          ),
        ),
      ],
    );
  }
}
