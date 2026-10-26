import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../providers/settings_provider.dart';

/// 主题卡片组件
///
/// 用于展示一套 Windows 主题变体，点击后切换主题。
/// 卡片只负责选择 [WindowsThemeVariant]，不传递具体颜色到业务页面。
class ThemeCard extends StatefulWidget {
  final WindowsThemeVariant variant;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> swatches;
  final bool isSelected;

  /// 紧凑模式：用于设置页单屏网格布局。
  final bool compact;

  const ThemeCard({
    Key? key,
    required this.variant,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.swatches,
    required this.isSelected,
    this.compact = false,
  }) : super(key: key);

  @override
  State<ThemeCard> createState() => _ThemeCardState();
}

class _ThemeCardState extends State<ThemeCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final settingsProvider =
        Provider.of<SettingsProvider>(context, listen: false);
    final tokens = context.tokens;
    final isSelected = widget.isSelected;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: () {
          settingsProvider.setWindowsThemeVariant(widget.variant);
        },
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: widget.compact ? null : 140,
          padding: EdgeInsets.all(widget.compact ? 6 : 16),
          decoration: BoxDecoration(
            color: _isHovered && !isSelected
                ? tokens.hoverBackground
                : tokens.cardBackground,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? tokens.primaryAccent : tokens.border,
              width: isSelected ? 2 : 1,
            ),
            boxShadow: isSelected ? tokens.elevatedShadow : tokens.cardShadow,
          ),
          child: widget.compact
              ? _buildCompact(context, isSelected)
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          widget.icon,
                          size: 24,
                          color: isSelected
                              ? tokens.primaryAccent
                              : tokens.iconMuted,
                        ),
                        const Spacer(),
                        if (isSelected)
                          Icon(
                            Icons.check_circle,
                            size: 18,
                            color: tokens.primaryAccent,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: tokens.textMuted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: widget.swatches
                          .map(
                            (color) => Container(
                              width: 18,
                              height: 18,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: tokens.divider,
                                  width: 1,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context, bool isSelected) {
    final tokens = context.tokens;
    return Column(
        key: ValueKey('theme-compact-${widget.variant.name}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: ValueKey('theme-swatch-bar-${widget.variant.name}'),
            height: 24,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
              border: Border.all(color: tokens.divider),
            ),
            child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.swatches
                    .map((color) => Expanded(
                        child: ColoredBox(
                            key: const ValueKey('theme-swatch-segment'),
                            color: color)))
                    .toList()),
          ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
                child: Text(widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.1,
                        color: context.colors.onSurface))),
            if (isSelected) ...[
              const SizedBox(width: 4),
              Icon(Icons.check_circle, size: 13, color: tokens.primaryAccent),
            ],
          ]),
          const SizedBox(height: 1),
          Text(widget.subtitle,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10, height: 1.1, color: tokens.textMuted)),
        ]);
  }
}
