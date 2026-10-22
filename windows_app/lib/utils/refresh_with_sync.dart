import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/data_sync/patient_sync_session.dart';
import '../services/data_sync/sync_runtime.dart';
import '../widgets/success_toast.dart';

/// 测试注入：替代 [SyncRuntime.instance.synchronize]。
@visibleForTesting
Future<SyncRunResult> Function()? debugRefreshSynchronizer;

/// 刷新按钮 / 下拉刷新的同步步骤：已绑定同步会话且在线时先拉一次增量（20 秒超时）。
/// 未绑定会话（单机 SQLite）什么都不做；离线、超时或失败时简短提示，调用方照常读本机缓存。
/// 与 Android 端 refresh_with_sync.dart 逻辑一致，提示改用 Windows 的 [AppToastManager]。
Future<void> syncBeforeRefresh(
  BuildContext context, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final custom = debugRefreshSynchronizer;
  final session = SyncRuntime.instance.session;
  if (custom == null && session == null) return;
  String? failure;
  if (custom == null && session is PatientSyncSession && session.offline) {
    failure = 'MySQL 离线';
  } else {
    try {
      final result =
          await (custom ?? SyncRuntime.instance.synchronize)().timeout(timeout);
      if (!result.ok) failure = result.message;
    } on TimeoutException {
      failure = '连接主库超时';
    } catch (e) {
      failure = '$e';
    }
  }
  if (failure != null && context.mounted) {
    AppToastManager.showError(context, message: '同步未完成，显示本机缓存：$failure');
  }
}

/// 先 [syncBeforeRefresh]，再执行 [reload]（从本机缓存重新读取）。
Future<void> refreshWithSync(
  BuildContext context,
  FutureOr<void> Function() reload, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  await syncBeforeRefresh(context, timeout: timeout);
  if (!context.mounted) return;
  await reload();
}
