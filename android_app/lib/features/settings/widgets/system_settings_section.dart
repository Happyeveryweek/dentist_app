import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app/providers/settings_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/screens/users_screen.dart';
import 'package:dentist_app/features/users/services/user_permission_service.dart';
import 'package:dentist_app/widgets/user_avatar.dart';
import '../../users/widgets/user_ui.dart' show UserUi;
import 'settings_ui.dart';

/// 系统设置：预约提醒和账户入口共用移动设置页样式。
class SystemSettingsSection extends StatelessWidget {
  const SystemSettingsSection({super.key, required this.onLogout});
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) =>
      Consumer2<SettingsProvider, UserProvider>(
        builder: (context, settingsProvider, userProvider, _) {
          final colors = Theme.of(context).colorScheme;
          final user = userProvider.currentUser;
          final canManage = UserPermissionService.canManageUsers(user);
          return SettingsPageLayout(
            children: [
              const SettingsIntro('按你的习惯工作', '管理预约提醒与当前登录账户。'),
              SyncMaintenancePanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (user != null) ...[
                          UserAvatar(
                            imageData: user.imageData,
                            username: user.username,
                            role: user.role,
                            radius: 26,
                          ),
                          const SizedBox(width: 14),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user?.username ?? '尚未登录',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (user != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  UserUi.roleName(user.role),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 30),
                    const SettingsNote('当前登录账户的权限决定可管理的功能。'),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SettingsSectionHeading('通知与提醒'),
              SyncMaintenancePanel(
                child: SettingsPreference(
                  title: '预约提醒',
                  description: '在预约时间前提醒，减少遗漏。',
                  control: Semantics(
                    label: '预约提醒',
                    child: Switch(
                      value: settingsProvider.appointmentReminder,
                      onChanged: settingsProvider.updateAppointmentReminder,
                    ),
                  ),
                ),
              ),
              if (canManage) ...[
                const SizedBox(height: 20),
                const SettingsSectionHeading('账户管理'),
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SyncMaintenanceListAction(
                    title: '用户管理',
                    description: '管理诊所账户与使用权限',
                    icon: Icons.people_outline_rounded,
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const UsersScreen(),
                          ),
                        ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SyncMaintenanceAction(
                label: '退出登录',
                dangerous: true,
                onPressed: onLogout,
              ),
              const SizedBox(height: 10),
              const Center(child: SettingsNote('退出前，请确认当前编辑的内容已保存。')),
            ],
          );
        },
      );
}
