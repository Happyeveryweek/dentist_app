import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../../providers/database_provider.dart';
import '../../../services/data_sync/sync_session_factory.dart';
import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/toast_manager.dart';
import '../services/local_backup_service.dart';

/// 独立 SQLite 文件位置：v2 配置的独立库优先，否则为当前使用的 SQLite。
Future<String?> resolveStandaloneSqlitePath(DatabaseProvider? provider) async {
  final configured = SyncSessionFactory.standaloneSqlitePath;
  var path = configured;
  if ((path == null || path.isEmpty) &&
      provider != null &&
      provider.dbType == 'sqlite' &&
      provider.dbPath.isNotEmpty) {
    path = provider.dbPath;
  }
  if (path == null || path.isEmpty) return null;
  return p.isAbsolute(path) ? path : p.join(await getDatabasesPath(), path);
}

/// 设置页「备份还原」：只处理本机 SQLite，不连接 MySQL。
class BackupRestoreSection extends StatefulWidget {
  const BackupRestoreSection({super.key, this.service});

  /// 测试可注入；默认按当前会话和数据源解析文件。
  final LocalBackupService? service;

  @override
  State<BackupRestoreSection> createState() => _BackupRestoreSectionState();
}

class _BackupRestoreSectionState extends State<BackupRestoreSection> {
  late final LocalBackupService _service;
  var _target = LocalBackupTarget.replica;
  LocalBackupSettings? _settings;
  List<LocalBackupEntry> _entries = const [];
  String? _source;
  int? _sourceBytes;
  bool _busy = false;
  String _location = '正在读取备份位置';
  String? _locationError;
  final _available = <LocalBackupTarget, bool>{};

  @override
  void initState() {
    super.initState();
    DatabaseProvider? provider;
    try {
      provider = Provider.of<DatabaseProvider>(context, listen: false);
    } catch (_) {}
    _service =
        widget.service ??
        LocalBackupService(
          standalonePath: () => resolveStandaloneSqlitePath(provider),
        );
    _init();
  }

  Future<void> _init() async {
    for (final t in LocalBackupTarget.values) {
      _available[t] = await _service.sourcePath(t) != null;
    }
    if (_available[_target] != true &&
        _available[LocalBackupTarget.standalone] == true) {
      _target = LocalBackupTarget.standalone;
    }
    await _reload();
  }

