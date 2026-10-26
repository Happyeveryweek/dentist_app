import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';

/// 列表底部分页信息条（仅展示，无翻页按钮）。
/// 滑到底自动进下一页由列表 ScrollController 处理。
class ListPaginationBar extends StatelessWidget {
  final int totalCount;
  final int currentPage;
  final int totalPages;
  final String unitLabel;
  final Color? accentColor;

  const ListPaginationBar({
    super.key,
    required this.totalCount,
    required this.currentPage,
    required this.totalPages,
    this.unitLabel = '人',
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    if (totalCount <= 0) {
      return const SizedBox.shrink();
    }

    final pages = totalPages < 1 ? 1 : totalPages;
    final page = currentPage.clamp(1, pages);
    final accent = accentColor ?? AppTheme.secondaryColor;

    return Material(
      color: Colors.white,
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.04),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '共 $totalCount $unitLabel · 第 $page/$pages 页',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.secondaryText,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (pages > 1)
                Text(
                  page < pages ? '滑到底加载下一页' : '已到末页',
                  style: TextStyle(
                    fontSize: 11,
                    color: accent.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
