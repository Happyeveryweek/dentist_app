import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

/// 通用分页控件（嵌入在列表卡片底部）。
///
/// 左侧「共 N 条」，中间页码（带省略号，首末页禁用上一页/下一页），
/// 右侧每页条数下拉与「跳至 [ ] 页」+「确定」（回车或点确定跳转，超出范围会被限制并提示）。
/// 与具体业务领域无关，页码 / 每页条数变更交给调用方处理。
class PaginationControl extends StatelessWidget {
  const PaginationControl({
    super.key,
    required this.currentPage,
    required this.pageSize,
    required this.totalRecords,
    required this.onPageChanged,
    this.onPageSizeChanged,
    this.pageSizeOptions = const [10, 20, 50, 100],
  });

  final int currentPage;
  final int pageSize;
  final int totalRecords;
  final ValueChanged<int> onPageChanged;

  /// 每页条数变更回调；为空时不显示每页条数下拉。
  final ValueChanged<int>? onPageSizeChanged;
  final List<int> pageSizeOptions;

  int get totalPages =>
      totalRecords > 0 && pageSize > 0 ? (totalRecords / pageSize).ceil() : 1;

  void _goToPage(int page) {
    final target = page.clamp(1, totalPages);
    if (target != currentPage) {
      onPageChanged(target);
    }
  }

  /// 生成页码序列，null 表示省略号。
  static List<int?> pageItems(int current, int total) {
    if (total <= 7) {
      return [for (var i = 1; i <= total; i++) i];
    }
    if (current <= 4) {
      return [1, 2, 3, 4, 5, null, total];
    }
    if (current >= total - 3) {
      return [1, null, for (var i = total - 4; i <= total; i++) i];
    }
    return [1, null, current - 1, current, current + 1, null, total];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pages = totalPages;
    final effectivePage = currentPage.clamp(1, pages);
    final mutedStyle = TextStyle(fontSize: 12, color: tokens.textMuted);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final medium = constraints.maxWidth >= 520;
        return Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: tokens.divider)),
          ),
          child: Row(
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '共 '),
                    TextSpan(
                      text: '$totalRecords',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: context.colors.onSurface,
                      ),
                    ),
                    const TextSpan(text: ' 条'),
                  ],
                ),
                style: mutedStyle,
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _PageButton(
                      key: const ValueKey('pagination-prev'),
                      icon: Icons.chevron_left_rounded,
                      tooltip: '上一页',
                      onPressed: effectivePage > 1
                          ? () => _goToPage(effectivePage - 1)
                          : null,
                    ),
                    if (medium)
                      for (final item in pageItems(effectivePage, pages))
                        item == null
                            ? SizedBox(
                                width: 28,
                                child: Center(
                                  child: Text('…', style: mutedStyle),
                                ),
                              )
                            : _PageButton(
                                key: ValueKey('pagination-page-$item'),
                                label: '$item',
                                active: item == effectivePage,
                                onPressed: () => _goToPage(item),
                              )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child:
                            Text('$effectivePage / $pages', style: mutedStyle),
                      ),
                    _PageButton(
                      key: const ValueKey('pagination-next'),
                      icon: Icons.chevron_right_rounded,
                      tooltip: '下一页',
                      onPressed: effectivePage < pages
                          ? () => _goToPage(effectivePage + 1)
                          : null,
                    ),
                  ],
                ),
              ),
              if (wide && onPageSizeChanged != null) ...[
                _PageSizeSelect(
                  pageSize: pageSize,
                  options: pageSizeOptions,
                  onChanged: onPageSizeChanged!,
                ),
                const SizedBox(width: 12),
              ],
              if (wide)
                _PageJumper(
                  totalPages: pages,
                  onJump: _goToPage,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PageButton extends StatelessWidget {
  const _PageButton({
    super.key,
    this.label,
    this.icon,
    this.tooltip,
    this.active = false,
    required this.onPressed,
  });

  final String? label;
  final IconData? icon;
  final String? tooltip;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final enabled = onPressed != null;
    final fg = active
        ? tokens.cardBackground
        : enabled
            ? context.colors.onSurface.withValues(alpha: 0.8)
            : tokens.disabledText;
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: active ? tokens.primaryAccent : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: tokens.primaryAccent.withValues(alpha: 0.08),
          onTap: active ? null : onPressed,
          mouseCursor: enabled && !active
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            child: Center(
              child: icon != null
                  ? Icon(icon, size: 18, color: fg)
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        label!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}

class _PageSizeSelect extends StatelessWidget {
  const _PageSizeSelect({
    required this.pageSize,
    required this.options,
    required this.onChanged,
  });

  final int pageSize;
  final List<int> options;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final values = {...options, pageSize}.toList()..sort();
    return PopupMenuButton<int>(
      key: const ValueKey('pagination-page-size'),
      tooltip: '每页条数',
      initialValue: pageSize,
      onSelected: (v) {
        if (v != pageSize) onChanged(v);
      },
      position: PopupMenuPosition.over,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      itemBuilder: (context) => [
        for (final v in values)
          PopupMenuItem<int>(
            value: v,
            height: 36,
            child: Text(
              '$v 条/页',
              style: TextStyle(
                fontSize: 13,
                color: v == pageSize ? tokens.primaryAccent : null,
                fontWeight: v == pageSize ? FontWeight.w700 : null,
              ),
            ),
          ),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.only(left: 10, right: 6),
        decoration: BoxDecoration(
          border: Border.all(color: tokens.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$pageSize 条/页',
              style: TextStyle(
                fontSize: 12,
                color: context.colors.onSurface.withValues(alpha: 0.8),
              ),
            ),
            Icon(Icons.expand_more_rounded, size: 16, color: tokens.iconMuted),
          ],
        ),
      ),
    );
  }
}

