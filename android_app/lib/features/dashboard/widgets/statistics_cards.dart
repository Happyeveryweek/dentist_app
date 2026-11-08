import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/permission_utils.dart';
import '../../../widgets/home_tab_scope.dart';
import 'stat_card.dart';
import '../../../widgets/app_color_icon.dart';

/// 统计卡片组组件
class StatisticsCards extends StatelessWidget {
  final int patientCount;
  final int appointmentCount;
  final int completedAppointments;
  final int upcomingAppointments;
  final Animation<double> fadeAnimation;

  const StatisticsCards({
    super.key,
    required this.patientCount,
    required this.appointmentCount,
    required this.completedAppointments,
    required this.upcomingAppointments,
    required this.fadeAnimation,
  });

  Future<void> _goPatients(BuildContext context) async {
    final hasPermission = await PermissionUtils.canEdit(context, 'patients');
    if (!context.mounted) return;
    if (!hasPermission) {
      PermissionUtils.showPermissionDeniedMessage(
        context,
        customMessage: '您没有权限访问患者管理',
      );
      return;
    }
    final scope = HomeTabScope.maybeOf(context);
    if (scope != null) {
      scope.openPatients();
    }
  }

  Future<void> _goAppointments(
    BuildContext context, {
    String? filterStatus,
  }) async {
    final hasPermission = await PermissionUtils.canEdit(
      context,
      'appointments',
    );
    if (!context.mounted) return;
    if (!hasPermission) {
      PermissionUtils.showPermissionDeniedMessage(
        context,
        customMessage: '您没有权限访问预约管理',
      );
      return;
    }
    final scope = HomeTabScope.maybeOf(context);
    if (scope != null) {
      scope.openAppointments(filterStatus: filterStatus);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: fadeAnimation,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: StatCard(
                  title: '患者总数',
                  value: patientCount.toString(),
                  icon: AppColorIconKind.patients,
                  color: AppTheme.pageDashboard,
                  onTap: () => _goPatients(context),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: StatCard(
                  title: '预约总数',
                  value: appointmentCount.toString(),
                  icon: AppColorIconKind.calendar,
                  color: AppTheme.pageAppointment,
                  onTap: () => _goAppointments(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  title: '已完成',
                  value: completedAppointments.toString(),
                  icon: AppColorIconKind.complete,
                  color: const Color(0xFF16A34A),
                  onTap: () => _goAppointments(context, filterStatus: '已完成'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: StatCard(
                  title: '待处理',
                  value: upcomingAppointments.toString(),
                  icon: AppColorIconKind.clock,
                  color: const Color(0xFFD97706),
                  onTap: () => _goAppointments(context, filterStatus: '已预约'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
