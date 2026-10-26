import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import '../../theme/theme_context_extensions.dart';

/// 仪表盘面板：主题卡片底 + 顶部强调色条。
class BrandDashboardPanel extends StatelessWidget {
  const BrandDashboardPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = BrandSkinPalette.fromTokens(
      context.tokens,
      textPrimary: Theme.of(context).colorScheme.onSurface,
    );
    return Container(
      decoration: BoxDecoration(
        color: palette.cardFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.cardBorder),
        boxShadow: [
          BoxShadow(
            color: palette.heroTitle.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            child: Container(
              key: const ValueKey('brand-panel-accent'),
              height: 3,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    ...palette.buttonColors,
                    palette.buttonColors.last.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}
