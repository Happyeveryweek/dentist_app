import 'package:flutter/material.dart';
import '../../../services/data_sync/database_targets.dart';

class DataSourceSelectionDialog extends StatelessWidget {
  const DataSourceSelectionDialog({super.key, this.standalonePath = ''});
  final String standalonePath;
  Future<List<DatabaseTargetInfo>> _targets() async => Future.wait([
    for (final target in BackupTarget.values)
      DatabaseTargets.resolve(target, standalonePath: standalonePath)
  ]);
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('选择数据库结构检测目标'),
    content: SizedBox(width: 620, child: FutureBuilder<List<DatabaseTargetInfo>>(
      future: _targets(), builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('无法读取已保存配置，请先修正数据源配置。');
        final targets = snapshot.data;
        if (targets == null) return const LinearProgressIndicator();
        return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('检测只读，不切换日常数据源。修复需要另外预览并确认。'),
          for (final info in targets) Card(child: ListTile(
            isThreeLine: true,
            title: Text(info.target.label),
            subtitle: Text('${info.location}\n${info.unavailable ?? '可进行只读检测'}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: info.available ? () => Navigator.pop(context, info) : null))
        ]));
      })),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消'))]);
}
