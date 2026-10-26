import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/unified_page_header.dart';

/// 设置页面头部：统一色条标题 + TabBar
class SettingsHeader extends StatelessWidget {
  final TabController? tabController;
  final VoidCallback onLogout;

  const SettingsHeader({super.key, this.tabController, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnifiedPageHeader(
            title: '系统设置',
            accent: AppTheme.pageSettings,
            trailing: UnifiedHeaderActionButton(
              icon: Icons.logout_rounded,
              accent: AppTheme.secondaryText,
              onPressed: onLogout,
              tooltip: '退出登录',
            ),
          ),
          const SizedBox(height: 8),
          TabBar(
            controller: tabController,
            indicatorColor: AppTheme.pageSettings,
            indicatorWeight: 2.5,
            labelColor: AppTheme.pageSettings,
            unselectedLabelColor: AppTheme.lightText,
            labelStyle: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
            unselectedLabelStyle: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
            tabs: const [
              Tab(icon: Icon(Icons.storage_rounded, size: 18), text: '数据源'),
              Tab(icon: Icon(Icons.backup_outlined, size: 18), text: '备份还原'),
              Tab(icon: Icon(Icons.settings_rounded, size: 18), text: '系统设置'),
            ],
          ),
        ],
      ),
    );
  }
}
