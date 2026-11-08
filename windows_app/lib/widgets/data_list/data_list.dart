import 'package:flutter/material.dart';

import '../../theme/theme_context_extensions.dart';
import '../desktop_tooltip.dart';

/// 统一列表（表格式）组件集合：
/// [DataListCard] 白色容器卡片 + 表头 + 行列表 + 底部分页；
/// [DataListRow] 与表头列对齐的数据行（悬停高亮、细分隔线）；
/// [DataListGroupHeader] 分组标题行；
/// [DataListActions] 统一的幽灵图标操作按钮（删除悬停变红）；
/// [SoftChip] 柔和状态标签；[ListHeaderActions] 页头操作区（一个主按钮）。

/// 列定义。
class DataListColumn {
  const DataListColumn(
    this.label, {
    this.flex = 1,
    this.width,
    this.alignEnd = false,
    this.minTableWidth = 0,
  });

  final String label;

  /// 按比例分配宽度（[width] 为空时生效）。
  final int flex;

  /// 固定宽度。
  final double? width;

  /// 右对齐（金额、数量等）。
  final bool alignEnd;

  /// 表格可用宽度小于该值时隐藏此列（低优先级列）。
  final double minTableWidth;
}

/// 操作列宽度。
const double kDataListActionsWidth = 112;
const double _rowHPadding = 20;

class DataListScope extends InheritedWidget {
  const DataListScope({
    super.key,
    required this.columns,
    required this.visible,
    required this.hasActions,
    required super.child,
  });

  final List<DataListColumn> columns;
  final List<bool> visible;
  final bool hasActions;