  Future<void> _reload() async {
    final target = _target;
    final settings = await LocalBackupSettings.load(target);
    List<LocalBackupEntry> entries = const [];
    String location;
    String? locationError;
    try {
      location = await _service.directoryDescription(target);
      entries = await _service.list(target);
    } catch (error) {
      location = settings.directoryLabel ?? '已选文件夹';
      locationError = '$error';
    }
    final source = await _service.sourcePath(target);
    final size = source == null ? null : await File(source).length();
    if (!mounted || target != _target) return;
    setState(() {
      _settings = settings;
      _entries = entries;
      _source = source;
      _sourceBytes = size;
      _location = location;
      _locationError = locationError;
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) SuccessToastManager.showError(context, message: '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _reload();
    }
  }

  Future<void> _backupNow() => _guard(() async {
    final entry = await _service.backup(_target);
    if (mounted) {
      SuccessToastManager.show(
        context,
        message: '备份完成 ${formatBackupSize(entry.sizeBytes)}',
      );
    }
  });

  Future<void> _restore(LocalBackupEntry entry) async {
    final blocker = await _service.restoreBlocker(entry.target);
    if (!mounted) return;
    if (blocker != null) {
      SuccessToastManager.showError(context, message: '不能还原：$blocker');
      return;
    }
    final ok = await ModernDeleteDialogManager.show(
      context,
      title: '还原${entry.target.label}？',
      message:
          '用 ${_time(entry.createdAt)} 的备份替换当前文件。还原前会先自动备份当前文件，可随时再还原回来。还原后需要重启应用。',
      confirmText: '确认还原',
      icon: Icons.settings_backup_restore_rounded,
      accentColor: Colors.orange.shade700,
    );
    if (!ok || !mounted) return;
    DatabaseProvider? provider;
    try {
      provider = Provider.of<DatabaseProvider>(context, listen: false);
    } catch (_) {}
    await _guard(() async {
      final message = await _service.restore(
        entry,
        closeStandalone:
            provider == null || provider.dbType != 'sqlite'
                ? null
                : provider.closeDatabase,
      );
      if (mounted) SuccessToastManager.show(context, message: message);
    });
  }

  Future<void> _delete(LocalBackupEntry entry) async {
    final ok = await ModernDeleteDialogManager.show(
      context,
      title: '删除这份备份？',
      message:
          '${_time(entry.createdAt)} · ${formatBackupSize(entry.sizeBytes)}，删除后不可恢复。',
    );
    if (!ok) return;
    await _guard(() async {
      await _service.delete(entry);
      if (mounted) SuccessToastManager.show(context, message: '备份已删除');
    });
  }

  static String _time(DateTime t) => DateFormat('yyyy-MM-dd HH:mm').format(t);

  Widget _card(String title, List<Widget> children, {Widget? trailing}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  Widget _note(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      height: 1.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final locationError = _locationError;
    final available = _source != null;
    return ListView(
      key: const ValueKey('backup_restore_section'),
      padding: const EdgeInsets.all(12),
      children: [
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(),
          ),
        _card('备份对象', [
          _note('只处理本机 SQLite 文件，不连接 MySQL。'),
          const SizedBox(height: 8),
          SegmentedButton<LocalBackupTarget>(
            showSelectedIcon: false,
            segments: [
              for (final t in LocalBackupTarget.values)
                ButtonSegment(
                  value: t,
                  enabled: _available[t] ?? true,
                  label: Text(t.label, style: const TextStyle(fontSize: 12.5)),
                ),
            ],
            selected: {_target},
            onSelectionChanged:
                _busy
                    ? null
                    : (s) {
                      setState(() {
                        _target = s.single;
                        _settings = null;
                        _source = null;
                        _entries = const [];
                        _location = '正在读取备份位置';
                        _locationError = null;
                      });
                      _reload();
                    },
          ),
          const SizedBox(height: 8),
          _note(
            available
                ? '${p.basename(_source!)} · 大小 ${formatBackupSize(_sourceBytes ?? 0)} · 上次备份 ${settings?.lastBackupAt == null ? '无' : _time(settings!.lastBackupAt!)}'
                : '${_target.label}尚未配置或文件不存在',
          ),
        ]),
        _card('备份位置', [
          _note('当前对象：${_target.label}'),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.folder_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_location, style: const TextStyle(fontSize: 13)),
              ),
            ],
          ),
          if (locationError != null) ...[
            const SizedBox(height: 8),
            Text(
              locationError,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed:
                    _busy || settings == null
                        ? null
                        : () => _guard(() => _service.chooseDirectory(_target)),
                icon: const Icon(Icons.drive_file_move_outlined, size: 18),
                label: const Text('选择文件夹'),
              ),
              TextButton(
                onPressed:
                    _busy || settings?.directoryUri == null
                        ? null
                        : () =>
                            _guard(() => _service.useDefaultDirectory(_target)),
                child: const Text('恢复默认'),
              ),
            ],
          ),
          _note('手动和自动备份均保存到此位置。切换位置保留原目录的备份；重新选择原文件夹即可查看。默认目录在卸载应用时可能被删除。'),
        ]),
        _card('手动备份', [
          _note('立即生成一份完整快照（本地副本含待上传队列与图片），并校验完整性。'),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed:
                available && !_busy && _locationError == null
                    ? _backupNow
                    : null,
            icon: const Icon(Icons.backup_outlined, size: 18),
            label: const Text('立即备份'),
          ),
        ]),
        if (settings != null)
          _card('自动备份', [
            SegmentedButton<AutoBackupInterval>(
              key: const ValueKey('auto_backup_interval'),
              showSelectedIcon: false,
              segments: [
                for (final v in AutoBackupInterval.values)
                  ButtonSegment(
                    value: v,
                    label: Text(v.label, style: const TextStyle(fontSize: 12)),
                  ),
              ],
              selected: {settings.interval},
              onSelectionChanged:
                  _busy
                      ? null
                      : (s) async {
                        await LocalBackupSettings.saveInterval(
                          _target,
                          s.single,
                        );
                        await _reload();
                      },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('保留最近', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  key: const ValueKey('backup_keep'),
                  value: settings.keep,
                  items: [
                    for (final n in backupKeepOptions)
                      DropdownMenuItem(value: n, child: Text('$n 份')),
                  ],
                  onChanged:
                      _busy || _locationError != null
                          ? null
                          : (n) async {
                            if (n == null) return;
                            await LocalBackupSettings.saveKeep(_target, n);
                            await _service.prune(_target, n);
                            await _reload();
                          },
                ),
              ],
            ),
            _note('应用启动或回到前台时，若距上次备份已超过周期则在后台执行；超出保留份数时自动删除最旧的备份。'),
          ]),
        _card('备份列表（${_target.label} · ${_entries.length} 份）', [
          if (_entries.isEmpty)
            _note(_locationError == null ? '还没有备份' : '文件夹不可访问，暂时无法读取备份列表'),
          for (final e in _entries)
            Padding(
              key: ValueKey(
                'backup-entry-${e.documentName ?? p.basename(e.path)}',
              ),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_time(e.createdAt)}  ${e.auto ? '自动' : '手动'}',
                          style: const TextStyle(fontSize: 13.5),
                        ),
                        _note(
                          '${formatBackupSize(e.sizeBytes)} · ${e.verified ? '校验通过' : '文件缺失或大小不符'}',
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _busy || !e.verified ? null : () => _restore(e),
                    child: const Text('还原'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _delete(e),
                    child: const Text('删除'),
                  ),
                ],
              ),
            ),
        ]),
      ],
    );
  }
}
