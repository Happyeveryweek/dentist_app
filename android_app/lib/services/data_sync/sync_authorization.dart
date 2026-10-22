import 'dart:convert';

import 'primary_store.dart';
import 'sync_protocol.dart';

class ServerActor {
  ServerActor({
    required this.id,
    required this.role,
    required this.doctor,
    required this.modulePermissions,
  });

  final int id;
  final String role;
  final String? doctor;
  final String? modulePermissions;

  bool get isAdmin => role == 'admin';

  bool allowsModule(String moduleId) {
    if (isAdmin) return true;
    if (moduleId == 'dashboard') return true;
    final raw = modulePermissions;
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      if (decoded[moduleId] == true) return true;
      if (moduleId == 'medical_records' && decoded['medical'] == true) {
        return true;
      }
      return false;
    } on FormatException {
      return false;
    }
  }
}

Future<ServerActor> loadActor(PrimaryTransaction tx, int userId) async {
  final row = await tx.readRow('users', userId);
  if (row == null) {
    throw SyncProtocolException('permission_denied', '服务器上不存在当前用户');
  }
  final role = row['role'];
  if (role is! String || role.isEmpty) {
    throw SyncProtocolException('permission_denied', '用户角色无效');
  }
  final doctor = row['doctor'];
  final permissions = row['module_permissions'];
  return ServerActor(
    id: userId,
    role: role,
    doctor: doctor is String ? doctor : null,
    modulePermissions: permissions is String ? permissions : null,
  );
}

void authorizeCommand({
  required ServerActor actor,
  required SyncCommand command,
  Map<String, Object?>? targetRow,
}) {
  if (command.actorUserId != actor.id) {
    throw SyncProtocolException('permission_denied', '操作者与认证用户不一致');
  }
  if (command.commandType == CommandType.aiProviderSettingsSave) {
    final fields = command.payload.fields;
    if ((fields['account_user_id'] ?? targetRow?['account_user_id']) !=
            actor.id ||
        (fields['database_uuid'] ?? targetRow?['database_uuid']) !=
            command.databaseUuid ||
        (targetRow != null && targetRow['account_user_id'] != actor.id)) {
      throw SyncProtocolException('permission_denied', '只能保存当前主库中本人的 AI 配置');
    }
  }
  if (command.commandType == CommandType.userAuthUpgrade) {
    final root = command.payload.rootRef;
    if (root.isEmpty) {
      throw SyncProtocolException('validation', '密码升级缺少目标用户');
    }
    final ref = RowRef.parse(root);
    if (!ref.server || ref.id != actor.id) {
      throw SyncProtocolException('permission_denied', '只能升级当前用户自己的密码');
    }
    return;
  }
  const adminOnly = {
    CommandType.syncDeleteMissingIndexes,
    CommandType.initialDataImport,
    CommandType.patientsRefreshPinyin,
    CommandType.invalidRecordsCleanup,
  };
  if (adminOnly.contains(command.commandType) && !actor.isAdmin) {
    throw SyncProtocolException('permission_denied', '该维护命令仅管理员可执行');
  }
  if (!actor.allowsModule(command.commandType.moduleId)) {
    throw SyncProtocolException('permission_denied', '没有模块权限');
  }
  if (actor.isAdmin || targetRow == null || !targetRow.containsKey('doctor')) {
    return;
  }
  if (command.payload.mutationKind == MutationKind.create) return;
  final doctor = targetRow['doctor'];
  if (doctor is! String || doctor.isEmpty) return;
  if (actor.doctor == null || actor.doctor != doctor) {
    throw SyncProtocolException('permission_denied', '不能修改其他医生的记录');
  }
}
