import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// 五页统一头部：左 4px 色条 + 20px 加粗标题（可带副标题与右侧操作）。
class UnifiedPageHeader extends StatelessWidget {
  final String title;
  final Color accent;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final bool showBottomDivider;

  const UnifiedPageHeader({
    super.key,
    required this.title,
    required this.accent,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 0),
    this.showBottomDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 4,
                height: 22,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primaryText,
                    letterSpacing: 0.01,
                    height: 1.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Text(
                subtitle!,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.lightText,
                ),
              ),
            ),
          ],
          if (showBottomDivider) ...[
            const SizedBox(height: 8),
            Container(height: 1, color: accent.withValues(alpha: 0.12)),
          ],
        ],
      ),
    );
  }
}

/// 头部右侧圆形小操作按钮（如新增）。
class UnifiedHeaderActionButton extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final VoidCallback? onPressed;
  final String? tooltip;

  const UnifiedHeaderActionButton({
    super.key,
    required this.icon,
    required this.accent,
    this.onPressed,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE8ECF2)),
      ),
      elevation: 0.5,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 18, color: accent),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
