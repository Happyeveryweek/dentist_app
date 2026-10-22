import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../features/settings/widgets/backup_restore_card.dart';
import 'patient_sync_session.dart';
import 'replica_backup_service.dart';

class ReplicaBackupPanel extends StatefulWidget {
  const ReplicaBackupPanel({super.key, required this.session});
  final PatientSyncSession session;
  @override
  State<ReplicaBackupPanel> createState() => _ReplicaBackupPanelState();
}

class _ReplicaBackupPanelState extends State<ReplicaBackupPanel> {
  bool _busy = false;
  bool _restart = false;
  String _message = '';
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _message = '未完成：$error';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restore() => _run(() async {
        final result = await FilePicker.platform
            .pickFiles(type: FileType.custom, allowedExtensions: ['sqlite']);
        final file = result?.files.single.path;
        if (file == null) return;
        final service = ReplicaBackupService();
        final manifest = await service.inspect(widget.session, file);
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('确认完整副本恢复'),
                    content: Text(
                        '数据库：${manifest['database_uuid']}\n设备：${manifest['device_id']}\n'
                        '当前副本会先生成完整备份，再恢复选定文件。当前有待处理任务或恢复草稿时拒绝覆盖。恢复后必须重启。'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('确认这个恢复计划'))
                    ]));
        if (confirmed != true) return;
        final previous =
            await service.restore(widget.session, file, confirmed: true);
        _restart = true;
        _message = '副本已恢复，请关闭并重启应用。恢复前完整备份：$previous';
      });
  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_restart,
      child: BackupRestoreCard(
        title: '恢复本机专属副本',
        limit: '仅限同一数据库、同一设备',
        rules: '完整副本包含待回传任务、图片、编辑基准和恢复草稿。'
            '恢复前校验身份及待处理任务，先保护当前副本，再确认替换范围。恢复后必须完整重启。',
        onRestore: _busy || _restart ? null : _restore,
        busy: _busy,
        message: _message,
      ));
}
