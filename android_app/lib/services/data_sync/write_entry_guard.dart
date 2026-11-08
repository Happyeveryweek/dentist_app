import 'package:flutter/material.dart';

import '../../widgets/toast_manager.dart';
import 'patient_sync_session.dart';
import 'sync_runtime.dart';

/// 只读取已知状态，不发起网络等待；实际提交仍由会话核验连接和权限。
bool allowWriteEntry(BuildContext context, {bool onlineOnly = false}) {
  final runtime = SyncRuntime.instance;
  final session = runtime.session;
  String? reason;
  if (runtime.configurationRequiresRestart) {
    reason = '数据源配置已改变，请完整重启应用后再保存。';
  } else if (session == null && runtime.requiresConfiguredSession) {
    reason = 'MySQL 主库尚未就绪，请检查“同步与本地副本”中的连接状态。输入已保留。';
  } else if (session is PatientSyncSession &&
      session.offline &&
      (onlineOnly || !session.emergencyOfflineEnabled)) {
    reason =
        onlineOnly
            ? 'MySQL 主库已离线，此操作必须联网。请恢复连接后重试，输入已保留。'
            : 'MySQL 主库已离线，本次未提交，输入已保留。请恢复连接，或到“同步与本地副本”手动开启应急离线录入。';
  }
  if (reason == null) return true;
  SuccessToastManager.showError(context, message: reason);
  return false;
}
