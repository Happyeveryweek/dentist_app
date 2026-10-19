import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';
import '../../providers/settings_provider.dart';
import '../../providers/database_provider.dart';
import 'database_targets.dart';
import 'patient_sync_session.dart';
import 'primary_archive_panel.dart';
import 'replica_backup_panel.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'target_backup_service.dart';

class TargetRestorePanel extends StatefulWidget {
  const TargetRestorePanel({super.key});
  @override
  State<TargetRestorePanel> createState() => _TargetRestorePanelState();
}
class _TargetRestorePanelState extends State<TargetRestorePanel> {
  bool _busy = false;
  bool _restart = false;
  String _message = '';
  Future<void> _standalone() async {
    setState(() => _busy = true);
    try {
      final settings = context.read<SettingsProvider>();
      final target = await DatabaseTargets.resolve(BackupTarget.sqliteStandalone, standalonePath: settings.sqliteDbPath);
      if (!target.available) throw StateError(target.unavailable ?? '目标不可用');
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
          allowedExtensions: ['sqlite', 'sqlite3', 'db']);
      final source = picked?.files.single.path;
      if (source == null) return;
      if (await File('$source.manifest.json').exists()) throw StateError('该文件有归档 manifest，请使用其对应的主库或专属副本恢复入口');
      // Inspect contents, not just extension or current business mode.
      final sourceDb = await openDatabase(source, readOnly: true, singleInstance: false);
      try {
        if ((await sourceDb.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'app_local_%'")).isNotEmpty) throw StateError('这是 MySQL 专属副本，禁止覆盖独立 SQLite');
        final tables = await sourceDb.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name IN ('users','patients')");
        if (tables.length != 2) throw StateError('备份缺少患者或用户表，拒绝恢复');
      } finally { await sourceDb.close(); }
      final protection = '${target.location}.before_restore_${newSyncHexId()}.sqlite';
      if (!mounted) return;
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('确认恢复独立 SQLite'),
        content: SelectableText('来源：$source\n将替换：${target.location}\n先生成一致性保护副本：$protection\n不修改 MySQL 或其专属副本。恢复后必须完整重启。'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认此恢复计划'))]));
      if (confirmed != true) return;
      final prepared = '${target.location}.restore_${newSyncHexId()}.sqlite';
      await TargetBackupService.snapshotStandalone(source, prepared);
      final preserved = '${target.location}.original_${newSyncHexId()}';
      if (settings.dataSourceType == 'sqlite') {
        if (!mounted) return;
        await context.read<DatabaseProvider>().closeDatabase();
        _restart = true;
        SyncRuntime.instance.configurationRequiresRestart = true;
        SyncRuntime.instance.notifyStatusChanged();
      }
      await TargetBackupService.snapshotStandalone(target.location, protection);
      await TargetBackupService.prepareClosedFileForReplacement(target.location);
      await File(target.location).rename(preserved);
      try { await File(prepared).rename(target.location); }
      catch (_) {
        if (!await File(target.location).exists()) await File(preserved).rename(target.location);
        rethrow;
      }
      _message = '恢复完成，请完整重启。保护副本：$protection；原文件：$preserved';
    } catch (error) { _message = '恢复未完成：$error'; }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final target = context.watch<SettingsProvider>().backupTargetV2;
    final session = SyncRuntime.instance.session;
    if (target == null) return const SizedBox.shrink();
    if (target == BackupTarget.mysqlPrimary || target == BackupTarget.mysqlReplica) {
      if (session is! PatientSyncSession) return const Text('主库／专属副本恢复需要登录当前 MySQL 会话；不会调用旧 SQL 覆盖入口。');
      return target == BackupTarget.mysqlPrimary
          ? PrimaryArchivePanel(session: session) : ReplicaBackupPanel(session: session);
    }
    return PopScope(canPop: !_restart, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_busy) const LinearProgressIndicator(),
      OutlinedButton(onPressed: _busy || _restart ? null : _standalone, child: const Text('预检并恢复独立 SQLite')),
      if (_message.isNotEmpty) SelectableText(_message),
    ]));
  }
}
