import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../features/settings/services/database_structure_check_service.dart';
import '../../features/settings/widgets/data_settings_widgets.dart';
import '../../features/settings/widgets/data_source_selection_dialog.dart';
import '../../providers/settings_provider.dart';
import '../../screens/data_source_screen.dart';
import '../../theme/theme_context_extensions.dart';
import 'database_targets.dart';
import 'structure_result_page.dart';
import 'sync_session_factory.dart';

/// Shown only when a configured session cannot open (broken profile / structure).
/// Fresh installs without sync_profile_v2.json use [FirstRunDatasourcePage] instead.
class DatabaseDiagnosticsPage extends StatelessWidget {
  const DatabaseDiagnosticsPage({super.key});

  Future<void> _inspect(BuildContext context) async {
    final target = await showDialog<DatabaseTargetInfo>(
      context: context,
      builder: (_) => DataSourceSelectionDialog(
          standalonePath: context.read<SettingsProvider>().sqliteDbPath),
    );
    if (target == null) return;
    final result =
        await DatabaseStructureCheckService().checkDatabaseStructure(target);
    if (!context.mounted) return;
    final report = result.checkResult;
    if (report != null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => StructureResultPage(info: target, result: report)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.errorMessage ?? '检测未完成')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final warning = SyncSessionFactory.configurationWarning ??
        '会话无法打开，业务录入已暂停。';
    return Scaffold(
      backgroundColor: tokens.pageBackground,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: DataSettingsCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: tokens.warningContainer,
                          borderRadius: BorderRadius.circular(
                              tokens.smallBorderRadius),
                        ),
                        child: Icon(Icons.warning_amber_rounded,
                            color: tokens.warning, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('数据库诊断',
                                style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            Text(
                              '$warning 此页仅在配置损坏、结构异常或主库/副本不可用时出现，不是首次安装引导。',
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.55,
                                  color: tokens.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const _Bullet('不会自动切换旧库或清空损坏副本。'),
                  const _Bullet('若队列无法读取，禁止覆盖重建，请先保留原文件。'),
                  const _Bullet('修复后请完整关闭并重新启动。'),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton(
                        onPressed: () => _inspect(context),
                        child: const Text('数据库结构检测'),
                      ),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) => const DataSourceScreen()),
                        ),
                        child: const Text('打开数据源配置'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.mutedBackground,
                      borderRadius:
                          BorderRadius.circular(tokens.smallBorderRadius),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.shield_outlined,
                            size: 16, color: tokens.primaryAccent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '若只是新电脑尚未配置，应进入「首次数据源配置」，而不是本诊断页。',
                            style: TextStyle(
                                fontSize: 11,
                                height: 1.5,
                                color: tokens.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: tokens.primaryAccent,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 13, height: 1.5, color: tokens.textPrimary)),
          ),
        ],
      ),
    );
  }
}
