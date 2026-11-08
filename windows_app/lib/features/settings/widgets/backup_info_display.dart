import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

import '../../../services/data_sync/database_targets.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../../../widgets/success_toast.dart';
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
      builder: (context) => ThemedDialogShell(
        width: 600,
        header: ThemedDialogHeader(
          icon: _icon(selected),
          title: '备份对象详情',
          subtitle: selected.label,
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DataSettingsCard(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text('数据位置',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                        color: context.colors.onSurface,
                                        fontWeight: FontWeight.w600))),
                        IconButton(
                          tooltip: '复制数据位置',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          onPressed: targetInfo.location.isEmpty
                              ? null
                              : () async {
                                  await Clipboard.setData(
                                      ClipboardData(text: targetInfo.location));
                                  if (context.mounted) {
                                    AppToastManager.showInfo(context,
                                        message: '数据位置已复制');
                                  }
                                },
                        ),
                      ]),
                      SelectableText(
                          targetInfo.location.isEmpty
                              ? '尚未配置'
                              : targetInfo.location,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  height: 1.6,
                                  color: context.tokens.textMuted)),
                    ],
                  )),
                  const SizedBox(height: 12),
                  ThemedDialogSection(
                    icon: Icons.description_outlined,
                    title: '备份格式',
                    child: Text(selected.format,
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                  const SizedBox(height: 12),
                  DataSettingsNote(
                    targetInfo.unavailable ?? '已配置；实际连接及权限在执行时验证。',
                    warning: !targetInfo.available,
                  ),
                  const SizedBox(height: 16),
                  const DataSettingsNote('双目录保存同一次快照，切换备份对象不改变日常业务数据源。'),
                  if (selected == BackupTarget.mysqlPrimary) ...[
                    const SizedBox(height: 12),
                    const DataSettingsNote('主库连接失败时会报告失败，不会改备本地文件。'),
                  ],
                ]),
          ),
        ),
        footer: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('知道了'),
            ),
          ),
        ),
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
