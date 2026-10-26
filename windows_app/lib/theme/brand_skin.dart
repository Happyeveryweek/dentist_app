import 'package:flutter/material.dart';

import 'app_theme_tokens.dart';

/// 由五套 [WindowsThemeVariant] 的 [AppThemeTokens] 派生的品牌装饰色。
/// 登录页、登录框、仪表盘统一用 [BrandSkinPalette.fromTokens]，不再有独立皮肤色板。
class BrandSkinPalette {
  const BrandSkinPalette({
    required this.washTop,
    required this.washMid,
    required this.washBottom,
    required this.orbA,
    required this.orbB,
    required this.orbC,
    required this.decor,
    required this.decorAlt,
    required this.cardFill,
    required this.cardBorder,
    required this.heroTitle,
    required this.heroMuted,
    required this.fieldFill,
    required this.accent,
    required this.buttonColors,
    required this.sloganColors,
    required this.chipBg,
    required this.chipBorder,
    required this.chipIconBg,
    required this.chipIconFg,
  });

  final Color washTop;
  final Color washMid;
  final Color washBottom;
  final Color orbA;
  final Color orbB;
  final Color orbC;
  final Color decor;
  final Color decorAlt;
  final Color cardFill;
  final Color cardBorder;
  final Color heroTitle;
  final Color heroMuted;
  final Color fieldFill;
  final Color accent;
  final List<Color> buttonColors;
  final List<Color> sloganColors;
  final Color chipBg;
  final Color chipBorder;
  final Color chipIconBg;
  final Color chipIconFg;

  LinearGradient get buttonGradient => LinearGradient(
        begin: const Alignment(-0.8, -0.2),
        end: const Alignment(0.9, 0.3),
        colors: buttonColors,
      );

  LinearGradient get sloganGradient => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: sloganColors,
      );

  LinearGradient get headerLineGradient => LinearGradient(
        colors: buttonColors.length >= 2 ? buttonColors : [decorAlt, decor],
      );

  /// 登录洗染三色渐变（与原型 washA/B/C 一致深度）。
  LinearGradient get loginWashGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [washTop, washMid, washBottom],
        stops: const [0.0, 0.45, 1.0],
      );

  /// 由外观主题 token 派生品牌色（登录与登录后共用）。
  static BrandSkinPalette fromTokens(
    AppThemeTokens tokens, {
    required Color textPrimary,
  }) {
    final g = tokens.primaryHeaderGradient.colors;
    final g0 = g.isNotEmpty ? g.first : tokens.primaryAccent;
    final g1 = g.length > 1 ? g[1] : tokens.secondaryAccent;
    final g2 = g.length > 2 ? g[2] : tokens.secondaryAccent;
    // 登录洗染：把主题色更深地混进 muted/shell/page，对齐原型 ATMOSPHERE。
    final washTop = Color.alphaBlend(
      tokens.primaryAccent.withValues(alpha: 0.30),
      tokens.mutedBackground,
    );
    final washMid = Color.alphaBlend(
      tokens.secondaryAccent.withValues(alpha: 0.16),
      tokens.shellBackground,
    );
    final washBottom = Color.alphaBlend(
      tokens.primaryAccent.withValues(alpha: 0.08),
      tokens.pageBackground,
    );
    // orbA/B/C 保留作软色引用（不再绘制光晕半圆）。
    final orbA = Color.alphaBlend(
      tokens.secondaryAccent.withValues(alpha: 0.22),
      tokens.mutedBackground,
    );
    final orbB = Color.alphaBlend(
      tokens.primaryAccent.withValues(alpha: 0.18),
      tokens.shellBackground,
    );
    final orbC = Color.alphaBlend(
      tokens.primaryAccent.withValues(alpha: 0.12),
      tokens.mutedBackground,
    );
    return BrandSkinPalette(
      washTop: washTop,
      washMid: washMid,
      washBottom: washBottom,
      orbA: orbA,
      orbB: orbB,
      orbC: orbC,
      decor: tokens.primaryAccent,
      decorAlt: tokens.secondaryAccent,
      cardFill: Color.alphaBlend(
        tokens.primaryAccent.withValues(alpha: 0.035),
        tokens.cardBackground,
      ),
      cardBorder: Color.alphaBlend(
        tokens.primaryAccent.withValues(alpha: 0.32),
        tokens.border,
      ),
      heroTitle: textPrimary,
      heroMuted: tokens.textMuted,
      fieldFill: tokens.inputBackground,
      accent: tokens.primaryAccent,
      buttonColors: [g0, g1, g2],
      sloganColors: [g0, g1],
      chipBg: Color.alphaBlend(
        tokens.primaryAccent.withValues(alpha: 0.10),
        tokens.cardBackground,
      ),
      chipBorder: Color.alphaBlend(
        tokens.primaryAccent.withValues(alpha: 0.28),
        tokens.border,
      ),
      chipIconBg: tokens.mutedBackground,
      chipIconFg: tokens.primaryAccent,
    );
  }
}
