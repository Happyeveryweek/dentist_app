import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../providers/settings_provider.dart';
import '../../../screens/app_info_screen.dart';
import '../../../theme/theme_context_extensions.dart';
import 'data_settings_widgets.dart';

/// 设置页紧凑版“关于”卡片，操作与 [AboutSection] 一致。
class AboutSummaryCard extends StatelessWidget {
  const AboutSummaryCard({
    super.key,
    required this.onEditAppName,
    required this.onOpenDataStorageLocation,
    required this.onResetAppData,
    required this.getDataStorageLocation,
  });
  final VoidCallback onEditAppName;
  final VoidCallback onOpenDataStorageLocation;
  final VoidCallback onResetAppData;
  final String Function(SettingsProvider) getDataStorageLocation;

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final tokens = context.tokens;
    return DataSettingsCard(
      key: const ValueKey('settings-about-card'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: LayoutBuilder(builder: (context, outer) {
        final body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DataSettingsHeading(
                title: '关于',
                icon: Icons.info_outline,
                trailing: TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (context) => const AppInfoScreen())),
                    child: const Text('v1.0.0 · 详细信息'))),
            const SizedBox(height: 4),
            Text(
                '${settings.appName} · Dr. Dentist Software 牙医软件团队 · © ${DateTime.now().year} 版权所有',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, height: 1.25)),
            const SizedBox(height: 6),
            LayoutBuilder(builder: (context, constraints) {
              final edit = <Widget>[
                OutlinedButton.icon(
                    onPressed: onEditAppName,
                    icon: const Icon(Icons.edit, size: 16),
                    label: const Text('修改名称')),
                Tooltip(
                  message: getDataStorageLocation(settings),
                  child: OutlinedButton.icon(
                      onPressed: onOpenDataStorageLocation,
                      icon: const Icon(Icons.folder_open, size: 16),
                      label: const Text('数据存储位置')),
                ),
              ];
              final reset = OutlinedButton.icon(
                  onPressed: onResetAppData,
                  style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.error,
                      side: BorderSide(
                          color: tokens.error.withValues(alpha: 0.5))),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('重置应用配置'));
              final buttons = Wrap(spacing: 8, runSpacing: 8, children: edit);
              if (constraints.maxWidth < 420) {
                return Wrap(
                    spacing: 8, runSpacing: 8, children: [...edit, reset]);
              }
              return Row(children: [
                Expanded(child: buttons),
                const SizedBox(width: 8),
                reset,
              ]);
            }),
          ],
        );
        if (outer.maxHeight.isFinite) {
          return SingleChildScrollView(
            primary: false,
            child: body,
          );
        }
        return body;
      }),
    );
  }
}
