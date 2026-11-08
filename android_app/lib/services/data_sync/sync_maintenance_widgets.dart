import 'package:flutter/material.dart';

abstract final class SyncMaintenanceMetrics {
  static const maxWidth = 520.0;
  static const pagePadding = 16.0;
  static const cardPadding = 18.0;
  static const radius = 18.0;
  static const gap = 16.0;
  static const buttonHeight = 44.0;
}

class SyncMaintenancePanel extends StatelessWidget {
  const SyncMaintenancePanel({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.trailing,
  });
  final Widget child;
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(SyncMaintenanceMetrics.cardPadding),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? colors.surface,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(SyncMaintenanceMetrics.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 18, color: colors.primary),
                  ),
                  const SizedBox(width: 9),
                ],
                Expanded(
                  child: Text(
                    title ?? '',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (trailing != null) trailing as Widget,
              ],
            ),
            const SizedBox(height: 16),
          ],
          child,
        ],
      ),
    );
  }
}

class SyncMaintenanceAction extends StatelessWidget {
  const SyncMaintenanceAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.dangerous = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool dangerous;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
        Size(0, SyncMaintenanceMetrics.buttonHeight),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      ),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: WidgetStatePropertyAll(
        theme.textTheme.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled)
                ? colors.onSurface.withValues(alpha: .38)
                : primary
                ? dangerous
                    ? colors.onError
                    : colors.onPrimary
                : dangerous
                ? colors.error
                : colors.primary,
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled)
                ? colors.onSurface.withValues(alpha: .05)
                : primary
                ? dangerous
                    ? colors.error
                    : colors.primary
                : colors.surfaceContainerLowest,
      ),
      side: WidgetStatePropertyAll(
        BorderSide(
          color:
              primary
                  ? Colors.transparent
                  : dangerous
                  ? colors.error.withValues(alpha: .25)
                  : colors.outlineVariant,
        ),
      ),
    );
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 7)],
        Text(label, maxLines: 1, softWrap: false),
      ],
    );
    return primary
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : OutlinedButton(onPressed: onPressed, style: style, child: child);
  }
}

class SyncMaintenanceListAction extends StatelessWidget {
  const SyncMaintenanceListAction({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.onPressed,
    this.dangerous = false,
  });
  final String title;
  final String description;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool dangerous;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = dangerous ? colors.error : colors.primary;
    return Material(
      color:
          dangerous
              ? colors.errorContainer.withValues(alpha: .08)
              : Theme.of(context).cardTheme.color ?? colors.surface,
      child: InkWell(
        onTap: onPressed,
        child: Semantics(
          button: true,
          enabled: onPressed != null,
          child: Opacity(
            opacity: onPressed == null ? .45 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 20, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: dangerous ? colors.error : colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          description,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.65,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right,
                    size: 19,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 移动端确认面板保留内容滚动和固定操作区；供维护及应急检查共用。
class SyncMaintenanceSheet extends StatelessWidget {
  const SyncMaintenanceSheet({
    super.key,
    required this.title,
    required this.description,
    required this.confirmLabel,
    required this.icon,
    required this.onConfirm,
    required this.onCancel,
    this.subtitle,
    this.source,
    this.notes = const [],
    this.dangerous = false,
    this.enabled = true,
    this.showCancel = true,
  });
  final String title;
  final String? subtitle;
  final String? source;
  final String description;
  final String confirmLabel;
  final IconData icon;
  final List<String> notes;
  final bool dangerous;
  final bool enabled;
  final bool showCancel;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = dangerous ? colors.error : colors.primary;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        key: const ValueKey('sync_maintenance_sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 12, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 21, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 5),
                          Text(
                            subtitle ?? '',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.7,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: enabled ? onCancel : null,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: .5),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (source != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: colors.outlineVariant.withValues(alpha: .5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.storage_outlined,
                              size: 20,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                source ?? '',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 15),
                    ],
                    Container(
                      padding:
                          dangerous
                              ? const EdgeInsets.all(14)
                              : EdgeInsets.zero,
                      decoration:
                          dangerous
                              ? BoxDecoration(
                                color: colors.errorContainer.withValues(
                                  alpha: .25,
                                ),
                                borderRadius: BorderRadius.circular(11),
                              )
                              : null,
                      child: Text(
                        description,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.8,
                          color:
                              dangerous
                                  ? colors.error
                                  : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (final note in notes)
                      Padding(
                        padding: const EdgeInsets.only(top: 13),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 16,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                note,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.75,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .5),
                  ),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cancel = SyncMaintenanceAction(
                    label: '取消',
                    onPressed: enabled ? onCancel : null,
                  );
                  final confirm = SyncMaintenanceAction(
                    label: confirmLabel,
                    primary: true,
                    dangerous: dangerous,
                    onPressed: enabled ? onConfirm : null,
                  );
                  if (!showCancel) return confirm;
                  if (MediaQuery.textScalerOf(context).scale(14) / 14 > 1.35) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [confirm, const SizedBox(height: 10), cancel],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: cancel),
                      const SizedBox(width: 10),
                      Expanded(child: confirm),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> showSyncMaintenanceSheet(
  BuildContext context, {
  required String title,
  required String description,
  required String confirmLabel,
  required IconData icon,
  String? subtitle,
  String? source,
  List<String> notes = const [],
  bool dangerous = false,
  bool showCancel = true,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor:
        Theme.of(context).cardTheme.color ??
        Theme.of(context).colorScheme.surface,
    constraints: const BoxConstraints(maxWidth: 600),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    clipBehavior: Clip.antiAlias,
    builder:
        (context) => SyncMaintenanceSheet(
          title: title,
          subtitle: subtitle,
          source: source,
          description: description,
          confirmLabel: confirmLabel,
          icon: icon,
          notes: notes,
          dangerous: dangerous,
          showCancel: showCancel,
          onCancel: () => Navigator.pop(context, false),
          onConfirm: () => Navigator.pop(context, true),
        ),
  );
  return result == true;
}
