import 'package:flutter/material.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:intl/intl.dart';
import '../models/user.dart';
import '../theme/app_theme.dart';
import '../widgets/management_ui.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/features/users/widgets/user_dialog.dart';
import 'package:dentist_app/features/users/widgets/user_ui.dart';
import 'package:dentist_app/widgets/toast_manager.dart';
import 'package:dentist_app/widgets/confirm_dialogs.dart';

class UserDetailScreen extends StatelessWidget {
  final User user;
  const UserDetailScreen({super.key, required this.user});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.managementBackground,
    appBar: AppBar(
      title: const Text('用户详情', style: AppTheme.titleStyle),
      actions: [
        IconButton.outlined(
          tooltip: '编辑用户',
          style: IconButton.styleFrom(
            side: const BorderSide(color: AppTheme.managementBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => _editUser(context),
          icon: const Icon(Icons.edit_outlined, color: AppTheme.userAccent),
        ),
        const SizedBox(width: 12),
      ],
    ),
    bottomNavigationBar: ManagementActionBar(
      label: '编辑用户',
      onSave: () => _editUser(context),
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ManagementCard(
            child: Column(
              children: [
                const SizedBox(height: 6),
                UserAvatar(
                  name: UserUi.displayName(user),
                  imageData: user.imageData,
                  size: 68,
                ),
                const SizedBox(height: 16),
                Text(
                  UserUi.displayName(user),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText,
                  ),
                ),
                const SizedBox(height: 6),
                Text('@${user.username}', style: AppTheme.bodyStyle),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    UserRoleBadge(role: user.role),
                    Text(
                      '用户 ID · ${user.id ?? '未分配'}',
                      style: AppTheme.captionStyle,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ManagementCard(
            child: Column(
              children: [
                const ManagementSectionTitle(
                  icon: Icons.person_outline,
                  title: '账号信息',
                ),
                const SizedBox(height: 12),
                ManagementInfoRow(label: '用户名', value: user.username),
                const Divider(height: 1, color: AppTheme.managementBorder),
                ManagementInfoRow(label: '邮箱', value: user.email ?? '未设置'),
                const Divider(height: 1, color: AppTheme.managementBorder),
                ManagementInfoRow(label: '医生姓名', value: user.doctor ?? '未填写'),
                const Divider(height: 1, color: AppTheme.managementBorder),
                ManagementInfoRow(
                  label: '创建日期',
                  value: DateFormat('yyyy-MM-dd').format(user.createdAt),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ManagementCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ManagementSectionTitle(
                  icon: Icons.badge_outlined,
                  title: '角色身份',
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.managementField,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.managementBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      UserRoleBadge(role: user.role),
                      const SizedBox(height: 8),
                      Text(
                        UserUi.roleDescription(user.role),
                        style: AppTheme.bodyStyle,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: () => _deleteUser(context),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorColor),
            icon: const Icon(Icons.delete_outline),
            label: const Text('删除用户'),
          ),
        ],
      ),
    ),
  );

  void _editUser(BuildContext context) {
    UserDialog.open(context, user: user).then((result) {
      if (result == true) {
        // 返回并传递需要刷新的信号
        if (context.mounted) {
          Navigator.pop(context, true);
        }
      }
    });
  }

  void _deleteUser(BuildContext context) async {
    final confirmed = await ModernDeleteDialogManager.showUserDelete(
      context,
      username: user.username,
    );

    if (confirmed == true) {
      if (!context.mounted) return;
      _confirmDeleteUser(context);
    }
  }

  Future<void> _confirmDeleteUser(BuildContext context) async {
    if (!allowWriteEntry(context, onlineOnly: true)) return;
    final userId = user.id;
    if (userId == null) {
      if (context.mounted) {
        SuccessToastManager.showError(context, message: '用户ID无效，无法删除');
      }
      return;
    }
    try {
      final provider = Provider.of<UserProvider>(context, listen: false);
      final deleted = await provider.deleteUser(userId);
      if (!deleted) {
        if (context.mounted) {
          SuccessToastManager.showError(context, message: '用户删除失败，请重试');
        }
        return;
      }

      if (!context.mounted) return;
      DeleteSuccessToastManager.show(context, message: '用户删除成功');
      // 返回并传递需要刷新的信号
      Navigator.pop(context, true);
    } catch (e) {
      if (context.mounted) {
        SuccessToastManager.showError(context, message: '删除失败: $e');
      }
    }
  }
}
