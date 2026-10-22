import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../providers/settings_provider.dart';
import '../../../widgets/success_toast.dart';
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
  final ValueChanged<bool> onSelectDirectory;
  final bool enabled;

  Future<void> _edit(BuildContext context, bool second) async {
    final controller = second ? backupPath2Controller : backupPathController;
    var edited = controller.text;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('更改备份目录 ${second ? 2 : 1}'),
        content: SizedBox(
          width: 480,
          child: TextFormField(
            initialValue: edited,
            autofocus: true,
            onChanged: (value) => edited = value,
            decoration: const InputDecoration(
                labelText: '目录路径', hintText: '可手动输入或浏览选择'),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消')),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              onSelectDirectory(second);
            },
            icon: const Icon(Icons.folder_open, size: 16),
            label: const Text('浏览'),
          ),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, edited.trim()),
              child: const Text('保存目录')),
        ],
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
