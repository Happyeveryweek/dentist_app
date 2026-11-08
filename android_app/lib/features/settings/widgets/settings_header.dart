import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/unified_page_header.dart';

/// 设置页标题与三个移动标签。
class SettingsHeader extends StatelessWidget {
  const SettingsHeader({super.key, this.tabController});
  final TabController? tabController;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.cardTheme.color ?? theme.colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const UnifiedPageHeader(title: '设置', accent: AppTheme.pageSettings),
          TabBar(
            isScrollable: MediaQuery.textScalerOf(context).scale(14) > 18.9,
            controller: tabController,
            indicatorColor: theme.colorScheme.primary,
            indicatorWeight: 3,
            indicatorSize: TabBarIndicatorSize.label,
            labelColor: theme.colorScheme.primary,
            unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
            labelStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            unselectedLabelStyle: const TextStyle(fontSize: 14),
            tabs: const [
              Tab(height: 49, text: '数据源'),
              Tab(height: 49, text: '备份还原'),
              Tab(height: 49, text: '系统设置'),
            ],
          ),
        ],
      ),
    );
  }
}
