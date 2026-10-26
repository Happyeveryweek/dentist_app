import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/unified_page_header.dart';

/// 仪表盘头部组件
class DashboardHeader extends StatelessWidget {
  const DashboardHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return const UnifiedPageHeader(
      title: '牙科诊所管理系统',
      accent: AppTheme.pageDashboard,
      padding: EdgeInsets.symmetric(horizontal: 4),
    );
  }
}