  static DataListScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<DataListScope>();
    assert(scope != null, 'DataListRow 必须位于 DataListCard 内');
    return scope!;
  }

  @override
  bool updateShouldNotify(DataListScope oldWidget) =>
      oldWidget.columns != columns ||
      oldWidget.hasActions != hasActions ||
      !_listEquals(oldWidget.visible, visible);

  static bool _listEquals(List<bool> a, List<bool> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 列表容器卡片：表头 + 内容 + 底部（通常是分页）。
class DataListCard extends StatelessWidget {
  const DataListCard({
    super.key,
    required this.columns,
    this.itemCount = 0,
    this.itemBuilder,
    this.body,
    this.footer,
    this.hasActions = true,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 16),
    this.controller,
    this.emptyState,
  });

  final List<DataListColumn> columns;
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;

  /// 自定义内容（例如外部构建的 ListView）；设置后忽略 [itemBuilder]。
  final Widget? body;
  final Widget? footer;
  final bool hasActions;
  final EdgeInsetsGeometry margin;
  final ScrollController? controller;

  /// 无数据时在卡片内显示的内容。
  final Widget? emptyState;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(tokens.borderRadius),
        boxShadow: tokens.cardShadow,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final visible = [
            for (final c in columns) width >= c.minTableWidth,
          ];
          return DataListScope(
            columns: columns,
            visible: visible,
            hasActions: hasActions,
            child: Column(
              children: [
                const DataListHeaderRow(),
                Expanded(
                  child: body ??
                      (itemCount == 0 && emptyState != null
                          ? Center(child: emptyState)
                          : ListView.builder(
                              controller: controller,
                              itemCount: itemCount,
                              itemBuilder: itemBuilder!,
                            )),
                ),
                if (footer != null) footer!,
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 文本列左对齐、数字列右对齐；表头与单元格共用同一套对齐。
List<Widget> _layoutCells(
  DataListScope scope,
  List<Widget> cells,
  Widget? actions, {
  bool actionsCentered = true,
}) {
  final children = <Widget>[];
  for (var i = 0; i < scope.columns.length && i < cells.length; i++) {
    if (!scope.visible[i]) continue;
    final column = scope.columns[i];
    final alignment =
        column.alignEnd ? Alignment.centerRight : Alignment.centerLeft;
    // 占满列宽再对齐，避免短数字/长表头在窄列里看起来像居中。
    final aligned = SizedBox(
      width: double.infinity,
      child: Align(
        alignment: alignment,
        child: cells[i],
      ),
    );
    if (children.isNotEmpty) children.add(const SizedBox(width: 12));
    children.add(
      column.width != null
          ? SizedBox(width: column.width, child: aligned)
          : Expanded(flex: column.flex, child: aligned),
    );
  }
  if (scope.hasActions) {
    children.add(const SizedBox(width: 12));
    children.add(
      SizedBox(
        width: kDataListActionsWidth,
        child: Align(
          alignment: actionsCentered ? Alignment.center : Alignment.centerRight,
          child: actions ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
  return children;
}

/// 表头行。
class DataListHeaderRow extends StatelessWidget {
  const DataListHeaderRow({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scope = DataListScope.of(context);
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: tokens.textMuted,
    );
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: _rowHPadding),
      decoration: BoxDecoration(
        color: tokens.tableHeaderBackground,
        border: Border(bottom: BorderSide(color: tokens.divider)),
      ),
      child: Row(
        children: _layoutCells(
          scope,
          [
            for (final c in scope.columns)
              Text(
                c.label,
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: c.alignEnd ? TextAlign.right : TextAlign.left,
              ),
          ],
          scope.hasActions
              ? Text('操作', style: style, textAlign: TextAlign.center)
              : null,
        ),
      ),
    );
  }
}

/// 数据行：与表头列对齐，悬停高亮，底部细分隔线。
class DataListRow extends StatefulWidget {
  const DataListRow({
    super.key,
    required this.cells,
    this.actions,
    this.onTap,
    this.minHeight = 52,
  });

  final List<Widget> cells;
  final Widget? actions;
  final VoidCallback? onTap;
  final double minHeight;

  @override
  State<DataListRow> createState() => _DataListRowState();
}

class _DataListRowState extends State<DataListRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scope = DataListScope.of(context);
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: DataListRowHover(
          hovered: _hovered,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            constraints: BoxConstraints(minHeight: widget.minHeight),
            padding: const EdgeInsets.symmetric(
              horizontal: _rowHPadding,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: _hovered ? tokens.listItemHoverBackground : null,
              border: Border(
                bottom:
                    BorderSide(color: tokens.divider.withValues(alpha: 0.6)),
              ),
            ),
            child: Row(
              children: _layoutCells(scope, widget.cells, widget.actions),
            ),
          ),
        ),
      ),
    );
  }
}

/// 向下传递“所在行是否悬停”，操作按钮据此加深颜色。
class DataListRowHover extends InheritedWidget {
  const DataListRowHover({
    super.key,
    required this.hovered,
    required super.child,
  });

  final bool hovered;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DataListRowHover>()?.hovered ??
      false;

  @override
  bool updateShouldNotify(DataListRowHover oldWidget) =>
      oldWidget.hovered != hovered;
}

/// 分组标题行（例如预约按日期分组）。
class DataListGroupHeader extends StatelessWidget {
  const DataListGroupHeader({
    super.key,
    required this.title,
    this.color,
    this.trailing,
  });

  final String title;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding:
          const EdgeInsets.symmetric(horizontal: _rowHPadding, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.tableHeaderBackground.withValues(alpha: 0.6),
        border: Border(bottom: BorderSide(color: tokens.divider)),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color ?? tokens.primaryAccent,
            ),
          ),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

/// 幽灵图标按钮：默认弱化，所在行悬停时为主色；危险按钮自身悬停时变红。
class GhostIconButton extends StatefulWidget {
  const GhostIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.danger = false,
    this.locked = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool danger;

  /// 无权限时显示锁图标（仍可点击以提示）。
  final bool locked;

  @override
  State<GhostIconButton> createState() => _GhostIconButtonState();
}

class _GhostIconButtonState extends State<GhostIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final rowHovered = DataListRowHover.of(context);
    Color color;
    Color? background;
    if (widget.locked || widget.onPressed == null) {
      color = tokens.iconMuted.withValues(alpha: 0.6);
    } else if (_hovered && widget.danger) {
      color = tokens.error;
      background = tokens.error.withValues(alpha: 0.12);
    } else if (_hovered) {
      color = tokens.primaryAccent;
      background = tokens.primaryAccent.withValues(alpha: 0.12);
    } else {
      color = rowHovered ? tokens.primaryAccent : tokens.iconMuted;
    }
    return DesktopTooltip(
      message: widget.locked ? '权限不足' : widget.tooltip,
      child: MouseRegion(
        cursor: widget.onPressed != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              widget.locked ? Icons.lock_outline : widget.icon,
              size: 17,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一的 查看 / 编辑 / 删除 操作按钮组。
class DataListActions extends StatelessWidget {
  const DataListActions({
    super.key,
    this.onView,
    this.onEdit,
    this.onDelete,
    this.canEdit = true,
    this.canDelete = true,
    this.onEditDenied,
    this.onDeleteDenied,
    this.leading = const [],
  });

  final VoidCallback? onView;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback? onEditDenied;
  final VoidCallback? onDeleteDenied;

  /// 额外的按钮，排在查看前面。
  final List<Widget> leading;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...leading,
        if (onView != null)
          GhostIconButton(
            icon: Icons.visibility_outlined,
            tooltip: '查看',
            onPressed: onView,
          ),
        if (onEdit != null || onEditDenied != null)
          GhostIconButton(
            icon: Icons.edit_outlined,
            tooltip: '编辑',
            locked: !canEdit,
            onPressed: canEdit ? onEdit : onEditDenied,
          ),
        if (onDelete != null || onDeleteDenied != null)
          GhostIconButton(
            icon: Icons.delete_outline,
            tooltip: '删除',
            danger: true,
            locked: !canDelete,
            onPressed: canDelete ? onDelete : onDeleteDenied,
          ),
      ],
    );
  }
}