class _PageJumper extends StatefulWidget {
  const _PageJumper({required this.totalPages, required this.onJump});

  final int totalPages;
  final ValueChanged<int> onJump;

  @override
  State<_PageJumper> createState() => _PageJumperState();
}

class _PageJumperState extends State<_PageJumper> {
  final TextEditingController _controller = TextEditingController();
  bool _invalid = false;
  bool _focused = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final page = int.tryParse(_controller.text.trim());
    if (page == null || page < 1 || page > widget.totalPages) {
      setState(() => _invalid = _controller.text.trim().isNotEmpty);
      if (page != null) {
        widget.onJump(page.clamp(1, widget.totalPages));
      }
      return;
    }
    setState(() => _invalid = false);
    widget.onJump(page);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = TextStyle(fontSize: 12, color: tokens.textMuted);
    return Tooltip(
      message: _invalid ? '请输入 1 - ${widget.totalPages} 之间的页码' : '',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('跳至', style: style),
          const SizedBox(width: 6),
          Container(
            key: const ValueKey('pagination-jump-field'),
            width: 56,
            height: 30,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: tokens.cardBackground,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _invalid
                    ? tokens.error
                    : (_focused ? tokens.primaryAccent : tokens.border),
                width: _focused || _invalid ? 1.5 : 1,
              ),
            ),
            child: Focus(
              onFocusChange: (f) => setState(() => _focused = f),
              child: TextField(
                controller: _controller,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                textInputAction: TextInputAction.go,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  color: context.colors.onSurface,
                ),
                onChanged: (_) {
                  if (_invalid) setState(() => _invalid = false);
                },
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration.collapsed(
                  hintText: '',
                  filled: false,
                ).copyWith(
                  isDense: true,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text('页', style: style),
          const SizedBox(width: 6),
          SizedBox(
            height: 30,
            child: TextButton(
              key: const ValueKey('pagination-jump-confirm'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                foregroundColor: tokens.primaryAccent,
              ),
              onPressed: _submit,
              child: const Text('确定', style: TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}
