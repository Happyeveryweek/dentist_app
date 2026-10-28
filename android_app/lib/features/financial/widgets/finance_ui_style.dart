import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';

/// 财务模块界面样式常量（仅 UI，不参与业务写入）。
class FinanceUiStyle {
  static const Color accent = AppTheme.financeAccent;
  static const Color accentSoft = AppTheme.financeSoft;
  static const Color accentBorder = AppTheme.financeBorder;
  static const Color pageBg = Color(0xFFF3F5F9);
  static const Color cardBorder = Color(0xFFEEF0F4);
  static const Color fieldBg = Color(0xFFF6F8FB);
  static const Color fieldBorder = Color(0xFFE8ECF2);
  static const Color dueGreen = Color(0xFF047857);
  static const Color dueGreenBg = Color(0xFFF0FDF4);
  static const Color dueGreenBorder = Color(0xFFBBF7D0);
  static const Color paidOrange = Color(0xFFC2410C);
  static const Color paidOrangeBg = Color(0xFFFFF7ED);
  static const Color paidOrangeBorder = Color(0xFFFED7AA);
  static const Color debtRed = Color(0xFFB91C1C);
  static const Color debtRedBg = Color(0xFFFEF2F2);
  static const Color debtRedBorder = Color(0xFFFECACA);
  static const Color cancelSurface = fieldBg;

  static ThemeData theme(ThemeData base) => base.copyWith(
    primaryColor: accent,
    colorScheme: base.colorScheme.copyWith(
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: accentSoft,
      onPrimaryContainer: accent,
      secondary: accent,
      secondaryContainer: accentSoft,
      onSecondaryContainer: accent,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: accent),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: accent,
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.smallBorderRadius),
        borderSide: const BorderSide(color: accent),
      ),
    ),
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
