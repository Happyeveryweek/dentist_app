import 'package:flutter/material.dart';

/// 列表卡右侧紧凑灰描边图标按钮（编辑铅笔 / 删除垃圾桶）。
class ListCardIconAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color iconColor;
  final Color borderColor;

  const ListCardIconAction({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.iconColor = const Color(0xFF9CA3AF),
    this.borderColor = const Color(0xFFE5E7EB),
  });

  factory ListCardIconAction.edit({
    Key? key,
    VoidCallback? onPressed,
    String tooltip = '编辑',
  }) {
    return ListCardIconAction(
      key: key,
      icon: Icons.edit_outlined,
      onPressed: onPressed,
      tooltip: tooltip,
    );
  }

  factory ListCardIconAction.delete({
    Key? key,
    VoidCallback? onPressed,
    String tooltip = '删除',
  }) {
    return ListCardIconAction(
      key: key,
      icon: Icons.delete_outline_rounded,
      onPressed: onPressed,
      tooltip: tooltip,
    );
  }

  factory ListCardIconAction.view({
    Key? key,
    VoidCallback? onPressed,
    String tooltip = '查看',
  }) {
    return ListCardIconAction(
      key: key,
      icon: Icons.visibility_outlined,
      onPressed: onPressed,
      tooltip: tooltip,
    );
  }

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 16, color: iconColor),
        ),
      ),
    );
    if (tooltip == null || tooltip!.isEmpty) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// 编辑 + 删除一组，间距与设计稿一致。
class ListCardActionGroup extends StatelessWidget {
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onView;
  final String editTooltip;
  final String deleteTooltip;
  final String viewTooltip;

  const ListCardActionGroup({
    super.key,
    this.onEdit,
    this.onDelete,
    this.onView,
    this.editTooltip = '编辑',
    this.deleteTooltip = '删除',
    this.viewTooltip = '查看',
  });

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (onView != null) {
      children.add(
        ListCardIconAction.view(onPressed: onView, tooltip: viewTooltip),
      );
    }
    if (onEdit != null) {
      if (children.isNotEmpty) children.add(const SizedBox(width: 6));
      children.add(
        ListCardIconAction.edit(onPressed: onEdit, tooltip: editTooltip),
      );
    }
    if (onDelete != null) {
      if (children.isNotEmpty) children.add(const SizedBox(width: 6));
      children.add(
        ListCardIconAction.delete(onPressed: onDelete, tooltip: deleteTooltip),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}
