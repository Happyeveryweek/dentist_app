import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../providers/settings_provider.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/sync_runtime.dart';
import '../../../theme/theme_context_extensions.dart';

/// 当前业务数据源的简短状态，例如“MySQL 主库 · 已连接”。
String settingsConnectionStatus(SettingsProvider settings) {
  if (settings.dataSourceType != 'mysql') return '独立 SQLite · 本地';
  final session = SyncRuntime.instance.session;
  if (session is! PatientSyncSession) return 'MySQL 主库 · 未连接';
  if (session.blockedMessage != null) return 'MySQL 主库 · 同步受阻';
  if (session.offline) return 'MySQL 主库 · 离线副本';
  return 'MySQL 主库 · 已连接';
}

/// 语义色状态标签：颜色由调用方从主题 token 中选择。
class SettingsStatusChip extends StatelessWidget {
  const SettingsStatusChip(this.text, {super.key, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w500, color: color)),
      );
}

/// 设置页标题栏右侧的状态标签：连接、备份对象、上次备份。
class SettingsStatusChips extends StatefulWidget {
  const SettingsStatusChips({super.key});

  @override
  State<SettingsStatusChips> createState() => _SettingsStatusChipsState();
}

class _SettingsStatusChipsState extends State<SettingsStatusChips> {
  BackupTarget? _resolvedTarget;
  String? _resolvedPath;
  Future<DatabaseTargetInfo>? _targetFuture;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final selected = settings.backupTargetV2 ??
        (settings.dataSourceType == 'mysql'
            ? BackupTarget.mysqlPrimary
            : BackupTarget.sqliteStandalone);
    if (_targetFuture == null ||
        _resolvedTarget != selected ||
        _resolvedPath != settings.sqliteDbPath) {
      _resolvedTarget = selected;
      _resolvedPath = settings.sqliteDbPath;
      _targetFuture = DatabaseTargets.resolve(selected,
          standalonePath: settings.sqliteDbPath);
    }
    final connection = settingsConnectionStatus(settings);
    return FutureBuilder<DatabaseTargetInfo>(
      future: _targetFuture,
      builder: (context, snapshot) {
        final info = snapshot.data;
        final last =
            info == null ? null : settings.backupLastSuccessV2[info.identity];
        return Wrap(
          key: const ValueKey('settings-status-chips'),
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.end,
          children: [
            SettingsStatusChip(connection,
                key: const ValueKey('settings-connection-chip'),
                color: connection.endsWith('已连接') || connection.endsWith('本地')
                    ? context.tokens.success
                    : connection.endsWith('离线副本')
                        ? context.tokens.warning
                        : context.tokens.error),
            SettingsStatusChip(
                settings.backupTargetV2 == null
                    ? '备份对象：尚未确认'
                    : '备份对象：${selected.label}',
                color: settings.backupTargetV2 == null
                    ? context.tokens.iconMuted
                    : context.tokens.primaryAccent),
            SettingsStatusChip(
                last == null
                    ? '上次备份：暂无'
                    : '上次备份 ${DateFormat('yyyy-MM-dd HH:mm').format(last.toLocal())}',
                key: const ValueKey('settings-last-backup-chip'),
                color: last == null
                    ? context.tokens.iconMuted
                    : context.tokens.warning),
          ],
        );
      },
    );
  }
}
