import 'package:flutter/material.dart';

enum BrandColorIconKind {
  safe,
  cloud,
  chart,
  tooth,
  mirror,
  probe,
  forceps,
  chair,
  brush,
  patient,
  calendar,
  complete,
  clock,
  wallet,
  materials,
  purchase,
  medical,
  users,
  settings,
}

/// 登录、模块页头、侧栏与仪表盘共用的柔和彩色图标。
class BrandColorIcon extends StatelessWidget {
  const BrandColorIcon({super.key, required this.kind, this.size});

  final BrandColorIconKind kind;
  final double? size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/icons/login_color_${kind.name}.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        excludeFromSemantics: true,
      );
}
