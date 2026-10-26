import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/brand_skin.dart';

/// 牙科诊室线稿装饰：牙齿、口镜、探针、牙钳、牙椅、牙刷、牙线。
///
/// 登录页只用线稿 + 底部波形，不再绘制半圆光晕 orb。
/// 通过 [safeLeft]/[safeRight] 把图案放到左右 UI 之间的空隙，
/// 并按窗口短边缩放线宽与尺寸，避免被登录卡完全遮挡。
class DentalDecorPainter extends CustomPainter {
  const DentalDecorPainter({
    required this.palette,
    this.density = DentalDecorDensity.login,
    this.progress = 0,
    this.safeLeft = 0,
    this.safeRight = 0,
  });

  final BrandSkinPalette palette;
  final DentalDecorDensity density;
  final double progress;

  /// 左侧品牌栏占用宽度（逻辑像素），装饰尽量避开。
  final double safeLeft;

  /// 右侧登录卡占用宽度（逻辑像素），装饰尽量避开。
  final double safeRight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final items = density == DentalDecorDensity.login
        ? _loginLayout(size)
        : density == DentalDecorDensity.banner
            ? _bannerLayout(size)
            : _panelLayout(size);
    for (final item in items) {
      final stroke = Paint()
        ..color = item.color.withValues(alpha: item.alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = item.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.save();
      canvas.translate(item.center.dx, item.center.dy);
      canvas.rotate(item.rotation);
      canvas.scale(item.scale);
      switch (item.kind) {
        case _Kind.tooth:
          DentalMotifs.tooth(canvas, stroke);
          break;
        case _Kind.mirror:
          DentalMotifs.mirror(canvas, stroke);
          break;
        case _Kind.explorer:
          DentalMotifs.explorer(canvas, stroke);
          break;
        case _Kind.forceps:
          DentalMotifs.forceps(canvas, stroke);
          break;
        case _Kind.chair:
          DentalMotifs.chair(canvas, stroke);
          break;
        case _Kind.brush:
          DentalMotifs.brush(canvas, stroke);
          break;
        case _Kind.floss:
          DentalMotifs.floss(canvas, stroke);
          break;
      }
      canvas.restore();
    }
    if (density == DentalDecorDensity.login) {
      _paintWave(canvas, size);
    }
  }

