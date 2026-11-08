import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import 'brand_tooth_mark.dart';
import 'brand_color_icon.dart';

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

  static const _items = <(BrandColorIconKind, String)>[
    (BrandColorIconKind.safe, '数据安全'),
    (BrandColorIconKind.cloud, '云端备份'),
    (BrandColorIconKind.chart, '智能分析'),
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
    required this.palette,
    required this.scale,
  });

  final BrandColorIconKind icon;
  final String label;
  final BrandSkinPalette palette;
  final double scale;

  @override
  Widget build(BuildContext context) {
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
          SizedBox(
            width: 40 * scale,
            height: 40 * scale,
            child: BrandColorIcon(kind: icon),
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

  static const _assets = <BrandColorIconKind>[
    BrandColorIconKind.tooth,
    BrandColorIconKind.mirror,
    BrandColorIconKind.probe,
    BrandColorIconKind.forceps,
    BrandColorIconKind.chair,
    BrandColorIconKind.brush,
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const ValueKey('brand-login-instrument-gallery'),
      spacing: 8 * scale,
      runSpacing: 8 * scale,
      children: [
        for (final asset in _assets)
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
            child: BrandColorIcon(kind: asset),
          ),
      ],
    );
  }
}
