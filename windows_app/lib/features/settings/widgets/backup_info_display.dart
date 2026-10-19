import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/data_sync/database_targets.dart';

class BackupInfoDisplay extends StatelessWidget {
  const BackupInfoDisplay({super.key});
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final selected = settings.backupTargetV2 ?? (settings.dataSourceType == 'mysql'
        ? BackupTarget.mysqlPrimary : BackupTarget.sqliteStandalone);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<BackupTarget>(key: ValueKey(settings.backupTargetV2),
        initialValue: selected, isExpanded: true,
        decoration: const InputDecoration(labelText: '备份对象（不改变业务数据源）'),
        items: [for (final target in BackupTarget.values)
          DropdownMenuItem(value: target, child: Text(target.label, overflow: TextOverflow.ellipsis))],
        onChanged: (target) async {
          if (target != null) await settings.confirmBackupTarget(target);
        }),
      const SizedBox(height: 12),
      if (settings.backupTargetV2 == null) ...[
        const Text('原备份目录、间隔和日志已保留。请先确认备份对象，确认前不会启动新版自动备份。'),
        Align(alignment: Alignment.centerLeft, child: FilledButton(
          onPressed: () => settings.confirmBackupTarget(selected),
          child: const Text('确认使用上方备份对象'))),
      ],
      FutureBuilder<DatabaseTargetInfo>(
        future: DatabaseTargets.resolve(selected, standalonePath: settings.sqliteDbPath),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('配置不可读，请先修正数据源设置');
          final info = snapshot.data;
          if (info == null) return const Text('正在读取目标信息…');
          final last = settings.backupLastSuccessV2[info.identity];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText(info.location), Text(info.unavailable ?? '已配置；实际连接及权限在执行时验证'),
            Text('格式：${selected.format}'),
            Text('此对象最近成功：${last?.toLocal().toString() ?? '尚无记录'}'),
            if (selected == BackupTarget.mysqlPrimary) const Text('主库连不上时会明确失败，不会悄悄改备本地文件。'),
            const Text('双目录保存同一次快照。自动备份仅在应用运行且登录后执行，关闭期间的到期任务下次运行补做。'),
          ]);
        }),
      const SizedBox(height: 16),
      if (selected == BackupTarget.sqliteStandalone && settings.dataSourceType == 'mysql')
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          icon: const Icon(Icons.folder_open), label: const Text('选择要备份的独立 SQLite 文件（不切换业务源）'),
          onPressed: () async {
            try {
              final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
                  allowedExtensions: ['db','sqlite','sqlite3']);
              final file = picked?.files.single.path;
              if (file == null) return;
              await DatabaseTargets.selectStandaloneFile(file);
              await settings.confirmBackupTarget(BackupTarget.sqliteStandalone);
            } catch (_) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('无法选择此文件，请确认它是已有的独立业务 SQLite，而不是 MySQL 专属副本。')));
            }
          })),
    ]);
  }
}
