import 'package:shared_preferences/shared_preferences.dart';

/// 完整快照（首次下载 / 重新下载缓存）的数据预算。
/// 业务数据 + 缩略图 + 原图总量在预算内时下载原图；超出时只下载缩略图，
/// 原图留空（NULL），在全屏查看时按需从主库取回并写回同一列。
enum SnapshotBudget {
  mb100(100, '100M'),
  mb300(300, '300M'),
  mb500(500, '500M'),
  gb1(1024, '1G'),
  gb5(5120, '5G');

  const SnapshotBudget(this.megabytes, this.label);

  final int megabytes;
  final String label;

  int get bytes => megabytes * 1024 * 1024;

  static SnapshotBudget fromMegabytes(int? value) =>
      SnapshotBudget.values.firstWhere((v) => v.megabytes == value,
          orElse: () => SnapshotBudgetSettings.defaultBudget);
}

/// 两端共用；Windows 为准。[currentBytes] 为同步会话读取的当前值（同步读取，
/// 不依赖插件），启动时由 [load] 填充，设置页 [save] 后立即生效。
class SnapshotBudgetSettings {
  SnapshotBudgetSettings._();

  static const prefsKey = 'snapshot_budget_megabytes';
  static const defaultBudget = SnapshotBudget.mb300;

  static SnapshotBudget current = defaultBudget;

  /// 仅测试使用：覆盖预算字节数。
  static int? debugBytesOverride;

  static int get currentBytes => debugBytesOverride ?? current.bytes;

  static Future<SnapshotBudget> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      current = SnapshotBudget.fromMegabytes(prefs.getInt(prefsKey));
    } catch (_) {
      current = defaultBudget;
    }
    return current;
  }

  static Future<void> save(SnapshotBudget value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(prefsKey, value.megabytes);
    current = value;
  }
}
