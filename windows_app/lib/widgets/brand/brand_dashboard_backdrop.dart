import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import '../../theme/theme_context_extensions.dart';
import 'dental_decor_painter.dart';

/// 仪表盘主内容区主题浅底 + 稀疏牙科水印。
class BrandDashboardBackdrop extends StatelessWidget {
  const BrandDashboardBackdrop({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final palette = BrandSkinPalette.fromTokens(
      tokens,
      textPrimary: Theme.of(context).colorScheme.onSurface,
    );
    return Stack(
      key: const ValueKey('brand-dashboard-backdrop'),
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                Color.alphaBlend(
                  tokens.primaryAccent.withValues(alpha: 0.04),
                  tokens.shellBackground,
                ),
                tokens.pageBackground,
              ],
            ),
          ),
        ),
        IgnorePointer(
          child: CustomPaint(
            painter: DentalDecorPainter(
              palette: palette,
              density: DentalDecorDensity.banner,
            ),
          ),
        ),
        child,
      ],
    );
  }
}
