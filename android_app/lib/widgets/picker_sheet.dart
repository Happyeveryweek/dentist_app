import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 日期、时分与范围共用的移动端打开方式，避免内容仍套在居中 Dialog 中。
Future<T?> showPickerSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppTheme.primaryText.withValues(alpha: .32),
    constraints: const BoxConstraints(maxWidth: double.infinity),
    builder:
        (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: builder(context),
        ),
  );
}

class PickerSheet extends StatelessWidget {
  const PickerSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.inputMode,
    required this.onToggleInput,
    required this.summary,
    required this.confirmLabel,
    required this.onConfirm,
    required this.child,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final bool inputMode;
  final VoidCallback onToggleInput;
  final String summary;
  final String confirmLabel;
  final VoidCallback? onConfirm;
  final Widget child;

  static void close<T>(BuildContext context, [T? result]) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final soft = accent.withValues(alpha: .08);
    return LayoutBuilder(
      builder:
          (context, constraints) => ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * .92),
            child: Theme(
              data: Theme.of(context).copyWith(
                colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: accent,
                  onPrimary: Colors.white,
                ),
              ),
              child: Material(
                key: const ValueKey('picker-sheet'),
                color: AppTheme.cardBackground,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                clipBehavior: Clip.antiAlias,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 28,
                        child: Center(
                          child: Container(
                            width: 34,
                            height: 4,
                            decoration: BoxDecoration(
                              color: AppTheme.managementBorder,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 10, 14),
                        child: Row(
                          children: [
                            if (MediaQuery.sizeOf(context).width >= 350) ...[
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: soft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(icon, color: accent, size: 22),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.primaryText,
                                    ),
                                  ),
                                  if (MediaQuery.viewInsetsOf(context).bottom ==
                                          0 &&
                                      MediaQuery.textScalerOf(
                                            context,
                                          ).scale(1) <
                                          1.6) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      subtitle,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.secondaryText,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('picker-input-toggle'),
                              tooltip: inputMode ? '返回选择' : '手动输入',
                              onPressed: onToggleInput,
                              style: IconButton.styleFrom(
                                backgroundColor: soft,
                                foregroundColor: accent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: Icon(
                                inputMode ? icon : Icons.keyboard_outlined,
                                size: 22,
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭选择器',
                              style: IconButton.styleFrom(
                                backgroundColor: AppTheme.managementField,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () => close(context),
                              icon: const Icon(
                                Icons.close,
                                color: AppTheme.secondaryText,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                          child: child,
                        ),
                      ),
                      const Divider(
                        height: 1,
                        color: AppTheme.managementBorder,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (MediaQuery.viewInsetsOf(context).bottom ==
                                0) ...[
                              Text(
                                summary,
                                textAlign: TextAlign.end,
                                style: TextStyle(fontSize: 12, color: accent),
                              ),
                              const SizedBox(height: 10),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => close(context),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppTheme.secondaryText,
                                      backgroundColor: AppTheme.managementField,
                                      side: const BorderSide(
                                        color: AppTheme.managementBorder,
                                      ),
                                      minimumSize: const Size(0, 48),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: const Text('取消'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: FilledButton(
                                    key: const ValueKey('picker-confirm'),
                                    onPressed: onConfirm,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: accent,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 48),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: Text(confirmLabel),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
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
