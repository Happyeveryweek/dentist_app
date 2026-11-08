import 'package:flutter/material.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';
import 'data_settings_widgets.dart';

class DataSourceSelectionDialog extends StatelessWidget {
  const DataSourceSelectionDialog({super.key, this.standalonePath = ''});
  final String standalonePath;
  Future<List<DatabaseTargetInfo>> _targets() async => Future.wait([
        for (final target in BackupTarget.values)
          DatabaseTargets.resolve(target, standalonePath: standalonePath)
      ]);

  @override
  Widget build(BuildContext context) => ThemedDialogShell(
        width: 640,
        maxHeight: 680,
        header: const ThemedDialogHeader(
          icon: Icons.fact_check_outlined,
          title: '数据库结构检测',
          subtitle: '选择需要检测的数据对象',
          badge: '只读',
        ),
        body: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: FutureBuilder<List<DatabaseTargetInfo>>(
            future: _targets(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const DataSettingsNote(
                  '无法读取已保存配置，请先修正数据源配置。',
                  warning: true,
                );
              }
              final targets = snapshot.data;
              if (targets == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在读取检测目标…'),
                  ]),
                );
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const DataSettingsNote(
                      '检测只读，不切换日常数据源。修复需要另外预览并确认。',
                    ),
                    const SizedBox(height: 12),
                    for (var index = 0; index < targets.length; index++) ...[
                      if (index != 0) const SizedBox(height: 10),
                      _targetCard(context, targets[index]),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        footer: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
          ),
        ),
      );

  Widget _targetCard(BuildContext context, DatabaseTargetInfo info) {
    final tokens = context.tokens;
    final radius = BorderRadius.circular(tokens.smallBorderRadius);
    final accent = info.available ? tokens.primaryAccent : tokens.textMuted;
    final icon = switch (info.target) {
      BackupTarget.mysqlPrimary => Icons.storage_outlined,
      BackupTarget.mysqlReplica => Icons.shield_outlined,
      BackupTarget.sqliteStandalone => Icons.insert_drive_file_outlined,
    };
    return Material(
      color: tokens.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: info.available ? () => Navigator.pop(context, info) : null,
            mouseCursor: info.available
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .09),
                      borderRadius: radius,
                    ),
                    child: Icon(icon, size: 20, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(info.target.label,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: context.colors.onSurface)),
                        const SizedBox(height: 5),
                        Tooltip(
                          message:
                              info.location.isEmpty ? '尚未配置' : info.location,
                          child: Text(
                            info.location.isEmpty ? '尚未配置' : info.location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: tokens.textMuted),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(info.unavailable ?? '可进行只读检测',
                            style: TextStyle(
                                fontSize: 11,
                                color: info.available
                                    ? tokens.textMuted
                                    : tokens.warning)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                      info.available
                          ? Icons.chevron_right_rounded
                          : Icons.lock_outline_rounded,
                      size: 20,
                      color: accent),
                ],
              ),
            ),
          ),
          if (info.location.isNotEmpty)
            ExpansionTile(
              title: Text('完整位置',
                  style: TextStyle(fontSize: 11, color: tokens.textMuted)),
              dense: true,
              visualDensity: VisualDensity.compact,
              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(info.location,
                      style: TextStyle(
                          fontSize: 12, height: 1.5, color: tokens.textMuted)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
