import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class ManagementSortOption {
  const ManagementSortOption({
    required this.value,
    required this.label,
    required this.icon,
    required this.ascendingDescription,
    required this.descendingDescription,
  });

  final String value;
  final String label;
  final IconData icon;
  final String ascendingDescription;
  final String descendingDescription;
}

class ManagementSortSelection {
  const ManagementSortSelection(this.field, this.ascending);
  final String field;
  final bool ascending;
}

/// 三个模块共用排序交互：点击当前字段反向，切换字段默认降序。
class ManagementSortSheet extends StatelessWidget {
  const ManagementSortSheet({
    super.key,
    required this.options,
    required this.currentSort,
    required this.ascending,
    required this.accent,
    required this.accentSurface,
  });

  final List<ManagementSortOption> options;
  final String currentSort;
  final bool ascending;
  final Color accent;
  final Color accentSurface;

  static Future<ManagementSortSelection?> show(
    BuildContext context, {
    required List<ManagementSortOption> options,
    required String currentSort,
    required bool ascending,
    required Color accent,
    required Color accentSurface,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<ManagementSortSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppTheme.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (_) => ManagementSortSheet(
            options: options,
            currentSort: currentSort,
            ascending: ascending,
            accent: accent,
            accentSurface: accentSurface,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight:
            (media.size.height - media.padding.top - media.viewInsets.bottom) *
            .85,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 12, 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accentSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.sort, size: 22, color: accent),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '排序方式',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryText,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '点击当前项，可切换升序与降序',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: '关闭排序',
                    style: IconButton.styleFrom(
                      backgroundColor: AppTheme.managementField,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(
                      Icons.close,
                      size: 20,
                      color: AppTheme.lightText,
                    ),
                    onPressed: () => _close(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 5),
                child: Column(
                  children: [
                    for (final option in options) _option(context, option),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: AppTheme.managementBorder),
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.touch_app_outlined,
                    size: 15,
                    color: AppTheme.lightText,
                  ),
                  SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      '选择后立即生效，再次点击当前项切换顺序',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _close(BuildContext context, [ManagementSortSelection? selection]) {
    // 弹层关闭动画期间忽略重复点击，避免再次弹出下层页面。
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(selection);
  }

  Widget _option(BuildContext context, ManagementSortOption option) {
    final selected = currentSort == option.value;
    final direction = selected && ascending;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? accentSurface : AppTheme.cardBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color:
                  selected
                      ? accent.withValues(alpha: .2)
                      : AppTheme.managementBorder,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('sort-option-${option.value}'),
            onTap:
                () => _close(
                  context,
                  ManagementSortSelection(
                    option.value,
                    selected ? !ascending : false,
                  ),
                ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
              child: Row(
                children: [
                  Container(
                    width: 37,
                    height: 39,
                    decoration: BoxDecoration(
                      color:
                          selected
                              ? AppTheme.cardBackground
                              : AppTheme.managementField,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      option.icon,
                      size: 21,
                      color: selected ? accent : AppTheme.lightText,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option.label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                            color: selected ? accent : AppTheme.primaryText,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          direction
                              ? option.ascendingDescription
                              : option.descendingDescription,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (selected)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBackground,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: accent.withValues(alpha: .2)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            direction ? Icons.north : Icons.south,
                            size: 14,
                            color: accent,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            direction ? '升序' : '降序',
                            style: TextStyle(fontSize: 11, color: accent),
                          ),
                        ],
                      ),
                    )
                  else
                    const Icon(
                      Icons.unfold_more,
                      size: 18,
                      color: AppTheme.lightText,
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
