import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../providers/settings_provider.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';
import 'data_settings_widgets.dart';

class BackupPathInputs extends StatelessWidget {
  const BackupPathInputs({
    super.key,
    required this.backupPathController,
    required this.backupPath2Controller,
    required this.onSelectDirectory,
    this.enabled = true,
  });
  final TextEditingController backupPathController;
  final TextEditingController backupPath2Controller;
  final Future<String?> Function(bool) onSelectDirectory;
  final bool enabled;

  Future<void> _edit(BuildContext context, bool second) async {
    final controller = second ? backupPath2Controller : backupPathController;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _BackupDirectoryDialog(
        initialPath: controller.text,
        second: second,
        onBrowse: () => onSelectDirectory(second),
      ),
    );
    if (result == null || !context.mounted) return;
    try {
      final settings = context.read<SettingsProvider>();
      if (second) {
        await settings.setBackupPath2(result);
      } else {
        await settings.setBackupPath(result);
      }
      controller.text = result;
    } catch (_) {
      if (context.mounted) {
        AppToastManager.showError(context, message: '目录未保存，请重试。');
      }
    }
  }

  Widget _directory(BuildContext context, bool second, String location) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.tokens.mutedBackground,
              borderRadius:
                  BorderRadius.circular(context.tokens.smallBorderRadius),
            ),
            child: Icon(Icons.folder_outlined,
                size: 20, color: context.tokens.primaryAccent),
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('目录 ${second ? 2 : 1}',
                          style: const TextStyle(fontSize: 13)),
                      DataSettingsBadge(second ? '额外副本' : '主要位置'),
                    ]),
                const SizedBox(height: 6),
                Tooltip(
                  message: location.isEmpty ? '未设置' : location,
                  child: Text(location.isEmpty ? '未设置' : location,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: context.tokens.textMuted)),
                ),
              ])),
          const SizedBox(width: 10),
          OutlinedButton(
            key: ValueKey('edit-backup-directory-${second ? 2 : 1}'),
            onPressed: enabled ? () => _edit(context, second) : null,
            child: const Text('更改'),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Column(children: [
      _directory(context, false, settings.backupPath),
      const Divider(),
      _directory(context, true, settings.backupPath2),
    ]);
  }
}

class _BackupDirectoryDialog extends StatefulWidget {
  const _BackupDirectoryDialog({
    required this.initialPath,
    required this.second,
    required this.onBrowse,
  });

  final String initialPath;
  final bool second;
  final Future<String?> Function() onBrowse;

  @override
  State<_BackupDirectoryDialog> createState() => _BackupDirectoryDialogState();
}

class _BackupDirectoryDialogState extends State<_BackupDirectoryDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialPath);
  bool _browsing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    setState(() => _browsing = true);
    try {
      final selected = await widget.onBrowse();
      if (mounted && selected != null) _controller.text = selected;
    } catch (_) {
      if (mounted) AppToastManager.showError(context, message: '目录选择失败，请重试。');
    } finally {
      if (mounted) setState(() => _browsing = false);
    }
  }

  @override
  Widget build(BuildContext context) => ThemedDialogShell(
        width: 560,
        header: ThemedDialogHeader(
          icon: Icons.folder_open_rounded,
          title: '更改备份目录 ${widget.second ? 2 : 1}',
          subtitle: widget.second ? '额外副本保存位置' : '主要备份保存位置',
          closeEnabled: !_browsing,
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _controller,
                autofocus: true,
                enabled: !_browsing,
                style: Theme.of(context).textTheme.bodySmall,
                decoration: InputDecoration(
                  labelText: '目录路径',
                  hintText: '可手动输入或浏览选择',
                  hintStyle: Theme.of(context).textTheme.bodySmall,
                  prefixIcon: const Icon(Icons.folder_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              const DataSettingsNote('选择目录后点击“保存目录”生效；留空可移除此保存位置。'),
            ],
          ),
        ),
        footer: ThemedDialogFooter(
          cancelEnabled: !_browsing,
          primaryEnabled: !_browsing,
          primaryLabel: '保存目录',
          onPrimary: () => Navigator.pop(context, _controller.text.trim()),
          leadingActions: [
            OutlinedButton.icon(
              onPressed: _browsing ? null : _browse,
              icon: _browsing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.folder_open, size: 16),
              label: Text(_browsing ? '选择中…' : '浏览'),
            ),
          ],
        ),
      );
}