  void _paintWave(Canvas canvas, Size size) {
    final s = _scale(size);
    final baseY = size.height - 48 * s;
    final amp = 22 * s;
    final path = Path()..moveTo(-20, baseY);
    final endX = math.min(size.width * 0.62, size.width - safeRight * 0.35);
    for (var x = 0.0; x <= endX; x += 8) {
      final t = x / math.max(endX, 1);
      final y = baseY +
          math.sin(t * math.pi * 2.2 + progress * math.pi * 2) * amp +
          math.sin(t * math.pi * 1.1) * amp * 0.35;
      path.lineTo(x, y);
    }
    final path2 = Path()..moveTo(-10, baseY + 18 * s);
    for (var x = 0.0; x <= endX; x += 8) {
      final t = x / math.max(endX, 1);
      final y = baseY +
          18 * s +
          math.sin(t * math.pi * 2.0 + 1.2 + progress * math.pi * 2) *
              amp *
              0.7;
      path2.lineTo(x, y);
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (2.0 * s).clamp(1.2, 2.8)
      ..color = palette.decor.withValues(alpha: 0.34);
    canvas.drawPath(path, paint);
    canvas.drawPath(
      path2,
      paint..color = palette.decorAlt.withValues(alpha: 0.22),
    );
  }

  double _scale(Size size) =>
      (math.min(size.width, size.height) / 800).clamp(0.72, 1.35);

  /// 登录装饰：优先落在 [safeLeft, width-safeRight] 中带，随窗口缩放。
  List<_DecorItem> _loginLayout(Size size) {
    final w = size.width;
    final h = size.height;
    final s = _scale(size);
    final left = safeLeft.clamp(0, w * 0.55);
    final right = safeRight.clamp(0, w * 0.55);
    final gapL = left + 12;
    final gapR = w - right - 12;
    final gapW = math.max(gapR - gapL, w * 0.18);
    // 中缝中心；窄屏时退化为全宽中部
    final midX = gapW > 40 ? gapL + gapW * 0.5 : w * 0.42;
    final stroke = (2.2 * s).clamp(1.4, 3.0);

    Offset at(double gx, double gy) {
      // gx: 0..1 within gap (or full width fallback)
      final x = gapW > 40 ? gapL + gapW * gx : w * (0.28 + gx * 0.4);
      final y = h * gy;
      return Offset(x, y);
    }

    return [
      // 底部大牙 — 原型 left:52% bottom
      _DecorItem(_Kind.tooth, at(0.55, 0.86), 1.45 * s, -0.14, palette.decor,
          0.38, stroke),
      // 左上小牙
      _DecorItem(_Kind.tooth, Offset(math.max(left * 0.55, w * 0.18), h * 0.12),
          0.95 * s, 0.28, palette.decorAlt, 0.30, stroke * 0.9),
      // 中缝上方小牙 / 金点
      _DecorItem(_Kind.tooth, at(0.72, 0.18), 0.75 * s, -0.35, palette.decorAlt,
          0.28, stroke * 0.85),
      // 口镜 — 中下
      _DecorItem(_Kind.mirror, at(0.78, 0.78), 1.25 * s, 0.21, palette.decorAlt,
          0.36, stroke),
      // 探针 — 中下左
      _DecorItem(_Kind.explorer, at(0.22, 0.74), 1.15 * s, -0.44, palette.decor,
          0.34, stroke),
      // 牙钳 — 中上
      _DecorItem(_Kind.forceps, at(0.35, 0.16), 1.05 * s, 0.52,
          palette.decorAlt, 0.32, stroke),
      // 牙椅 — 中缝中部（最重要的可视点）
      _DecorItem(_Kind.chair, Offset(midX, h * 0.40), 1.35 * s, -0.1,
          palette.decor, 0.36, stroke),
      // 牙刷 — 中上右
      _DecorItem(_Kind.brush, at(0.88, 0.10), 1.0 * s, 0.14, palette.decorAlt,
          0.32, stroke),
      // 牙线盒 — 中左
      _DecorItem(_Kind.floss, at(0.08, 0.36), 0.9 * s, -0.2, palette.decorAlt,
          0.30, stroke * 0.9),
      // 额外中缝小牙，保证空隙不空
      _DecorItem(_Kind.tooth, Offset(midX + 36 * s, h * 0.58), 0.7 * s, 0.4,
          palette.decorAlt, 0.26, stroke * 0.85),
    ];
  }

  List<_DecorItem> _bannerLayout(Size size) {
    final w = size.width;
    final h = size.height;
    final s = (h / 90).clamp(0.6, 1.4);
    return [
      _DecorItem(_Kind.mirror, Offset(w * 0.72, h * 0.42), s, 0.18,
          palette.decor, 0.22, 1.8),
      _DecorItem(_Kind.explorer, Offset(w * 0.62, h * 0.7), s * 0.9, -0.35,
          palette.decorAlt, 0.18, 1.7),
      _DecorItem(_Kind.tooth, Offset(w * 0.82, h * 0.55), s * 0.95, 0.2,
          palette.decor, 0.16, 1.7),
      _DecorItem(_Kind.brush, Offset(w * 0.55, h * 0.35), s * 0.8, 0.4,
          palette.decorAlt, 0.14, 1.6),
    ];
  }

  List<_DecorItem> _panelLayout(Size size) {
    final w = size.width;
    final h = size.height;
    final s = (h / 70).clamp(0.5, 1.5);
    return [
      _DecorItem(_Kind.chair, Offset(w * 0.5, h * 0.42), s, 0, palette.decor,
          0.22, 2.0),
      _DecorItem(_Kind.tooth, Offset(w * 0.22, h * 0.28), s * 0.65, -0.28,
          palette.decorAlt, 0.16, 1.6),
      _DecorItem(_Kind.mirror, Offset(w * 0.78, h * 0.3), s * 0.6, 0.35,
          palette.decor, 0.16, 1.6),
      _DecorItem(_Kind.brush, Offset(w * 0.28, h * 0.78), s * 0.55, 0.2,
          palette.decorAlt, 0.14, 1.5),
      _DecorItem(_Kind.forceps, Offset(w * 0.76, h * 0.78), s * 0.55, -0.25,
          palette.decor, 0.14, 1.5),
    ];
  }

  @override
  bool shouldRepaint(covariant DentalDecorPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.density != density ||
        oldDelegate.progress != progress ||
        oldDelegate.safeLeft != safeLeft ||
        oldDelegate.safeRight != safeRight;
  }
}

enum DentalDecorDensity { login, banner, panel }

enum _Kind { tooth, mirror, explorer, forceps, chair, brush, floss }

class _DecorItem {
  const _DecorItem(this.kind, this.center, this.scale, this.rotation,
      this.color, this.alpha, this.stroke);
  final _Kind kind;
  final Offset center;
  final double scale;
  final double rotation;
  final Color color;
  final double alpha;
  final double stroke;
}

/// 矢量牙科图案（约 80×80 逻辑单位，原点在中心）。
class DentalMotifs {
  static void tooth(Canvas canvas, Paint stroke) {
    final path = Path()
      ..moveTo(0, -28)
      ..cubicTo(-14, -28, -22, -18, -24, -6)
      ..cubicTo(-26, 6, -22, 18, -14, 30)
      ..cubicTo(-10, 36, -4, 34, -2, 22)
      ..quadraticBezierTo(0, 14, 2, 22)
      ..cubicTo(4, 34, 10, 36, 14, 30)
      ..cubicTo(22, 18, 26, 6, 24, -6)
      ..cubicTo(22, -18, 14, -28, 0, -28)
      ..close();
    canvas.drawPath(path, stroke);
    canvas.drawArc(const Rect.fromLTWH(-10, -18, 20, 12), math.pi * 1.1,
        math.pi * 0.8, false, stroke);
  }

