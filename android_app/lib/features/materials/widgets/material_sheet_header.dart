import 'package:flutter/material.dart';

import '../../../widgets/single_line_amount_text.dart';
import 'material_ui_style.dart';

class MaterialSectionCard extends StatelessWidget {
  const MaterialSectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.hint,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: MaterialUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: MaterialUiStyle.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: MaterialUiStyle.accent, size: 19),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: MaterialUiStyle.secondary,
                  ),
                ),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    hint ?? '',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 10,
                      color: MaterialUiStyle.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 13),
          child,
        ],
      ),
    );
  }
}

class MaterialFieldLabel extends StatelessWidget {
  const MaterialFieldLabel({
    super.key,
    required this.label,
    required this.icon,
    this.requiredField = false,
  });
  final String label;
  final IconData icon;
  final bool requiredField;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Icon(icon, size: 14, color: MaterialUiStyle.muted),
          const SizedBox(width: 5),
          Flexible(
            child: Text.rich(
              TextSpan(
                text: label,
                children: [
                  if (requiredField)
                    const TextSpan(
                      text: ' *',
                      style: TextStyle(color: MaterialUiStyle.danger),
                    ),
                ],
              ),
              style: const TextStyle(
                fontSize: 11,
                color: MaterialUiStyle.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MaterialInfoLine extends StatelessWidget {
  const MaterialInfoLine({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: MaterialUiStyle.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                color: MaterialUiStyle.muted,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 12,
                color: MaterialUiStyle.text,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MaterialChoiceTile extends StatelessWidget {
  const MaterialChoiceTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MaterialFieldLabel(label: label, icon: icon),
        Material(
          color: MaterialUiStyle.fieldBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: MaterialUiStyle.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      style: const TextStyle(
                        fontSize: 13,
                        color: MaterialUiStyle.text,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.expand_more,
                    size: 18,
                    color: MaterialUiStyle.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class MaterialMetricTile extends StatelessWidget {
  const MaterialMetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    required this.background,
    required this.border,
  });
  final String label;
  final String value;
  final Color color;
  final Color background;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 13),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: color),
          ),
          const SizedBox(height: 6),
          SingleLineAmountText(
            text: value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
