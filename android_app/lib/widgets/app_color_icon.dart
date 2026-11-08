import 'package:flutter/material.dart';

enum AppColorIconKind {
  dashboard,
  patients,
  calendar,
  complete,
  clock,
  business,
  settings,
  storage,
  backup,
  finance,
  purchase,
  materials,
  tooth,
  heart,
  query,
}

/// 安卓小尺寸柔和彩色图标；不选中时减弱色彩，保留原模块选中样式。
class AppColorIcon extends StatelessWidget {
  const AppColorIcon({
    super.key,
    required this.kind,
    this.size = 24,
    this.muted = false,
  });
  final AppColorIconKind kind;
  final double size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/icons/android_color_${kind.name}.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    );
    if (!muted) return image;
    return Opacity(
      opacity: .68,
      child: ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .72441,
          .25032,
          .02527,
          0,
          0,
          .07441,
          .90032,
          .02527,
          0,
          0,
          .07441,
          .25032,
          .67527,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: image,
      ),
    );
  }
}
