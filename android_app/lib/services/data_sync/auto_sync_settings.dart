import 'package:shared_preferences/shared_preferences.dart';

import 'sync_runtime.dart';

/// 在线自动增量同步的周期（按 app_sync_row_state 游标拉增量，含删除）。
enum AutoSyncInterval {
  seconds30(30, '30秒'),
  minute1(60, '1分钟'),
  minutes5(300, '5分钟'),
  off(0, '关闭');

  const AutoSyncInterval(this.seconds, this.label);

  final int seconds;
  final String label;

  static AutoSyncInterval fromSeconds(int? value) => AutoSyncInterval.values
      .firstWhere((v) => v.seconds == value, orElse: () => AutoSyncSettings.defaultInterval);
}

/// 自动同步周期的读写入口（设置页 UI 尚未接入，供后续调用）。
/// 两端共用；Windows 为准。
class AutoSyncSettings {
  AutoSyncSettings._();

  static const prefsKey = 'auto_sync_interval_seconds';
  static const defaultInterval = AutoSyncInterval.minute1;

  static Future<AutoSyncInterval> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AutoSyncInterval.fromSeconds(prefs.getInt(prefsKey));
    } catch (_) {
      return defaultInterval;
    }
  }

  /// 保存并立即生效。
  static Future<void> save(AutoSyncInterval value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(prefsKey, value.seconds);
    apply(value);
  }

  static void apply(AutoSyncInterval value) {
    if (value == AutoSyncInterval.off) {
      SyncRuntime.instance.stopAutoSync();
    } else {
      SyncRuntime.instance.startAutoSync(Duration(seconds: value.seconds));
    }
  }

  /// 应用启动时调用：读取已保存的周期（默认 1 分钟）并启动。
  static Future<void> loadAndApply() async => apply(await load());
}