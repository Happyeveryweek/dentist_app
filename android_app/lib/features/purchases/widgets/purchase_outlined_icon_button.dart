import 'package:flutter/material.dart';

/// 灰描边小图标按钮（详情项目编辑删除风格）
class PurchaseOutlinedIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? iconColor;
  final Color? borderColor;
  final String? tooltip;
  final double size;

  const PurchaseOutlinedIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.iconColor,
    this.borderColor,
    this.tooltip,
    this.size = 30,
  });

  factory PurchaseOutlinedIconButton.edit({
    Key? key,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return PurchaseOutlinedIconButton(
      key: key,
      icon: Icons.edit_outlined,
      onPressed: onPressed,
      iconColor: const Color(0xFF6B7280),
      borderColor: const Color(0xFFE5E7EB),
      tooltip: tooltip ?? '编辑',
    );
  }

  factory PurchaseOutlinedIconButton.delete({
    Key? key,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return PurchaseOutlinedIconButton(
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
