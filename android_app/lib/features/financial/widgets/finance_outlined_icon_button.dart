import 'package:flutter/material.dart';
import 'finance_ui_style.dart';

/// 灰描边小图标按钮（列表/详情编辑删除风格）
class FinanceOutlinedIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? iconColor;
  final Color? borderColor;
  final String? tooltip;
  final double size;

  const FinanceOutlinedIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.iconColor,
    this.borderColor,
    this.tooltip,
    this.size = 30,
  });

  factory FinanceOutlinedIconButton.edit({
    Key? key,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return FinanceOutlinedIconButton(
      key: key,
      icon: Icons.edit_outlined,
      onPressed: onPressed,
      iconColor: FinanceUiStyle.accent,
      borderColor: FinanceUiStyle.accentBorder,
      tooltip: tooltip ?? '编辑',
    );
  }

  factory FinanceOutlinedIconButton.delete({
    Key? key,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return FinanceOutlinedIconButton(
      key: key,
      icon: Icons.delete_outline,
      onPressed: onPressed,
      iconColor: const Color(0xFFDC2626),
      borderColor: const Color(0xFFFECACA),
      tooltip: tooltip ?? '删除',
    );
  }

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(
          color: borderColor ?? const Color(0xFFE5E7EB),
          width: 1.5,
        ),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(9),
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            icon,
            size: size * 0.48,
            color: iconColor ?? Colors.grey[600],
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