  static void mirror(Canvas canvas, Paint stroke) {
    canvas.drawCircle(const Offset(-8, -10), 14, stroke);
    canvas.drawCircle(const Offset(-8, -10), 8, stroke);
    canvas.drawLine(const Offset(2, 0), const Offset(22, 26), stroke);
  }

  static void explorer(Canvas canvas, Paint stroke) {
    final path = Path()
      ..moveTo(-18, 22)
      ..quadraticBezierTo(-8, 0, 6, -16)
      ..quadraticBezierTo(16, -24, 22, -12);
    canvas.drawPath(path, stroke);
    canvas.drawLine(const Offset(-22, 26), const Offset(-10, 26), stroke);
  }

  static void forceps(Canvas canvas, Paint stroke) {
    canvas.drawPath(
        Path()
          ..moveTo(-12, -22)
          ..quadraticBezierTo(-18, 0, -8, 22),
        stroke);
    canvas.drawPath(
        Path()
          ..moveTo(4, -22)
          ..quadraticBezierTo(10, 0, 0, 22),
        stroke);
    canvas.drawLine(const Offset(-12, -22), const Offset(4, -22), stroke);
  }

  static void chair(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(-22, 2, 40, 12), const Radius.circular(4)),
        stroke);
    canvas.drawPath(
        Path()
          ..moveTo(-16, 2)
          ..lineTo(-16, -16)
          ..quadraticBezierTo(-8, -26, 4, -22)
          ..lineTo(8, -8),
        stroke);
    canvas.drawLine(const Offset(-10, 14), const Offset(-10, 26), stroke);
    canvas.drawLine(const Offset(8, 14), const Offset(8, 26), stroke);
    canvas.drawLine(const Offset(-16, 26), const Offset(14, 26), stroke);
  }

  static void brush(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(-8, -28, 16, 22), const Radius.circular(3)),
        stroke);
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
          Offset(-4.0 + i * 4, -22), Offset(-4.0 + i * 4, -12), stroke);
    }
    canvas.drawLine(const Offset(0, -6), const Offset(0, 26), stroke);
  }

  static void floss(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(-16, -18, 32, 36), const Radius.circular(6)),
        stroke);
    canvas.drawLine(const Offset(-8, -10), const Offset(-8, 10), stroke);
    canvas.drawLine(const Offset(8, -10), const Offset(8, 10), stroke);
    canvas.drawPath(
        Path()
          ..moveTo(-8, 0)
          ..quadraticBezierTo(0, 8, 8, 0),
        stroke);
  }
}
