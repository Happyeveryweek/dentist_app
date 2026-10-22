import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/data_sync/sync_runtime.dart';
import '../widgets/toast_manager.dart';

/// 测试注入：替代 [SyncRuntime.instance.synchronize]。
@visibleForTesting
Future<SyncRunResult> Function()? debugRefreshSynchronizer;

/// 下拉刷新 / 刷新按钮：同步模式下先向主库拉一次增量（含删除），再重新读本机缓存。
/// 未绑定同步会话（单机 SQLite 等）直接 reload；离线、超时或失败时提示并照常显示缓存。
Future<void> refreshWithSync(
  BuildContext context,
  Future<void> Function() reload, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final custom = debugRefreshSynchronizer;
  if (custom != null || SyncRuntime.instance.session != null) {
    String? failure;
    try {
      final result = await (custom ?? SyncRuntime.instance.synchronize)()
          .timeout(timeout);
      if (!result.ok) failure = result.message;
    } on TimeoutException {
      failure = '连接主库超时';
    } catch (e) {
      failure = '$e';
    }
    if (failure != null && context.mounted) {
      SuccessToastManager.showError(context, message: '同步失败，显示本机缓存：$failure');
    }
  }
  if (!context.mounted) return;
  await reload();
}
