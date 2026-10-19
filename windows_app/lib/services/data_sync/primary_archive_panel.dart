import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'patient_sync_session.dart';
import 'primary_archive_service.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';

class PrimaryArchivePanel extends StatefulWidget {
  const PrimaryArchivePanel(
      {super.key, required this.session});
  final PatientSyncSession session;
  @override
  State<PrimaryArchivePanel> createState() => _PrimaryArchivePanelState();
}

class _PrimaryArchivePanelState extends State<PrimaryArchivePanel> {
  bool _busy = false;
  String _report = '完整主库逻辑备份包含全部业务与协议表、BLOB。恢复只写新建空隔离库，不切换当前主库。';
  Future<SyncMysqlTarget> _source() => SyncSessionFactory.configuredMysqlTarget();

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _report = error is SyncProtocolException
          ? error.message
          : '未完成，请检查文件、权限或隔离库连接；当前主库未切换';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restore() => _run(() async {
        final picked = await FilePicker.platform
            .pickFiles(type: FileType.custom, allowedExtensions: ['json']);
        final file = picked?.files.single.path;
        if (file == null) return;
        final service =
            PrimaryArchiveService(actorUserId: widget.session.actorUserId);
        final archive = await service.inspect(file);
        if (!widget.session.authenticatedForMaintenance) {
          throw SyncProtocolException('permission_denied', '请先登录');
        }
        final source = await _source();
        if (!mounted) return;
        final target = TextEditingController();
        final confirmation = TextEditingController();
        final approved = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('准备隔离恢复计划'),
                    content: SizedBox(
                        width: 560,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              Text(
                                  '来源：${archive['source_database']}\nUUID：${archive['database_uuid']}\n'
                                  '使用当前连接的服务器和凭据。目标库必须已经创建、完全为空，且命名为 *_restore_*。'
                                  '将创建表和写入数据；失败时保留隔离现场，不清理。核对完成后生成新 UUID，业务 ID 保留，当前应用不切库。'),
                              TextField(
                                  controller: target,
                                  decoration: const InputDecoration(
                                      labelText: '空隔离数据库名')),
                              TextField(
                                  controller: confirmation,
                                  decoration: const InputDecoration(
                                      labelText: '逐字输入 RESTORE 后加空格及目标库名')),
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('确认执行此隔离恢复计划'))
                    ]));
        final database = target.text.trim();
        final typed = confirmation.text;
        Future<void>.delayed(const Duration(milliseconds: 400), () {
          target.dispose();
          confirmation.dispose();
        });
        if (approved != true) return;
        final result = await service.restoreToEmptyIsolatedDatabase(
            filePath: file,
            target: SyncMysqlTarget(
                host: source.host,
                port: source.port,
                database: database,
                user: source.user,
                password: source.password),
            activeSource: source,
            typedConfirmation: typed);
        _report = const JsonEncoder.withIndent('  ').convert(result);
      });
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Divider(),
        const Text('主库归档的隔离恢复'),
        Text(_report),
        if (_busy) const LinearProgressIndicator(),
        Wrap(spacing: 8, children: [
          TextButton(
              onPressed: _busy ? null : _restore,
              child: const Text('预检并恢复到空隔离库'))
        ]),
      ]);
}
