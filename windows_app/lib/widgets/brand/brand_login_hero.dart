import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import 'brand_tooth_mark.dart';
import 'dental_decor_painter.dart';

/// 登录页左侧品牌栏：标志、口号、功能芯片、器械行（对齐原型）。
class BrandLoginHero extends StatelessWidget {
  const BrandLoginHero({
    super.key,
    required this.palette,
    required this.appName,
    this.compact = false,
    this.scale = 1,
  });

  final BrandSkinPalette palette;
  final String appName;
  final bool compact;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final markSize = (compact ? 56.0 : 78.0) * scale;
    final titleSize = (compact ? 26.0 : 36.0) * scale;
    final subSize = (compact ? 22.0 : 28.0) * scale;

    return ConstrainedBox(
      key: const ValueKey('brand-login-hero-column'),
      constraints: BoxConstraints(maxWidth: compact ? 520 : 500 * scale),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BrandToothMark(size: markSize.clamp(48.0, 86.0)),
          SizedBox(height: 16 * scale),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) =>
                palette.sloganGradient.createShader(bounds),
            child: Text(
              '笑容从齿开始',
              style: TextStyle(
                fontSize: titleSize.clamp(22.0, 40.0),
                fontWeight: FontWeight.w800,
                height: 1.3,
                color: Colors.white,
              ),
            ),
          ),
          Text(
            '专业守护口腔健康',
            style: TextStyle(
              fontSize: subSize.clamp(18.0, 32.0),
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: palette.heroTitle,
            ),
          ),
          SizedBox(height: 10 * scale),
          Text(
            '智能管理 · 高效诊疗 · 贴心服务',
            style: TextStyle(
              fontSize: (14 * scale).clamp(12.0, 16.0),
              color: palette.heroMuted,
            ),
          ),
          if (!compact) ...[
            SizedBox(height: 22 * scale),
            _FeatureChips(palette: palette, scale: scale),
            SizedBox(height: 18 * scale),
            _InstrumentGallery(palette: palette, scale: scale),
          ] else ...[
            SizedBox(height: 12 * scale),
            Text(
              appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: palette.heroMuted.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FeatureChips extends StatelessWidget {
  const _FeatureChips({required this.palette, required this.scale});

  final BrandSkinPalette palette;
  final double scale;

  static const _items = <(IconData, String, bool)>[
    (Icons.verified_user_outlined, '数据安全', false),
    (Icons.cloud_upload_outlined, '云端备份', true),
    (Icons.bar_chart_rounded, '智能分析', false),
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const ValueKey('brand-login-feature-chips'),
      spacing: 10 * scale,
      runSpacing: 10 * scale,
      children: [
        for (final item in _items)
          _FeatCard(
            icon: item.$1,
            label: item.$2,
            purpleTint: item.$3,
            palette: palette,
            scale: scale,
          ),
      ],
    );
  }
}

class _FeatCard extends StatelessWidget {
  const _FeatCard({
    required this.icon,
    required this.label,
    required this.purpleTint,
    required this.palette,
    required this.scale,
  });

  final IconData icon;
  final String label;
  final bool purpleTint;
  final BrandSkinPalette palette;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final isNight = palette.chipBorder.a < 0.4;
    final Color resolvedIconBg;
    final Color resolvedIconFg;
    if (purpleTint) {
      resolvedIconBg =
          isNight ? const Color(0x33A78BCA) : const Color(0xFFE8DFF5);
      resolvedIconFg =
          isNight ? const Color(0xFFC4B0E0) : const Color(0xFF8E6BB8);
    } else {
      resolvedIconBg = palette.chipIconBg;
      resolvedIconFg = palette.chipIconFg;
    }

    return Container(
      width: (112 * scale).clamp(96.0, 128.0),
      padding: EdgeInsets.symmetric(
        horizontal: 8 * scale,
        vertical: 12 * scale,
      ),
      decoration: BoxDecoration(
        color: palette.chipBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.chipBorder),
        boxShadow: [
          BoxShadow(
            color: palette.heroTitle.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 40 * scale,
            height: 40 * scale,
            decoration: BoxDecoration(
              color: resolvedIconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20 * scale, color: resolvedIconFg),
          ),
          SizedBox(height: 8 * scale),
          Text(
            label,
            style: TextStyle(
              fontSize: (12 * scale).clamp(11.0, 13.0),
              color: palette.heroTitle,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _InstrumentGallery extends StatelessWidget {
  const _InstrumentGallery({required this.palette, required this.scale});

  final BrandSkinPalette palette;
  final double scale;

  static const _kinds = <_KindSlot>[
    _KindSlot.tooth,
    _KindSlot.mirror,
    _KindSlot.explorer,
    _KindSlot.forceps,
    _KindSlot.chair,
    _KindSlot.brush,
  ];

  @override
  Widget build(BuildContext context) {
    final colors = <Color>[
      palette.decor,
      palette.decorAlt,
      palette.orbA,
      palette.orbB,
      palette.decor,
      palette.orbC,
    ];
    return Wrap(
      key: const ValueKey('brand-login-instrument-gallery'),
      spacing: 8 * scale,
      runSpacing: 8 * scale,
      children: [
        for (var i = 0; i < _kinds.length; i++)
          Container(
            width: (52 * scale).clamp(44.0, 58.0),
            height: (52 * scale).clamp(44.0, 58.0),
            decoration: BoxDecoration(
              color: palette.chipBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.chipBorder),
              boxShadow: [
                BoxShadow(
                  color: palette.heroTitle.withValues(alpha: 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: CustomPaint(
              painter: _MiniMotifPainter(
                kind: _kinds[i],
                color: colors[i].withValues(alpha: 0.92),
              ),
            ),
          ),
      ],
    );
  }
}

enum _KindSlot { tooth, mirror, explorer, forceps, chair, brush }

class _MiniMotifPainter extends CustomPainter {
  const _MiniMotifPainter({required this.kind, required this.color});

  final _KindSlot kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 78);
    switch (kind) {
      case _KindSlot.tooth:
        DentalMotifs.tooth(canvas, stroke);
        break;
      case _KindSlot.mirror:
        DentalMotifs.mirror(canvas, stroke);
        break;
      case _KindSlot.explorer:
        DentalMotifs.explorer(canvas, stroke);
        break;
      case _KindSlot.forceps:
        DentalMotifs.forceps(canvas, stroke);
        break;
      case _KindSlot.chair:
        DentalMotifs.chair(canvas, stroke);
        break;
      case _KindSlot.brush:
        DentalMotifs.brush(canvas, stroke);
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiniMotifPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
