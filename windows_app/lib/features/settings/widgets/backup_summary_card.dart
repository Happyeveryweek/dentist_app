import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../providers/settings_provider.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../theme/theme_context_extensions.dart';
import 'data_settings_widgets.dart';
import 'settings_status_chips.dart';

/// 设置页备份摘要卡：展示当前对象与最近备份，完整设置在抽屉中打开。
class BackupSummaryCard extends StatefulWidget {
  const BackupSummaryCard({
    super.key,
    required this.onBackup,
    required this.onRestore,
    required this.onOpenLogs,
    required this.onOpenDetails,
    required this.isBackingUp,
  });
  final VoidCallback onBackup;
  final VoidCallback onRestore;
  final VoidCallback onOpenLogs;
  final VoidCallback onOpenDetails;
  final bool isBackingUp;

  @override
  State<BackupSummaryCard> createState() => _BackupSummaryCardState();
}

class _BackupSummaryCardState extends State<BackupSummaryCard> {
  static const _compact = ButtonStyle(
    visualDensity: VisualDensity.compact,
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13)),
  );
  BackupTarget? _resolvedTarget;
  String? _resolvedPath;
  Future<DatabaseTargetInfo>? _targetFuture;

  Widget _tile(String label, String value, String detail, {Key? valueKey}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: context.tokens.mutedBackground,
          borderRadius: BorderRadius.circular(context.tokens.smallBorderRadius),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: TextStyle(fontSize: 11, color: context.tokens.textMuted)),
          const SizedBox(height: 3),
          Text(value,
              key: valueKey,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: context.tokens.textMuted)),
        ]),
      );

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
    return FutureBuilder<DatabaseTargetInfo>(
      future: _targetFuture,
      builder: (context, snapshot) {
        final info = snapshot.data;
        final last =
            info == null ? null : settings.backupLastSuccessV2[info.identity];
        final confirmed = settings.backupTargetV2 != null;
        final ready =
            !widget.isBackingUp && confirmed && info?.available == true;
        final paths = [
          settings.backupPath,
          settings.backupPath2,
        ].where((value) => value.isNotEmpty).join(' · ');
        return DataSettingsCard(
          key: const ValueKey('settings-backup-summary'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DataSettingsHeading(
                title: '备份与恢复',
                icon: Icons.cloud_upload_outlined,
                trailing: SettingsStatusChip(
                    key: const ValueKey('settings-auto-backup-chip'),
                    settings.autoBackup
                        ? '自动备份 · ${settings.backupInterval == 1 ? '每天' : '每 ${settings.backupInterval} 天'}'
                        : '自动备份 · 已关闭',
                    color: settings.autoBackup
                        ? context.tokens.success
                        : context.tokens.iconMuted)),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: _tile('备份对象', confirmed ? selected.label : '尚未确认',
                      settings.autoBackup ? '自动备份已开启' : '自动备份已关闭')),
              const SizedBox(width: 10),
              Expanded(
                  child: _tile(
                      '最近成功',
                      last == null
                          ? '暂无记录'
                          : DateFormat('yyyy-MM-dd HH:mm')
                              .format(last.toLocal()),
                      paths.isEmpty ? '未设置备份目录' : paths,
                      valueKey: const ValueKey('backup-summary-last'))),
            ]),
            if (widget.isBackingUp) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, constraints) {
              final actions = [
                FilledButton.icon(
                  onPressed: ready ? widget.onBackup : null,
                  style: _compact,
                  icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                  label: Text(widget.isBackingUp ? '正在备份…' : '立即备份'),
                ),
                OutlinedButton(
                  onPressed: widget.onRestore,
                  style: _compact,
                  child: const Text('从备份恢复'),
                ),
                OutlinedButton(
                  onPressed: widget.onOpenLogs,
                  style: _compact,
                  child: const Text('备份日志'),
                ),
              ];
              final more = TextButton.icon(
                key: const ValueKey('settings-backup-more'),
                onPressed: widget.onOpenDetails,
                style: _compact,
                icon: const Icon(Icons.chevron_right, size: 16),
                iconAlignment: IconAlignment.end,
                label: const Text('更多设置'),
              );
              final buttons =
                  Wrap(spacing: 8, runSpacing: 8, children: actions);
              if (constraints.maxWidth < 420) {
                return Wrap(
                    spacing: 8, runSpacing: 8, children: [...actions, more]);
              }
              return Row(children: [
                Expanded(child: buttons),
                const SizedBox(width: 8),
                more,
              ]);
            }),
          ]),
        );
      },
    );
  }
}
