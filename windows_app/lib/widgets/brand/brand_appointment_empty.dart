import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import '../../theme/theme_context_extensions.dart';
import 'dental_decor_painter.dart';

/// 今日预约空态：虚线圆环 + 牙椅插画 + 漂浮牙科装饰（对齐原型）。
class BrandAppointmentEmpty extends StatelessWidget {
  const BrandAppointmentEmpty({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final palette = BrandSkinPalette.fromTokens(
      context.tokens,
      textPrimary: Theme.of(context).colorScheme.onSurface,
    );
    final ringFill = [palette.orbC, palette.chipIconBg];
    final chairColor = palette.decorAlt;

    return Stack(
      key: const ValueKey('brand-appointment-empty'),
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: DentalDecorPainter(
            palette: palette,
            density: DentalDecorDensity.panel,
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: ringFill,
                  ),
                  border: Border.all(
                    color: palette.decor.withValues(alpha: 0.55),
                    width: 1.2,
                  ),
                ),
                child: CustomPaint(
                  painter: _DashedCirclePainter(
                    color: palette.decor.withValues(alpha: 0.7),
                  ),
                  child: Center(
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: CustomPaint(
                        painter: _ChairPainter(color: chairColor),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '今天暂无预约',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: palette.heroMuted,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '享受轻松的一天吧',
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.heroMuted.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rect = Offset.zero & size;
    const dash = 5.0;
    const gap = 3.5;
    final path = Path()..addOval(rect.deflate(1));
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + dash).clamp(0, metric.length);
        canvas.drawPath(metric.extractPath(dist, next.toDouble()), paint);
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ChairPainter extends CustomPainter {
  const _ChairPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 72);
    DentalMotifs.chair(canvas, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChairPainter oldDelegate) =>
      oldDelegate.color != color;
}
