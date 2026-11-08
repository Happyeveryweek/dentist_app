import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../providers/settings_provider.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../services/data_sync/target_restore_panel.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/success_toast.dart';
import 'auto_backup_settings.dart';
import 'backup_info_display.dart';
import 'backup_path_inputs.dart';
import 'data_settings_widgets.dart';
import 'settings_section_header.dart';

class BackupSettingsPanel extends StatefulWidget {
  const BackupSettingsPanel({
    super.key,
    required this.backupPathController,
    required this.backupPath2Controller,
    required this.onSelectDirectory,
    required this.onBackup,
    required this.onOpenLogs,
    required this.isBackingUp,
  });
  final TextEditingController backupPathController;
  final TextEditingController backupPath2Controller;
  final Future<String?> Function(bool) onSelectDirectory;
  final VoidCallback onBackup;
  final VoidCallback onOpenLogs;
  final bool isBackingUp;

  @override
  State<BackupSettingsPanel> createState() => _BackupSettingsPanelState();
}

class _BackupSettingsPanelState extends State<BackupSettingsPanel> {
  BackupTarget? _resolvedTarget;
  String? _resolvedPath;
  Future<DatabaseTargetInfo>? _targetFuture;
  bool _selecting = false;

  Future<void> _selectTarget(BackupTarget target) async {
    if (_selecting || widget.isBackingUp) return;
    setState(() => _selecting = true);
    try {
      await context.read<SettingsProvider>().confirmBackupTarget(target);
    } catch (_) {
      if (mounted) AppToastManager.showError(context, message: '备份对象未保存，请重试。');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _chooseStandalone() async {
    if (_selecting || widget.isBackingUp) return;
    setState(() => _selecting = true);
    try {
      final settings = context.read<SettingsProvider>();
      final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['db', 'sqlite', 'sqlite3']);
      final file = picked?.files.single.path;
      if (file == null) return;
      await DatabaseTargets.selectStandaloneFile(file);
      await settings.confirmBackupTarget(BackupTarget.sqliteStandalone);
      _targetFuture = null;
    } catch (_) {
      if (mounted) {
        AppToastManager.showError(context,
            message: '无法选择此文件，请确认它是已有的独立 SQLite，而不是 MySQL 专属副本。');
      }
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Widget _destinations(SettingsProvider settings, DatabaseTargetInfo? info) {
    final last =
        info == null ? null : settings.backupLastSuccessV2[info.identity];
    final ready = !_selecting &&
        !widget.isBackingUp &&
        settings.backupTargetV2 != null &&
        info?.available == true;
    return DataSettingsCard(
      key: const ValueKey('settings-backup-destinations'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const DataSettingsHeading(
            title: '备份保存位置', subtitle: '同一份快照，可同时保存到两个目录。'),
        const SizedBox(height: 12),
        BackupPathInputs(
          backupPathController: widget.backupPathController,
          backupPath2Controller: widget.backupPath2Controller,
          onSelectDirectory: widget.onSelectDirectory,
          enabled: !_selecting && !widget.isBackingUp,
        ),
        const Divider(height: 24),
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 16,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('此对象最近成功备份',
                    style: TextStyle(
                        fontSize: 12, color: context.tokens.textMuted)),
                const SizedBox(height: 5),
                Text(
                    last == null
                        ? '暂无记录'
                        : DateFormat('yyyy-MM-dd HH:mm').format(last.toLocal()),
                    key: const ValueKey('backup-last-success'),
                    style: const TextStyle(fontSize: 14)),
              ]),
              FilledButton.icon(
                onPressed: ready ? widget.onBackup : null,
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(widget.isBackingUp ? '正在备份…' : '立即备份'),
              ),
            ]),
        if (widget.isBackingUp) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
        ],
      ]),
    );
  }

  Widget _logs() => DataSettingsCard(
        child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onOpenLogs,
              mouseCursor: SystemMouseCursors.click,
              borderRadius:
                  BorderRadius.circular(context.tokens.smallBorderRadius),
              child: const DataSettingsHeading(
                  title: '备份日志',
                  subtitle: '查看备份结果与失败原因。',
                  icon: Icons.history,
                  trailing: Icon(Icons.chevron_right, size: 18)),
            )),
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
      key: ValueKey(_targetFuture),
      future: _targetFuture,
      builder: (context, snapshot) {
        final info = snapshot.data;
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSectionHeader(
                  title: '备份与恢复',
                  icon: Icons.cloud_upload_outlined,
                  color: context.tokens.secondaryAccent),
              BackupInfoDisplay(
                selected: selected,
                info: info,
                confirmed: settings.backupTargetV2 != null,
                enabled: !_selecting && !widget.isBackingUp,
                loading: snapshot.connectionState != ConnectionState.done,
                hasError: snapshot.hasError,
                businessSource: settings.dataSourceType == 'mysql'
                    ? 'MySQL 主库'
                    : '独立 SQLite',
                onSelect: _selectTarget,
                onChooseFile: selected == BackupTarget.sqliteStandalone &&
                        settings.dataSourceType == 'mysql'
                    ? _chooseStandalone
                    : null,
              ),
              const SizedBox(height: DataSettingsMetrics.gap),
              LayoutBuilder(builder: (context, constraints) {
                final left = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _destinations(settings, info),
                      const SizedBox(height: 16),
                      AutoBackupSettings(
                          enabled: !_selecting && !widget.isBackingUp),
                    ]);
                final right = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const TargetRestorePanel(),
                      const SizedBox(height: 16),
                      _logs(),
                    ]);
                if (constraints.maxWidth < DataSettingsMetrics.desktopWidth) {
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        left,
                        const SizedBox(height: DataSettingsMetrics.sectionGap),
                        right,
                      ]);
                }
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: DataSettingsMetrics.sectionGap),
                      Expanded(child: right),
                    ]);
              }),
              const SizedBox(height: 18),
              const DataSettingsNote('恢复前先核对对象与影响范围，确认后才执行。'),
            ]);
      },
    );
  }
}
