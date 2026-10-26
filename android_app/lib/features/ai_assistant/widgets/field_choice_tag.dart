import 'package:flutter/material.dart';

Color fieldChoiceTint(String status) => switch (status) {
  'keep' || 'nofill' => const Color(0xFFE8F5E9),
  'update' => const Color(0xFFE3F0FF),
  'fill' => const Color(0xFFFFF0E0),
  'pending' => const Color(0xFFFFF7D6),
  _ => Colors.transparent,
};

/// 新旧资料的写入标记：保留（绿）/更新（蓝）/补充（橙）/不补（绿）/待选（黄）。
class FieldChoiceTag extends StatelessWidget {
  const FieldChoiceTag(this.status, {super.key, this.dense = false});

  final String status;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final (String text, Color color) = switch (status) {
      'keep' => ('保留', const Color(0xFF2E7D32)),
      'nofill' => ('不补', const Color(0xFF2E7D32)),
      'update' => ('更新', const Color(0xFF1565C0)),
      'fill' => ('补上', const Color(0xFFE65100)),
      _ => ('待选', const Color(0xFF9B6200)),
    };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 3 : 4, vertical: 0.5),
      decoration: BoxDecoration(
        color: fieldChoiceTint(status),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 0.6),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: dense ? 8 : 9, height: 1.2, color: color),
      ),
    );
  }
}

/// 新旧对比右侧的单个切换按钮：点一下在两种写入方式间切换。
/// conflict=true：旧（保留，绿描边）⇄ 新（更新，蓝实底）；
/// conflict=false（库里为空）：补上（主色实底）⇄ 不补（浅色描边）。
class FieldChoiceSwitch extends StatelessWidget {
  const FieldChoiceSwitch({
    super.key,
    required this.conflict,
    required this.usePaper,
    this.onToggle,
    this.primary = const Color(0xFF1565C0),
  });

  final bool conflict;
  final bool usePaper;

  /// 为 null 时只读：只显示当前选择，不能点、不显示切换图标（已录入记录）。
  final VoidCallback? onToggle;
  final Color primary;

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF2E7D32);
    const blue = Color(0xFF1565C0);
    final (String text, bool filled, Color color) =
        conflict
            ? (usePaper ? ('新', true, blue) : ('旧', false, green))
            : (usePaper
                ? ('补上', true, primary)
                : ('不补', false, const Color(0xFF8A8F98)));
    final fg = filled ? Colors.white : color;
    return Material(
      color: filled ? color : color.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color, width: 1),
      ),
      elevation: filled ? 1 : 0,
      child: _tappable(
        Padding(
          padding: EdgeInsets.fromLTRB(7, 3, onToggle == null ? 7 : 5, 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              if (onToggle != null) ...[
                const SizedBox(width: 2),
                Icon(Icons.swap_horiz, size: 12, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tappable(Widget child) =>
      onToggle == null
          ? child
          : InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onToggle,
            child: child,
          );
}
