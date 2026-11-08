import 'package:flutter/material.dart';

import '../../theme/theme_context_extensions.dart';
import 'brand_color_icon.dart';

/// 导航与模块页头使用相同资源和图案尺寸，保留各自原来的外框大小。
class BrandModuleIcon extends StatelessWidget {
  const BrandModuleIcon.header({super.key, required this.kind})
      : isHeader = true;
  const BrandModuleIcon.navigation({super.key, required this.kind})
      : isHeader = false;

  static const double glyphSize = 32;
  static const double headerSize = 40;
  static const double navigationSize = 34;

  final BrandColorIconKind kind;
  final bool isHeader;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final accent = switch (kind) {
      BrandColorIconKind.patient ||
      BrandColorIconKind.medical =>
        tokens.secondaryAccent,
      BrandColorIconKind.calendar || BrandColorIconKind.purchase => tokens.info,
      BrandColorIconKind.wallet => tokens.success,
      BrandColorIconKind.materials => tokens.warning,
      BrandColorIconKind.settings => context.colors.onSurfaceVariant,
      _ => tokens.primaryAccent,
    };
    return Container(
      width: isHeader ? headerSize : navigationSize,
      height: isHeader ? headerSize : navigationSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: (isHeader ? tokens.primaryAccent : accent).withValues(alpha: .1),
        borderRadius: BorderRadius.circular(isHeader ? 12 : 10),
      ),
      child: BrandColorIcon(kind: kind, size: glyphSize),
    );
  }
}
