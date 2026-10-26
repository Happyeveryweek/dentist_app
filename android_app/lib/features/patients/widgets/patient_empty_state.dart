import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/utils/permission_utils.dart';

/// 患者空状态：无数据 / 无筛选结果。
class PatientEmptyState extends StatelessWidget {
  final String searchQuery;
  final bool isFiltered;
  final VoidCallback onClearSearch;
  final VoidCallback onAddPatient;

  const PatientEmptyState({
    super.key,
    required this.searchQuery,
    this.isFiltered = false,
    required this.onClearSearch,
    required this.onAddPatient,
  });

  @override
  Widget build(BuildContext context) {
    final filtered = isFiltered || searchQuery.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              filtered ? Icons.search_off : Icons.people_outline,
              size: 64,
              color: AppTheme.lightText.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 12),
            Text(
              filtered ? '未找到符合条件的患者' : '暂无患者数据',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                color: AppTheme.secondaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 16),
            if (filtered)
              TextButton(
                onPressed: onClearSearch,
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.secondaryColor,
                ),
                child: const Text('清除筛选'),
              )
            else
              PermissionWrapper(
                module: 'patients',
                action: 'create',
                hideWhenDenied: true,
                child: FilledButton.tonalIcon(
                  onPressed: onAddPatient,
                  icon: const Icon(Icons.add),
                  label: const Text('添加首位患者'),
                  style: FilledButton.styleFrom(
                    foregroundColor: AppTheme.secondaryColor,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
