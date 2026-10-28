import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// 材料表单与详情的视觉常量，不参与业务保存。
abstract final class MaterialUiStyle {
  static const accent = Color(0xFFD97706);
  static const accentDeep = Color(0xFFB45309);
  static const accentSoft = Color(0xFFFFF3E5);
  static const accentBorder = Color(0xFFFDBA74);
  static const pageBg = Color(0xFFF3F5F9);
  static const text = Color(0xFF111827);
  static const secondary = Color(0xFF616671);
  static const muted = Color(0xFF969EAE);
  static const fieldBg = Color(0xFFF6F8FB);
  static const border = Color(0xFFE8ECF2);
  static const cardBorder = Color(0xFFEEF0F4);
  static const quantity = Color(0xFF1D4ED8);
  static const quantityBg = Color(0xFFEFF6FF);
  static const quantityBorder = Color(0xFFBFDBFE);
  static const price = Color(0xFFC2410C);
  static const priceBg = Color(0xFFFFF7ED);
  static const priceBorder = Color(0xFFFED7AA);
  static const danger = Color(0xFFEF4444);
  static const dangerBorder = Color(0xFFFECACA);

  static final _money = NumberFormat('#,##0.##');
  static String currency(num value) => '¥${_money.format(value)}';

  static BoxDecoration cardDecoration() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: cardBorder),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.03),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ],
  );

  static InputDecoration inputDecoration({String? hint, String? prefix}) {
    final borderShape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: border),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: muted, fontSize: 13),
      prefixText: prefix,
      filled: true,
      fillColor: fieldBg,
      isDense: true,
      border: borderShape,
      enabledBorder: borderShape,
      focusedBorder: borderShape.copyWith(
        borderSide: const BorderSide(color: accentBorder, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    );
  }
}
