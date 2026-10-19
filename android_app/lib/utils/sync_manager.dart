import '../services/data_sync/sync_runtime.dart';
import './app_logger.dart';

/// 设置里的立即同步进入新的同步会话。
/// 没有绑定会话时明确失败，不恢复旧的整表清空。
class SyncManager {
  static String lastMessage = '同步协议尚未绑定数据库会话，已拒绝整表覆盖';

  static Future<bool> performSync({bool forceSync = false}) async {
    final result = await SyncRuntime.instance.synchronize();
    lastMessage = result.message;
    AppLogger.info('SyncManager: ${result.message}');
    return result.ok;
  }

  static Future<bool> forceSync() async {
    return performSync(forceSync: true);
  }
}
