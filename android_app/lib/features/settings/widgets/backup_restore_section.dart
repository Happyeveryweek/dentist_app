import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../../providers/database_provider.dart';
import '../../../services/data_sync/sync_session_factory.dart';
import 'settings_ui.dart';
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
    final ok = await showSyncMaintenanceSheet(
      context,
      title: '还原${entry.target.label}？',
      description:
          '用 ${_time(entry.createdAt)} 的备份替换当前文件。还原前会先自动备份当前文件，可随时再还原回来。还原后需要重启应用。',
      confirmLabel: '确认还原',
      icon: Icons.settings_backup_restore_rounded,
      dangerous: true,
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
    final ok = await showSyncMaintenanceSheet(
      context,
      title: '删除这份备份？',
      description:
          '${_time(entry.createdAt)} · ${formatBackupSize(entry.sizeBytes)}，删除后不可恢复。',
      confirmLabel: '删除备份',
      icon: Icons.delete_outline,
      dangerous: true,
    );
    if (!ok) return;
    await _guard(() async {
      await _service.delete(entry);
      if (mounted) SuccessToastManager.show(context, message: '备份已删除');
    });
  }

  static String _time(DateTime t) => DateFormat('yyyy-MM-dd HH:mm').format(t);

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final lastBackup = settings?.lastBackupAt;
    final available = _source != null;
    final colors = Theme.of(context).colorScheme;
    return SettingsPageLayout(
      key: const ValueKey('backup_restore_section'),
      children: [
        const SettingsIntro('给数据留一份保障', '按次独立保存，查找与还原更清楚。'),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        SyncMaintenancePanel(
          title: '创建备份',
          icon: Icons.shield_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsChoices<LocalBackupTarget>(
                value: _target,
                options: {
                  for (final target in LocalBackupTarget.values)
                    target: target.label,
                },
                enabled: (target) => _available[target] ?? true,
                onChanged: _busy ? null : _selectTarget,
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    settings == null
                        ? Icons.hourglass_top_rounded
                        : available
                        ? Icons.check_circle_outline
                        : Icons.info_outline,
                    color: available ? colors.primary : colors.onSurfaceVariant,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          settings == null
                              ? '正在读取备份对象'
                              : available
                              ? _target == LocalBackupTarget.replica
                                  ? '本机副本已就绪'
                                  : '独立 SQLite 已就绪'
                              : '${_target.label}尚未配置或文件不存在',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (available) ...[
                          const SizedBox(height: 4),
                          SettingsNote(
                            '${p.basename(_source ?? '')} · ${formatBackupSize(_sourceBytes ?? 0)}',
                          ),
                        ],
                        if (settings != null) ...[
                          const SizedBox(height: 4),
                          SettingsNote(
                            '上次备份：${lastBackup == null ? '无' : _time(lastBackup)}',
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SyncMaintenanceAction(
                label: _busy ? '正在处理…' : '立即备份',
                icon: Icons.backup_outlined,
                primary: true,
                onPressed:
                    available && !_busy && _locationError == null
                        ? _backupNow
                        : null,
              ),
              const SizedBox(height: 10),
              const SettingsNote('每次备份单独建立文件夹，保存数据和配套说明；本地副本包含待上传队列与图片。'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SyncMaintenancePanel(
          title: '备份位置',
          icon: Icons.folder_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: SettingsNote('当前对象：${_target.label}')),
                  IconButton(
                    tooltip: '复制完整备份路径',
                    onPressed:
                        settings == null
                            ? null
                            : () async {
                              await Clipboard.setData(
                                ClipboardData(text: _location),
                              );
                              if (context.mounted) {
                                SuccessToastManager.show(
                                  context,
                                  message: '完整备份路径已复制',
                                );
                              }
                            },
                    icon: const Icon(Icons.copy_outlined, size: 18),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: .5),
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  _location,
                  key: const ValueKey('backup-directory-full-path'),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.8,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (_locationError != null) ...[
                const SizedBox(height: 10),
                SettingsNote(_locationError ?? '', color: colors.error),
              ],
              const SizedBox(height: 12),
              SettingsActions(
                children: [
                  SyncMaintenanceAction(
                    label: '选择文件夹',
                    onPressed:
                        _busy
                            ? null
                            : () => _guard(() async {
                              await _service.chooseDirectory(_target);
                            }),
                  ),
                  SyncMaintenanceAction(
                    label: '恢复默认',
                    onPressed:
                        _busy || settings?.directoryUri == null
                            ? null
                            : _restoreDefaultDirectory,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SettingsNote(
                settings?.directoryUri == null
                    ? '默认目录可能随应用卸载而删除，建议选择共享存储目录。'
                    : '手动和自动备份均保存到此位置。切换位置保留原目录备份，重新选择原文件夹即可查看。',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (settings != null) ...[
          SyncMaintenancePanel(
            title: '自动备份',
            icon: Icons.schedule_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsPreference(
                  title: '备份周期',
                  description: '启动或回到前台时检查是否到期。',
                  control: SettingsDropdown<AutoBackupInterval>(
                    key: const ValueKey('auto_backup_interval'),
                    value: settings.interval,
                    options: {
                      for (final interval in AutoBackupInterval.values)
                        interval: interval.label,
                    },
                    onChanged:
                        _busy
                            ? null
                            : (value) {
                              if (value != null) {
                                _guard(
                                  () => LocalBackupSettings.saveInterval(
                                    _target,
                                    value,
                                  ),
                                );
                              }
                            },
                  ),
                ),
                const Divider(height: 30),
                SettingsPreference(
                  title: '保留最近',
                  description: '自动清理超出数量的旧备份。',
                  control: SettingsDropdown<int>(
                    key: const ValueKey('backup_keep'),
                    value: settings.keep,
                    options: {
                      for (final count in backupKeepOptions) count: '$count 份',
                    },
                    onChanged:
                        _busy || _locationError != null
                            ? null
                            : (value) {
                              if (value == null) return;
                              _guard(() async {
                                await LocalBackupSettings.saveKeep(
                                  _target,
                                  value,
                                );
                                await _service.prune(_target, value);
                              });
                            },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        SettingsSectionHeading('备份记录', trailing: '${_entries.length} 份备份'),
        if (_entries.isEmpty)
          SyncMaintenancePanel(
            child: Column(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 28,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 10),
                Text(
                  _locationError == null ? '还没有备份记录' : '暂时无法读取备份列表',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                SettingsNote(
                  _locationError == null
                      ? '创建第一份备份后，会显示在这里。'
                      : '请重新选择可访问的备份文件夹。',
                ),
              ],
            ),
          ),
        for (final entry in _entries) ...[
          _backupEntry(entry),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 10),
        const SettingsNote('还原会覆盖所选对象当前的数据，请先确认备份时间与来源。'),
      ],
    );
  }

  void _selectTarget(LocalBackupTarget target) {
    setState(() {
      _target = target;
      _settings = null;
      _source = null;
      _entries = const [];
      _location = '正在读取备份位置';
      _locationError = null;
    });
    _reload();
  }

  Future<void> _restoreDefaultDirectory() async {
    final confirmed = await showSyncMaintenanceSheet(
      context,
      title: '恢复默认备份位置？',
      description: '以后新备份保存在应用默认目录。原目录中的备份仍保留，重新选择原文件夹即可查看。',
      notes: const ['默认目录可能随应用卸载而删除。'],
      confirmLabel: '恢复默认',
      icon: Icons.folder_outlined,
    );
    if (!confirmed || !mounted) return;
    await _guard(() => _service.useDefaultDirectory(_target));
  }

  Widget _backupEntry(LocalBackupEntry entry) {
    final colors = Theme.of(context).colorScheme;
    final name = entry.documentName ?? p.basename(entry.path);
    return SyncMaintenancePanel(
      key: ValueKey('backup-entry-$name'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.description_outlined, size: 24, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _time(entry.createdAt),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SettingsNote(
                      '${formatBackupSize(entry.sizeBytes)} · ${entry.auto ? '自动备份' : '手动备份'}',
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsNote(name),
          const SizedBox(height: 4),
          SettingsNote(
            entry.verified ? '校验通过' : '文件缺失或大小不符，暂不可还原',
            color: entry.verified ? colors.onSurfaceVariant : colors.error,
          ),
          const SizedBox(height: 12),
          SettingsActions(
            children: [
              SyncMaintenanceAction(
                label: '删除',
                dangerous: true,
                onPressed: _busy ? null : () => _delete(entry),
              ),
              SyncMaintenanceAction(
                label: '还原此备份',
                onPressed:
                    _busy || !entry.verified ? null : () => _restore(entry),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
