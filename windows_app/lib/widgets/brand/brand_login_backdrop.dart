import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';
import 'dental_decor_painter.dart';

/// 登录页背景：主题色洗染渐变 + 牙科线稿装饰（无半圆光晕）。
class BrandLoginBackdrop extends StatelessWidget {
  const BrandLoginBackdrop({
    super.key,
    required this.palette,
    this.progress = 0,
    this.safeLeft = 0,
    this.safeRight = 0,
  });

  final BrandSkinPalette palette;
  final double progress;
  final double safeLeft;
  final double safeRight;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: palette.loginWashGradient,
          ),
        ),
        CustomPaint(
          painter: DentalDecorPainter(
            palette: palette,
            density: DentalDecorDensity.login,
            progress: progress,
            safeLeft: safeLeft,
            safeRight: safeRight,
          ),
        ),
      ],
    );
  }
}
