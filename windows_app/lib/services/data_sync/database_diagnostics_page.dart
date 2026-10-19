import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../screens/data_source_screen.dart';
import '../../providers/settings_provider.dart';
import '../../features/settings/widgets/data_source_selection_dialog.dart';
import '../../features/settings/services/database_structure_check_service.dart';
import 'database_targets.dart';
import 'structure_result_page.dart';
import 'sync_session_factory.dart';

/// Accessible without a business session; never authenticates or permits data entry.
class DatabaseDiagnosticsPage extends StatelessWidget {
  const DatabaseDiagnosticsPage({super.key});
  Future<void> _inspect(BuildContext context) async {
    final target = await showDialog<DatabaseTargetInfo>(context: context, builder: (_) =>
      DataSourceSelectionDialog(standalonePath: context.read<SettingsProvider>().sqliteDbPath));
    if (target == null) return;
    final result = await DatabaseStructureCheckService().checkDatabaseStructure(target);
    if (!context.mounted) return;
    final report = result.checkResult;
    if (report != null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StructureResultPage(info: target, result: report)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.errorMessage ?? '检测未完成')));
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('数据库诊断')),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720),
      child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(SyncSessionFactory.configurationWarning ?? '会话无法打开，业务录入已暂停。'),
          const SizedBox(height: 20),
          FilledButton(onPressed: () => _inspect(context), child: const Text('数据库结构检测')),
          OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const DataSourceScreen())), child: const Text('数据源配置')),
          const Text('不会自动切换旧库或清空损坏副本。若队列无法读取，禁止覆盖重建，请先保留原文件。修复后完整关闭并重新启动。'),
        ])))));
}
