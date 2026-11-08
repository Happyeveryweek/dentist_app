import 'package:flutter/material.dart';

import '../../features/settings/widgets/data_settings_widgets.dart';
import '../../theme/theme_context_extensions.dart';

/// 同步维护页的桌面排版尺寸；颜色和表面继续由应用主题提供。
abstract final class SyncMaintenanceMetrics {
  static const maxWidth = 1320.0;
  static const gap = 20.0;
  static const panelPadding = 22.0;
  static const desktopPanelMinHeight = 368.0;
  static const wideWidth = 800.0;
  static const metricsWidth = 620.0;
  static const operationsWidth = 700.0;
  static const buttonHeight = 38.0;
  static const buttonRadius = 9.0;
  static const bodySize = 13.0;
  static const captionSize = 12.0;
}

class SyncMaintenanceAction extends StatelessWidget {
  const SyncMaintenanceAction(
      {super.key,
      required this.label,
      required this.onPressed,
      this.icon,
      this.primary = false,
      this.dangerous = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool dangerous;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final foreground = dangerous ? tokens.error : tokens.textPrimary;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
          Size(0, SyncMaintenanceMetrics.buttonHeight)),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14, vertical: 9)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius:
              BorderRadius.circular(SyncMaintenanceMetrics.buttonRadius))),
      textStyle: WidgetStatePropertyAll(Theme.of(context)
          .textTheme
          .labelLarge
          ?.copyWith(
              fontSize: SyncMaintenanceMetrics.bodySize,
              fontWeight: FontWeight.w500)),
      foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? tokens.disabledText
              : primary
                  ? context.colors.onPrimary
                  : foreground),
      backgroundColor: WidgetStateProperty.resolveWith((states) => primary
          ? states.contains(WidgetState.disabled)
              ? tokens.disabledBackground
              : dangerous
                  ? tokens.error
                  : tokens.primaryAccent
          : tokens.cardBackground),
      side: WidgetStatePropertyAll(BorderSide(
          color: primary
              ? Colors.transparent
              : dangerous
                  ? tokens.error.withValues(alpha: .3)
                  : tokens.border)),
    );
    final text = Text(label, maxLines: 1, softWrap: false);
    final content = icon == null
        ? text
        : Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17),
            const SizedBox(width: 7),
            text,
          ]);
    return primary
        ? FilledButton(onPressed: onPressed, style: style, child: content)
        : OutlinedButton(onPressed: onPressed, style: style, child: content);
  }
}

class SyncMaintenanceMetric extends StatelessWidget {
  const SyncMaintenanceMetric(
      {super.key,
      required this.label,
      required this.value,
      required this.caption,
      required this.icon,
      this.onTap,
      this.color});
  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 15, color: tokens.textMuted),
              const SizedBox(width: 7),
              Expanded(
                  child: Text(label,
                      style: TextStyle(fontSize: 12, color: tokens.textMuted)))
            ]),
            const SizedBox(height: 8),
            Text(value,
                style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: color ?? tokens.textPrimary)),
            const SizedBox(height: 5),
            Text(caption,
                style: TextStyle(
                    fontSize: 11, color: tokens.textMuted, height: 1.5)),
          ])),
    );
  }
}

class SyncMaintenanceOperation extends StatelessWidget {
  const SyncMaintenanceOperation(
      {super.key,
      required this.title,
      required this.description,
      required this.icon,
      required this.actionLabel,
      required this.onPressed,
      this.dangerous = false});
  final String title;
  final String description;
  final IconData icon;
  final String actionLabel;
  final VoidCallback? onPressed;
  final bool dangerous;

  @override
  Widget build(BuildContext context) => DataSettingsCard(
        padding: const EdgeInsets.all(18),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon,
                      size: 19,
                      color: dangerous
                          ? context.tokens.error
                          : context.tokens.primaryAccent),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600))),
                ]),
                const SizedBox(height: 10),
                Text(description,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.75,
                        color: context.tokens.textMuted)),
              ]),
              Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SyncMaintenanceAction(
                      label: actionLabel,
                      icon: Icons.arrow_forward_rounded,
                      onPressed: onPressed,
                      dangerous: dangerous)),
            ]),
      );
}