/// 柔和状态标签。
class SoftChip extends StatelessWidget {
  const SoftChip({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 单元格文字（单行省略）。
class CellText extends StatelessWidget {
  const CellText(
    this.text, {
    super.key,
    this.muted = false,
    this.bold = false,
    this.color,
    this.tabular = false,
    this.textAlign,
  });

  final String text;
  final bool muted;
  final bool bold;
  final Color? color;
  final bool tabular;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: TextStyle(
        fontSize: 13,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        color: color ?? (muted ? tokens.textMuted : null),
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      ),
    );
  }
}

/// 名称单元格：圆形/圆角首字头像 + 名称 + 可选副标题。
class AvatarNameCell extends StatelessWidget {
  const AvatarNameCell({
    super.key,
    required this.name,
    required this.color,
    this.subtitle,
    this.square = false,
    this.initial,
    this.icon,
  });

  final String name;
  final Color color;
  final String? subtitle;
  final bool square;
  final String? initial;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final letter = initial ?? (name.isNotEmpty ? name.characters.first : '?');
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(square ? 8 : 15),
          ),
          child: icon != null
              ? Icon(icon, size: 16, color: color)
              : Text(
                  letter,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: tokens.textMuted),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 页头次要操作定义。
class ListHeaderAction {
  const ListHeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
}

/// 页头操作区：若干描边图标按钮 + 一个紫色主按钮。
class ListHeaderActions extends StatelessWidget {
  const ListHeaderActions({
    super.key,
    this.actions = const [],
    this.primaryLabel,
    this.primaryIcon = Icons.add_rounded,
    this.onPrimary,
    this.trailingPadding = 16,
  });

  final List<ListHeaderAction> actions;
  final String? primaryLabel;
  final IconData primaryIcon;
  final VoidCallback? onPrimary;
  final double trailingPadding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: EdgeInsets.only(right: trailingPadding),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final a in actions) ...[
            Tooltip(
              message: a.tooltip,
              child: SizedBox(
                width: 36,
                height: 36,
                child: OutlinedButton(
                  onPressed: a.onPressed,
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: tokens.primaryAccent,
                    backgroundColor: tokens.cardBackground,
                    side: BorderSide(color: tokens.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Icon(a.icon, size: 18),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (primaryLabel != null)
            SizedBox(
              height: 36,
              child: FilledButton.icon(
                onPressed: onPrimary,
                icon: Icon(primaryIcon, size: 18),
                label: Text(primaryLabel!),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.primaryAccent,
                  foregroundColor: tokens.cardBackground,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 分段选项。
class SegmentOption<T> {
  const SegmentOption(this.value, this.label, {this.key});

  final T value;
  final String label;
  final Key? key;
}

/// 分段切换控件（浅底胶囊，选中项白底主色字）。
class SegmentedFilter<T> extends StatelessWidget {
  const SegmentedFilter({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.expand = false,
  });

  final List<SegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// 是否平分可用宽度（例如作为页内标签页使用）。
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    Widget segment(SegmentOption<T> o) {
      final selected = o.value == value;
      return MouseRegion(
        key: o.key,
        cursor: selected ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: selected ? null : () => onChanged(o.value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 30,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? tokens.cardBackground : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: tokens.shadow.withValues(alpha: 0.08),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              o.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? tokens.primaryAccent : tokens.textMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final o in options)
            expand ? Expanded(child: segment(o)) : segment(o),
        ],
      ),
    );
  }
}
