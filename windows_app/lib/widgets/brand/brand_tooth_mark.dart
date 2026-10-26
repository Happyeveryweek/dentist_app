import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import '../../theme/theme_context_extensions.dart';

/// 侧栏 / 登录品牌标志：圆角方底 + 白齿剪影（颜色跟外观主题）。
class BrandToothMark extends StatelessWidget {
  const BrandToothMark({
    super.key,
    this.size = 92,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = BrandSkinPalette.fromTokens(
      context.tokens,
      textPrimary: Theme.of(context).colorScheme.onSurface,
    );
    final colors = palette.buttonColors.length >= 2
        ? palette.buttonColors
        : [palette.decorAlt, palette.decor];
    return Container(
      key: const ValueKey('brand-tooth-mark'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.orbB.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _WhiteToothPainter(highlight: colors.first),
      ),
    );
  }
}

class _WhiteToothPainter extends CustomPainter {
  const _WhiteToothPainter({required this.highlight});
  final Color highlight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 90);
    final fill = Paint()..color = Colors.white;
    final path = Path()
      ..moveTo(0, -26)
      ..cubicTo(-14, -26, -22, -16, -24, -4)
      ..cubicTo(-26, 8, -22, 18, -14, 28)
      ..cubicTo(-10, 34, -4, 32, -2, 20)
      ..quadraticBezierTo(0, 12, 2, 20)
      ..cubicTo(4, 32, 10, 34, 14, 28)
      ..cubicTo(22, 18, 26, 8, 24, -4)
      ..cubicTo(22, -16, 14, -26, 0, -26)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawArc(
      const Rect.fromLTWH(-10, -16, 20, 12),
      3.4,
      2.2,
      false,
      Paint()
        ..color = highlight.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WhiteToothPainter oldDelegate) =>
      oldDelegate.highlight != highlight;
}
