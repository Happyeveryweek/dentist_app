import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../models/user.dart';
import '../../../theme/app_theme.dart';

abstract final class UserUi {
  static const roles = [UserRole.admin, UserRole.doctor, UserRole.user];

  static String roleName(String role) => switch (role) {
    UserRole.admin => '管理员',
    UserRole.doctor => '医生',
    UserRole.user => '普通用户',
    _ => '未知角色',
  };

  static IconData roleIcon(String role) => switch (role) {
    UserRole.admin => Icons.admin_panel_settings_outlined,
    UserRole.doctor => Icons.medical_services_outlined,
    _ => Icons.person_outline,
  };

  static Color roleColor(String role) => switch (role) {
    UserRole.admin => AppTheme.errorColor,
    UserRole.doctor => AppTheme.secondaryColor,
    UserRole.user => AppTheme.navigationSettings,
    _ => AppTheme.secondaryText,
  };

  static String roleDescription(String role) => switch (role) {
    UserRole.admin => '用于诊所账号与日常管理。',
    UserRole.doctor => '用于标识诊疗工作中的医生账号。',
    UserRole.user => '用于标识诊所中的普通用户账号。',
    _ => '当前账号的角色未识别。',
  };

  static String displayName(User user) {
    final doctor = user.doctor?.trim();
    return doctor != null && doctor.isNotEmpty ? doctor : user.username;
  }
}

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.imageData,
    this.size = 48,
  });
  final String name;
  final List<int>? imageData;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bytes = imageData;
    final fallback = Center(
      child:
          name.trim().isEmpty
              ? Icon(
                Icons.person_outline,
                color: AppTheme.userAccent,
                size: size * .5,
              )
              : Text(
                name.trim().characters.first.toUpperCase(),
                style: TextStyle(
                  color: AppTheme.userAccent,
                  fontSize: size * .43,
                  fontWeight: FontWeight.w700,
                ),
              ),
    );
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppTheme.userSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child:
          bytes == null || bytes.isEmpty
              ? fallback
              : Image.memory(
                Uint8List.fromList(bytes),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
    );
  }
}

class UserRoleBadge extends StatelessWidget {
  const UserRoleBadge({super.key, required this.role});
  final String role;

  @override
  Widget build(BuildContext context) {
    final color = UserUi.roleColor(role);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(UserUi.roleIcon(role), size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            UserUi.roleName(role),
            style: TextStyle(fontSize: 11, color: color),
          ),
        ],
      ),
    );
  }
}
