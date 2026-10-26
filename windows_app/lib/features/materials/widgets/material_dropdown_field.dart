import 'package:flutter/material.dart';
import '../../../theme/theme_context_extensions.dart';
import 'material_dropdown_container.dart';

class MaterialDropdownField extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final List<String> items;
  final Function(String?) onChanged;
  final bool isReadOnly;

  const MaterialDropdownField({
    Key? key,
    required this.value,
    required this.label,
    required this.icon,
    required this.items,
    required this.onChanged,
    this.isReadOnly = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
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
          ],
        ),
        const SizedBox(height: 5),
        if (isReadOnly)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.mutedBackground,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tokens.border),
            ),
            child: Text(
              value.trim().isEmpty ? '未设置' : value,
              style: TextStyle(fontSize: 13, color: context.colors.onSurface),
            ),
          )
        else
          MaterialDropdownContainer(
            value: value,
            items: items,
            onChanged: onChanged,
            hintText: '请选择$label',
          ),
      ],
    );
  }
}