/// 同页维护操作共用的桌面确认框：左对齐正文、可滚动内容、单行短按钮。
Future<bool> showSyncMaintenanceConfirmation(
  BuildContext context, {
  required String title,
  required String subtitle,
  required IconData icon,
  required String description,
  required String confirmLabel,
  List<String> notes = const [],
  String? source,
  bool dangerous = false,
  bool showCancel = true,
}) async {
  final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final tokens = context.tokens;
        final accent = dangerous ? tokens.error : tokens.primaryAccent;
        return Dialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.borderRadius)),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 600,
                maxHeight: MediaQuery.sizeOf(context).height - 40),
            child: Material(
                key: const ValueKey('sync_maintenance_confirmation'),
                color: tokens.cardBackground,
                borderRadius: BorderRadius.circular(tokens.borderRadius),
                clipBehavior: Clip.antiAlias,
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 16, 20),
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                        color: dangerous
                                            ? tokens.errorContainer
                                            : tokens.mutedBackground,
                                        borderRadius:
                                            BorderRadius.circular(11)),
                                    child: Icon(icon, size: 23, color: accent)),
                                const SizedBox(width: 13),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Text(title,
                                          style: const TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 5),
                                      Text(subtitle,
                                          style: TextStyle(
                                              fontSize: 12,
                                              height: 1.6,
                                              color: tokens.textMuted)),
                                    ])),
                                IconButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    icon: Icon(Icons.close,
                                        size: 19, color: tokens.textMuted),
                                    constraints: const BoxConstraints(
                                        minWidth: 28, minHeight: 28),
                                    padding: EdgeInsets.zero),
                              ])),
                      Divider(height: 1, color: tokens.border),
                      Flexible(
                          child: SingleChildScrollView(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (source != null) ...[
                                      Container(
                                          padding: const EdgeInsets.all(13),
                                          decoration: BoxDecoration(
                                              color: tokens.mutedBackground,
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              border: Border.all(
                                                  color: tokens.border)),
                                          child: Row(children: [
                                            Icon(Icons.storage_outlined,
                                                size: 20,
                                                color: tokens.primaryAccent),
                                            const SizedBox(width: 10),
                                            Expanded(
                                                child: Text(source,
                                                    style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w500)))
                                          ])),
                                      const SizedBox(height: 18),
                                    ],
                                    Container(
                                        padding: dangerous
                                            ? const EdgeInsets.all(14)
                                            : EdgeInsets.zero,
                                        decoration: dangerous
                                            ? BoxDecoration(
                                                color: tokens.errorContainer
                                                    .withValues(alpha: .55),
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                                border: Border(
                                                    left: BorderSide(
                                                        color: accent,
                                                        width: 3)))
                                            : null,
                                        child: Text(description,
                                            textAlign: TextAlign.start,
                                            style: TextStyle(
                                                fontSize: 13,
                                                height: 1.8,
                                                color: dangerous
                                                    ? tokens.error
                                                    : tokens.textMuted))),
                                    for (final note in notes)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 15),
                                          child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Icon(Icons.check_circle_outline,
                                                    size: 16,
                                                    color:
                                                        tokens.primaryAccent),
                                                const SizedBox(width: 9),
                                                Expanded(
                                                    child: Text(note,
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            height: 1.75,
                                                            color: tokens
                                                                .textMuted))),
                                              ])),
                                  ]))),
                      Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 16),
                          decoration: BoxDecoration(
                              border: Border(
                                  top: BorderSide(color: tokens.border))),
                          child: Wrap(
                              alignment: WrapAlignment.end,
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                if (showCancel)
                                  SyncMaintenanceAction(
                                      label: '取消',
                                      onPressed: () =>
                                          Navigator.pop(context, false)),
                                SyncMaintenanceAction(
                                    label: confirmLabel,
                                    primary: true,
                                    dangerous: dangerous,
                                    onPressed: () =>
                                        Navigator.pop(context, true)),
                              ])),
                    ])),
          ),
        );
      });
  return result == true;
}
