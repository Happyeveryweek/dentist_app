import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

import '../../../services/data_sync/database_targets.dart';
import '../../../theme/theme_context_extensions.dart';
import 'data_settings_widgets.dart';

class BackupInfoDisplay extends StatelessWidget {
  const BackupInfoDisplay({
    super.key,
    required this.selected,
    required this.info,
    required this.confirmed,
    required this.enabled,
    required this.onSelect,
    required this.onChooseFile,
    required this.businessSource,
    this.loading = false,
    this.hasError = false,
  });
  final BackupTarget selected;
  final DatabaseTargetInfo? info;
  final bool confirmed;
  final bool enabled;
  final ValueChanged<BackupTarget> onSelect;
  final VoidCallback? onChooseFile;
  final String businessSource;
  final bool loading;
  final bool hasError;

  String _summary(BackupTarget target) => switch (target) {
        BackupTarget.mysqlPrimary => '备份服务端数据',
        BackupTarget.mysqlReplica => '包含本机未回传数据',
        BackupTarget.sqliteStandalone => '备份指定本地文件',
      };

  IconData _icon(BackupTarget target) => switch (target) {
        BackupTarget.mysqlPrimary => Icons.storage_outlined,
        BackupTarget.mysqlReplica => Icons.shield_outlined,
        BackupTarget.sqliteStandalone => Icons.insert_drive_file_outlined,
      };

  void _showDetails(BuildContext context) {
    final targetInfo = info;
    if (targetInfo == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(children: [
          const Expanded(child: Text('备份对象详情')),
          IconButton(
              tooltip: '关闭',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close)),
        ]),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(selected.label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              const Text('位置'),
              const SizedBox(height: 6),
              SelectableText(
                  targetInfo.location.isEmpty ? '尚未配置' : targetInfo.location),
              const SizedBox(height: 16),
              Text('格式：${selected.format}'),
              const SizedBox(height: 12),
              Text(targetInfo.unavailable ?? '已配置；实际连接及权限在执行时验证。'),
              const SizedBox(height: 16),
              const DataSettingsNote('双目录保存同一次快照，切换备份对象不改变日常业务数据源。'),
              if (selected == BackupTarget.mysqlPrimary) ...[
                const SizedBox(height: 12),
                const DataSettingsNote('主库连接失败时会报告失败，不会改备本地文件。'),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('知道了'))
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DataSettingsCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DataSettingsHeading(
            title: '备份对象',
            subtitle: '单独选择，不影响日常业务数据源。',
            trailing: DataSettingsBadge('当前业务：$businessSource'),
          ),
          const SizedBox(height: 22),
          LayoutBuilder(builder: (context, constraints) {
            final choices = [
              for (final target in BackupTarget.values)
                DataSettingsChoice(
                  key: ValueKey('backup-target-${target.value}'),
                  title: target.label,
                  subtitle: _summary(target),
                  icon: _icon(target),
                  selected: selected == target,
                  onTap: enabled ? () => onSelect(target) : null,
                ),
            ];
            if (constraints.maxWidth < 740) {
              return Column(children: [
                for (var i = 0; i < choices.length; i++) ...[
                  if (i != 0) const SizedBox(height: 10),
                  choices[i],
                ],
              ]);
            }
            return Row(children: [
              for (var i = 0; i < choices.length; i++) ...[
                if (i != 0) const SizedBox(width: 12),
                Expanded(child: choices[i]),
              ],
            ]);
          }),
          if (!confirmed) ...[
            const SizedBox(height: 16),
            const DataSettingsNote('请先确认备份对象。原目录和周期已保留，确认前不会启动新版自动备份。'),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                    onPressed: enabled ? () => onSelect(selected) : null,
                    child: const Text('确认使用此备份对象'))),
          ],
          const Divider(height: 28),
          if (loading) const LinearProgressIndicator(),
          Row(children: [
            Icon(_icon(selected),
                size: 18, color: context.tokens.primaryAccent),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
              info?.location.isNotEmpty == true
                  ? path.basename(info?.location ?? '')
                  : '尚未配置',
              key: const ValueKey('backup-target-file'),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            )),
            TextButton.icon(
              onPressed: info == null ? null : () => _showDetails(context),
              icon: const Icon(Icons.chevron_right, size: 16),
              iconAlignment: IconAlignment.end,
              label: const Text('查看详情'),
            ),
          ]),
          if (hasError || info?.unavailable != null) ...[
            const SizedBox(height: 8),
            DataSettingsNote(
                hasError ? '配置不可读，请先修正数据源设置。' : info?.unavailable ?? '',
                warning: true),
          ],
          if (onChooseFile != null) ...[
            const SizedBox(height: 8),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: enabled ? onChooseFile : null,
                    icon: const Icon(Icons.folder_open, size: 16),
                    label: const Text('选择独立 SQLite 文件'))),
          ],
        ]),
      );
}
