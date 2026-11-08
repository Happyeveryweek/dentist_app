import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/equal_height_search_row.dart';

/// 采购搜索栏组件
/// 职责：显示采购记录的搜索栏
class PurchaseSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchSubmitted;
  final VoidCallback onClear;
  final VoidCallback onShowStatistics;

  const PurchaseSearchBar({
    super.key,
    required this.controller,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onClear,
    required this.onShowStatistics,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: EqualHeightSearchRow(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: '搜索供应商、医生或备注...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon:
                    controller.text.isNotEmpty
                        ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: onClear,
                        )
                        : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: Colors.grey[100],
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              textInputAction: TextInputAction.search,
              onChanged: onSearchChanged,
              onSubmitted: (_) => onSearchSubmitted(),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: '采购统计图表',
            child: Material(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(AppTheme.smallBorderRadius),
              child: InkWell(
                onTap: onShowStatistics,
                borderRadius: BorderRadius.circular(AppTheme.smallBorderRadius),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      AppTheme.smallBorderRadius,
                    ),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.bar_chart_rounded,
                        size: 18,
                        color: Colors.green.shade700,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '统计',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.green.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
