import 'package:flutter/material.dart';

/// 采购模块界面样式常量（仅 UI，不参与业务写入）。
class PurchaseUiStyle {
  static const Color accent = Color(0xFF16A34A);
  static const Color accentSoft = Color(0xFFE8F8EF);
  static const Color accentDeep = Color(0xFF15803D);
  static const Color accentDark = Color(0xFF047857);
  static const Color pageBg = Color(0xFFF3F5F9);
  static const Color cardBorder = Color(0xFFEEF0F4);
  static const Color fieldBg = Color(0xFFF6F8FB);
  static const Color fieldBorder = Color(0xFFE8ECF2);
  static const Color pickerText = Color(0xFF172636);
  static const Color pickerMuted = Color(0xFF8995A5);
  static const Color pickerPrice = Color(0xFF344B62);
  static const Color pickerBorder = Color(0xFFE5EBF3);
  static const Color pickerSelectedBorder = Color(0xFFBCE6CD);
  static const Color exportSelectedBg = Color(0xFFF1FAF5);
  static const Color pickerDisabled = Color(0xFFE9EDF2);
  static const Color tealCancel = Color(0xFF14B8A6);
  static const Color qtyBlue = Color(0xFF1D4ED8);
  static const Color qtyBlueBg = Color(0xFFEFF6FF);
  static const Color qtyBlueBorder = Color(0xFFBFDBFE);
  static const Color priceOrange = Color(0xFFC2410C);
  static const Color priceOrangeBg = Color(0xFFFFF7ED);
  static const Color priceOrangeBorder = Color(0xFFFED7AA);
  static const Color unitPurple = Color(0xFF7C3AED);
  static const Color totalGreen = Color(0xFF059669);
  static const Color totalGreenBg = Color(0xFFF0FDF4);
  static const Color totalGreenBorder = Color(0xFFBBF7D0);

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0F9F6E), Color(0xFF16A34A), Color(0xFF4ADE80)],
    stops: [0.0, 0.55, 1.0],
  );

  static BoxDecoration cardDecoration({double radius = 18}) {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: cardBorder),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.04),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    );
  }
}
