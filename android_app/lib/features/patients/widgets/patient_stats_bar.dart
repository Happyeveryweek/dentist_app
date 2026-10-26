import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';

/// 筛选/搜索态结果条：共 N 人 · 清除
class PatientStatsBar extends StatelessWidget {
  final int totalCount;
  final int currentPage;
  final bool hasMoreData;
  final String searchQuery;
  final bool isDateRangeFiltering;
  final VoidCallback? onClearFilters;

  const PatientStatsBar({
    super.key,
    required this.totalCount,
    required this.currentPage,
    required this.hasMoreData,
    required this.searchQuery,
    required this.isDateRangeFiltering,
    this.onClearFilters,
  });

  bool get _isFiltered => searchQuery.isNotEmpty || isDateRangeFiltering;

  @override
  Widget build(BuildContext context) {
    if (_isFiltered) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 2, 8, 6),
        color: Colors.transparent,
        child: Row(
          children: [
            Expanded(
              child: Text(
                '共 $totalCount 人',
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (onClearFilters != null)
              TextButton(
                onPressed: onClearFilters,
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.secondaryColor,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('清除', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
      );
    }

    final parts = <String>['$totalCount'];
    if (hasMoreData || currentPage > 1) {
      parts.add('第$currentPage页');
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          parts.join(' · '),
          style: const TextStyle(
            color: AppTheme.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
