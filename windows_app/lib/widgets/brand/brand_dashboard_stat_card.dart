import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import '../../theme/theme_context_extensions.dart';
import 'dental_decor_painter.dart';

enum BrandStatMotif { tooth, mirror, brush, explorer }

/// 原型风格统计卡：渐变图标底、右上色点、右下牙科水印。
class BrandDashboardStatCard extends StatefulWidget {
  const BrandDashboardStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.iconColors,
    required this.motif,
    this.onTap,
  });
  final String title;
  final String value;
  final IconData icon;
  final List<Color> iconColors;
  final BrandStatMotif motif;
  final VoidCallback? onTap;

  @override
  State<BrandDashboardStatCard> createState() => _BrandDashboardStatCardState();
}

class _BrandDashboardStatCardState extends State<BrandDashboardStatCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = BrandSkinPalette.fromTokens(
      context.tokens,
      textPrimary: Theme.of(context).colorScheme.onSurface,
    );
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 14),
          decoration: BoxDecoration(
            color: _hovered && widget.onTap != null
                ? Color.alphaBlend(
                    palette.decor.withValues(alpha: 0.06),
                    palette.cardFill,
                  )
                : palette.cardFill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.cardBorder),
            boxShadow: [
              BoxShadow(
                color: palette.heroTitle.withValues(alpha: 0.07),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                right: -18,
                top: -18,
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.decor.withValues(alpha: 0.08),
                  ),
                ),
              ),
              Positioned(
                right: 2,
                bottom: -2,
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Opacity(
                    opacity: 0.16,
                    child: CustomPaint(
                      painter: _StatMotifPainter(
                        motif: widget.motif,
                        color: palette.decor,
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: widget.iconColors,
                      ),
                    ),
                    child: Icon(widget.icon, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.heroMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.value,
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            color: palette.heroTitle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onTap != null)
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 13,
                      color: palette.heroMuted,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatMotifPainter extends CustomPainter {
  const _StatMotifPainter({required this.motif, required this.color});
  final BrandStatMotif motif;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 78);
    switch (motif) {
      case BrandStatMotif.tooth:
        DentalMotifs.tooth(canvas, stroke);
        break;
      case BrandStatMotif.mirror:
        DentalMotifs.mirror(canvas, stroke);
        break;
      case BrandStatMotif.brush:
        DentalMotifs.brush(canvas, stroke);
        break;
      case BrandStatMotif.explorer:
        DentalMotifs.explorer(canvas, stroke);
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StatMotifPainter oldDelegate) =>
      oldDelegate.motif != motif || oldDelegate.color != color;
}
