import 'package:flutter/material.dart';

import 'brand_color_icon.dart';

/// 侧栏和登录页共用彩色牙齿标志，保留调用方指定的占位尺寸。
class BrandToothMark extends StatelessWidget {
  const BrandToothMark({super.key, this.size = 92});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        key: const ValueKey('brand-tooth-mark'),
        width: size,
        height: size,
        child: BrandColorIcon(kind: BrandColorIconKind.tooth, size: size),
      );
}
