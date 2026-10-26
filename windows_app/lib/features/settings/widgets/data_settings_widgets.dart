import 'package:flutter/material.dart';

import '../../../theme/theme_context_extensions.dart';

abstract final class DataSettingsMetrics {
  static const maxWidth = 1160.0;
  static const wideWidth = 860.0;
  static const compactWidth = 560.0;
  static const gap = 20.0;
  static const padding = 24.0;
  static const sectionGap = 24.0;
  static const headingGap = 12.0;
  static const desktopWidth = 1000.0;
  static const topPanelHeight = 384.0;
  static const themeCardMinWidth = 128.0;
}

class DataSettingsCard extends StatelessWidget {
  const DataSettingsCard({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: padding ?? const EdgeInsets.all(DataSettingsMetrics.padding),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        border: Border.all(color: tokens.border),
        borderRadius: BorderRadius.circular(tokens.borderRadius),
        boxShadow: tokens.cardShadow,
      ),
      child: child,
    );
  }
}

class DataSettingsHeading extends StatelessWidget {
  const DataSettingsHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          if (icon != null) ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: context.tokens.mutedBackground,
                borderRadius:
                    BorderRadius.circular(context.tokens.smallBorderRadius),
              ),
              child: Icon(icon, size: 18, color: context.tokens.primaryAccent),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle ?? '',
                      style: TextStyle(
                          fontSize: 12, color: context.tokens.textMuted)),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing ?? const SizedBox.shrink(),
          ],
        ],
      );
}

enum DataSettingsBadgeStatus { neutral, success, warning, error }

class DataSettingsBadge extends StatelessWidget {
  const DataSettingsBadge(this.text,
      {super.key,
      this.warning = false,
      this.status = DataSettingsBadgeStatus.neutral});
  final String text;
  final bool warning;
  final DataSettingsBadgeStatus status;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: switch (status) {
            DataSettingsBadgeStatus.success => context.tokens.successContainer,
            DataSettingsBadgeStatus.error => context.tokens.errorContainer,
            DataSettingsBadgeStatus.warning => context.tokens.warningContainer,
            DataSettingsBadgeStatus.neutral => warning
                ? context.tokens.warningContainer
                : context.tokens.mutedBackground,
          },
          borderRadius: BorderRadius.circular(context.tokens.smallBorderRadius),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 11,
                color: switch (status) {
                  DataSettingsBadgeStatus.success => context.tokens.success,
                  DataSettingsBadgeStatus.error => context.tokens.error,
                  DataSettingsBadgeStatus.warning => context.tokens.warning,
                  DataSettingsBadgeStatus.neutral => warning
                      ? context.colors.onSurface
                      : context.tokens.textMuted,
                })),
      );
}

class DataSettingsChoice extends StatelessWidget {
  const DataSettingsChoice({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final radius = BorderRadius.circular(tokens.smallBorderRadius);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? tokens.selectedBackground : tokens.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
              color: selected ? tokens.primaryAccent : tokens.border),
        ),
        child: InkWell(
          onTap: onTap,
          mouseCursor: onTap == null
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: tokens.primaryAccent, size: 21),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(subtitle,
                          style:
                              TextStyle(fontSize: 11, color: tokens.textMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 16,
                    color: selected ? tokens.primaryAccent : tokens.iconMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DataSettingsNote extends StatelessWidget {
  const DataSettingsNote(this.text, {super.key, this.warning = false});
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(warning ? Icons.info_outline : Icons.info_outline_rounded,
              size: 15,
              color: warning
                  ? context.tokens.warningAccent
                  : context.tokens.iconMuted),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: context.tokens.textMuted)),
          ),
        ],
      );
}

class DataSettingsDetails extends StatelessWidget {
  const DataSettingsDetails({
    super.key,
    required this.title,
    required this.child,
  });
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 4, bottom: 8),
        dense: true,
        visualDensity: VisualDensity.compact,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(title,
            style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
        children: [Align(alignment: Alignment.centerLeft, child: child)],
      );
}

class DataSettingsField extends StatelessWidget {
  const DataSettingsField({
    super.key,
    required this.label,
    required this.controller,
    required this.enabled,
    this.onChanged,
    this.obscureText = false,
    this.suffixIcon,
    this.keyboardType,
  });
  final String label;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 7),
          TextField(
            controller: controller,
            enabled: enabled,
            onChanged: onChanged,
            obscureText: obscureText,
            keyboardType: keyboardType,
            enableSuggestions: !obscureText,
            autocorrect: false,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              suffixIcon: suffixIcon,
              suffixIconConstraints:
                  const BoxConstraints(minHeight: 40, minWidth: 40),
              border: OutlineInputBorder(
                borderRadius:
                    BorderRadius.circular(context.tokens.smallBorderRadius),
                borderSide: BorderSide(color: context.tokens.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius:
                    BorderRadius.circular(context.tokens.smallBorderRadius),
                borderSide: BorderSide(color: context.tokens.border),
              ),
            ),
          ),
        ],
      );
}
