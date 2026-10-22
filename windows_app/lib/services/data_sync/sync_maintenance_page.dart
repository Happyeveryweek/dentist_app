import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import '../../features/settings/widgets/data_settings_widgets.dart';
import '../../features/settings/widgets/settings_section_header.dart';
import '../../theme/theme_context_extensions.dart';
import '../../widgets/success_toast.dart';
import 'auto_sync_settings.dart';
import 'patient_sync_session.dart';
import 'snapshot_budget_selector.dart';
import 'sync_conflict_panel.dart';
import 'sync_missing_rows_panel.dart';
import 'sync_runtime.dart';
import 'sync_protocol.dart';

class SyncMaintenancePage extends StatefulWidget {
  const SyncMaintenancePage({super.key, required this.session, this.extra});
  final PatientSyncSession session;
  final Widget? extra;
  @override
  State<SyncMaintenancePage> createState() => _SyncMaintenancePageState();
}

class _SyncMaintenancePageState extends State<SyncMaintenancePage> {
  bool _busy = false;
  final _selectedRejected = <String>{};
  String _report = '';
  String _technicalReport = '';
  List<Map<String, Object?>> _conflicts = [];
  int _pending = 0;
  String _lastSuccess = '尚无成功同步记录';
  String? _statusError;
  bool _refreshing = false;
  String _autoSync = '';
  ReplicaImageStats? _images;
  int _replicaBytes = 0;
  void _onSessionChanged() {
    _refresh();
  }

  void _onRuntimeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.session.removeStateListener(_onSessionChanged);
    SyncRuntime.instance.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    widget.session.addStateListener(_onSessionChanged);
    SyncRuntime.instance.addListener(_onRuntimeChanged);
    // 设置读取不阻塞状态刷新（插件不可用时保持「待确认」）。
    AutoSyncSettings.load().then((v) {
      if (mounted) setState(() => _autoSync = v.label);
    });
    _refresh(inspectPrimary: true);
  }

  bool _loading = true;
  bool _refreshAgain = false;
  int _rejectedDrafts = 0;

  String? get _sessionIssue {
    if (SyncRuntime.instance.configurationRequiresRestart) {
      return '配置已改变，请完整重启应用后再操作。';
    }
    if (!identical(SyncRuntime.instance.session, widget.session)) {
      return '当前连接已改变，请返回并重新打开此页面。';
    }
    if (!widget.session.authenticatedForMaintenance) return '请以本机任务所属账号登录后再操作。';
    return null;
  }

  bool get _ready =>
      !_busy &&
      !_loading &&
      !_refreshing &&
      _statusError == null &&
      _sessionIssue == null;
  bool get _canDownload =>
      _ready &&
      !widget.session.offline &&
      !widget.session.repairPending &&
      _pending == 0 &&
      _conflicts.isEmpty &&
      (widget.session.blockedMessage == null ||
          widget.session.blockedMessage == legacyMissingRowMessage);
  bool get _canRepair =>
      _ready &&
      !widget.session.offline &&
      !widget.session.repairPending &&
      (_pending > 0 || _selectedRejected.isNotEmpty);
  void _assertCurrentSession() {
    final issue = _sessionIssue ?? _statusError;
    if (issue != null) throw SyncProtocolException('not_ready', issue);
  }

  Future<void> _refresh({bool inspectPrimary = false}) async {
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    do {
      _refreshAgain = false;
      try {
        final session = widget.session;
        if (inspectPrimary &&
            _sessionIssue == null &&
            !session.offline &&
            !session.repairPending) {
          inspectPrimary = false;
          await session.inspectMissingRows();
        }
        final pending = (await session.repairScope()).length;
        final conflicts = await session.cache.rawQuery(
            'SELECT c.*, o.command_type FROM app_local_conflicts c LEFT JOIN app_local_outbox o ON c.operation_id = o.operation_id WHERE c.resolution IS NULL');
        final state = await session.cache.query('app_local_sync_state');
        final rejected = await session.cache.query('app_local_outbox',
            columns: ['operation_id'],
            where: "status = 'rejected' AND local_applied = 0");
        if (!mounted) break;
        _pending = pending;
        _conflicts = conflicts;
        _rejectedDrafts = rejected.length;
        _selectedRejected.retainAll(
            rejected.map((row) => row['operation_id']).whereType<String>());
        try {
          _images = await session.replicaImageStats();
        } catch (_) {
          _images = null;
        }
        try {
          final file = File(session.cache.path);
          _replicaBytes = file.existsSync() ? file.lengthSync() : 0;
        } catch (_) {
          _replicaBytes = 0;
        }
        _lastSuccess = state.isEmpty
            ? '尚无记录'
            : '${state.single['last_success_at'] ?? '尚无记录'}';
        _statusError = null;
      } catch (_) {
        _statusError = '副本状态无法读取，已暂停同步和恢复操作；请检查数据库结构后重试。';
      }
    } while (_refreshAgain && mounted);
    _refreshing = false;
    _loading = false;
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _assertCurrentSession();
      await action();
    } catch (error) {
      _report = '操作未完成：$error';
    }
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  Future<String> _cursorText() async {
    try {
      return '${await widget.session.cursor()}';
    } catch (_) {
      return '未知';
    }
  }

  Future<void> _differences() async {
    final db = widget.session.cache;
    final tasks = await widget.session.repairScope();
    final rejected = await db.query('app_local_outbox',
        where: "status = 'rejected' AND local_applied = 0",
        orderBy: 'local_seq');
    final repairs =
        await db.query('app_local_repairs', where: "phase != 'completed'");
    final lines = <String>[
      '主库 UUID：${widget.session.databaseUuid}',
      '设备 ID：${widget.session.deviceId}',
      '本机副本游标：${await _cursorText()}',
      '待回传 ${tasks.length} 条，冲突 ${widget.session.openConflicts} 条，'
          '失败草稿 ${rejected.length} 条，未完成恢复 ${repairs.length} 个',
      if (tasks.isNotEmpty) '— 待回传 —',
      for (final task in tasks) '· ${syncTaskSummary(task)}',
      if (rejected.isNotEmpty) '— 失败草稿 —',
      for (final task in rejected) '· ${syncTaskSummary(task)}',
      for (final repair in repairs)
        '· 整批恢复（${repair['action'] == 'discard' ? '放弃本机修改' : '修改后重新提交'}）进行到：${repair['phase']}',
    ];
    _technicalReport = lines.join('\n');
  }

  Future<void> _selectRejectedDrafts() async {
    final rows = await widget.session.cache.query('app_local_outbox',
        where: "status='rejected' AND local_applied=0", orderBy: 'local_seq');
    if (!mounted) return;
    final selected = _selectedRejected.toSet();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                    title: const Text('选择加入整批恢复的失败草稿'),
                    content: SizedBox(
                        width: 640,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              if (rows.isEmpty) const Text('没有尚未应用本地的失败草稿'),
                              for (final row in rows)
                                CheckboxListTile(
                                    value:
                                        selected.contains(row['operation_id']),
                                    title: Text(syncTaskSummary(row)),
                                    onChanged: (value) => update(() {
                                          if (value == true) {
                                            selected.add(
                                                row['operation_id'] as String);
                                          } else {
                                            selected
                                                .remove(row['operation_id']);
                                          }
                                        })),
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('确认选择'))
                    ])));
    if (confirmed == true) {
      _selectedRejected
        ..clear()
        ..addAll(selected);
      _report = '已选择 ${selected.length} 条失败草稿，开始恢复时会与全部活动任务一起确认。';
    }
  }

  Future<void> _repair(String action) async {
    final selected = _selectedRejected.toList();
    final tasks = await widget.session.repairScope(selectedRejected: selected);
    if (!mounted) return;
    final confirm = await DeleteConfirmDialogManager.show(context,
        title: action == 'discard' ? '放弃本批本地修改，重新获取主库数据' : '保留输入，修改后重新提交',
        message:
            '${action == 'discard' ? '将放弃以下本机修改，并重新获取主库数据' : '将冻结以下修改，逐条核对后重新提交'}（共 ${tasks.length} 条）：\n${tasks.take(6).map((r) => '· ${syncTaskSummary(r)}').join('\n')}${tasks.length > 6 ? '\n……' : ''}\n已提交到服务器的操作会保留。',
        confirmText: '确认整个批次',
        variant: ConfirmDialogVariant.warning,
        note: '请确认范围后再继续');
    if (confirm != true) return;
    _assertCurrentSession();
    final id = await widget.session.beginRepair(
        action, tasks.map((r) => r['operation_id'] as String).toList(),
        selectedRejected: selected);
    await widget.session.resumeRepair(id);
    await _continueRepair();
  }

  Future<void> _continueRepair() async {
    final session = widget.session;
    var repairs = await session.cache
        .query('app_local_repairs', where: "phase != 'completed'");
    if (repairs.isEmpty) {
      await _differences();
      return;
    }
    final id = repairs.single['repair_id'] as String;
    await session.resumeRepair(id);
    repairs = await session.cache
        .query('app_local_repairs', where: 'repair_id = ?', whereArgs: [id]);
    if (repairs.single['phase'] == 'rebuilding') {
      final drafts = jsonDecode(repairs.single['drafts_json'] as String) as Map;
      final decisions = <String, Map<String, Object?>?>{};
      for (final task in drafts['tasks'] as List) {
        final operation = task['operation_id'] as String;
        final current = await session.cache.query('app_local_outbox',
            where: 'operation_id = ?', whereArgs: [operation]);
        if (current.single['status'] != 'cancelled') continue;
        if (!mounted) return;
        final payload = Map<String, Object?>.from(
            (jsonDecode(task['payload_json'] as String) as Map)['payload']
                as Map);
        final choice = await reviewDraftDialog(context,
            title: '审阅草稿：${syncCommandLabel(current.single['command_type'])}',
            payload: payload);
        if (choice == null) {
          _report = '恢复草稿保留，可继续未完成恢复';
          return;
        }
        decisions[operation] = choice == 'discard' ? null : payload;
      }
      _assertCurrentSession();
      await session.rebuildRepair(id, decisions);
    }
    await _differences();
  }

  Future<void> _download() async {
    final approved = await DeleteConfirmDialogManager.show(context,
        title: '重新下载 MySQL 专属副本',
        message: '从 MySQL 重新下载全部数据（全量下载），替换本机副本。\n有待上传的修改或未处理的冲突时不能执行。',
        confirmText: '确认重新下载',
        variant: ConfirmDialogVariant.download,
        note: '全量下载，耗时取决于数据量');
    if (approved != true) return;
    _assertCurrentSession();
    await widget.session.downloadPrimarySnapshot();
    _report = 'MySQL 专属副本下载完成。';
    if (mounted) {
      AppToastManager.showSuccess(context, message: '已从 MySQL 重新下载本机副本');
    }
  }

  Widget _card(String title, IconData icon, List<Widget> children,
          {Widget? trailing}) =>
      DataSettingsCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DataSettingsHeading(title: title, icon: icon, trailing: trailing),
        const SizedBox(height: DataSettingsMetrics.sectionGap),
        ...children,
      ]));

  Widget _metric(String label, String value) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: context.tokens.mutedBackground,
          borderRadius:
              BorderRadius.circular(context.tokens.smallBorderRadius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
        const SizedBox(height: 8),
        Text(value,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ]));

  Widget _statusCard(bool blocked) {
    final String status;
    if (_loading) {
      status = '正在读取';
    } else if (SyncRuntime.instance.configurationRequiresRestart) {
      status = '等待重启';
    } else if (_statusError != null) {
      status = '状态不可用';
    } else if (_sessionIssue != null) {
      status = '暂不可操作';
    } else if (blocked) {
      status = '同步受阻';
    } else {
      status = widget.session.offline ? '离线使用中' : 'MySQL 在线';
    }
    return _card(
        '同步状态',
        Icons.sync_rounded,
        [
          LayoutBuilder(builder: (_, constraints) {
            final count = _metric('待上传',
                _loading || _statusError != null ? '待确认' : '$_pending 条');
            final auto = _metric(
                '自动同步',
                _autoSync.isEmpty
                    ? '待确认'
                    : (_autoSync == '关闭' ? '已关闭' : '每 $_autoSync'));
            final success = _metric('上次同步',
                _loading || _statusError != null ? '待确认' : _lastSuccess);
            if (constraints.maxWidth < DataSettingsMetrics.compactWidth) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    success,
                    const SizedBox(height: 12),
                    auto,
                    const SizedBox(height: 12),
                    count,
                  ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: success),
              const SizedBox(width: 12),
              Expanded(child: auto),
              const SizedBox(width: 12),
              Expanded(child: count),
            ]);
          }),
          const SizedBox(height: 18),
          DataSettingsNote(
              _sessionIssue ??
                  widget.session.blockedMessage ??
                  (widget.session.offline
                      ? '当前使用本机副本，连接恢复后可继续同步。'
                      : '点「立即同步」马上执行一次增量同步：先上传本机未同步的修改，再拉取 MySQL 自上次同步以来的变化（不是全量下载）。如手动修改过 MySQL 数据，请点击“重新下载副本”。'),
              warning:
                  blocked || widget.session.offline || _sessionIssue != null),
          if (_statusError != null) ...[
            const SizedBox(height: 12),
            DataSettingsNote(_statusError ?? '', warning: true),
          ],
          const SizedBox(height: 20),
          Wrap(spacing: 12, runSpacing: 12, children: [
            FilledButton.icon(
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('立即同步'),
                onPressed: !_ready || widget.session.repairPending
                    ? null
                    : () => _run(() async {
                          final result = await widget.session.synchronize();
                          _report = result.message;
                        })),
            OutlinedButton.icon(
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _busy || _refreshing || _sessionIssue != null
                    ? null
                    : () => _refresh(inspectPrimary: true),
                label: const Text('刷新状态')),
          ]),
        ],
        trailing: DataSettingsBadge(status,
            status: _loading
                ? DataSettingsBadgeStatus.neutral
                : SyncRuntime.instance.configurationRequiresRestart
                    ? DataSettingsBadgeStatus.warning
                    : _statusError != null
                        ? DataSettingsBadgeStatus.error
                        : _sessionIssue != null
                            ? DataSettingsBadgeStatus.warning
                            : blocked
                                ? DataSettingsBadgeStatus.error
                                : widget.session.offline
                                    ? DataSettingsBadgeStatus.warning
                                    : DataSettingsBadgeStatus.success));
  }

  String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(0)} KB';

  Future<void> _releaseOriginals() async {
    final released = await widget.session.releaseCachedOriginals();
    _report = released == 0
        ? '没有可释放的原图（未上传或有本机修改的图片会保留）。'
        : '已释放 $released 张原图的本机空间，查看时会联网取回。';
  }

  Widget _autoSyncControl() {
    final current =
        AutoSyncInterval.values.where((v) => v.label == _autoSync).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Text('自动同步间隔'),
        const SizedBox(width: 12),
        DropdownButton<AutoSyncInterval>(
            value: current,
            hint: const Text('待确认'),
            items: [
              for (final v in AutoSyncInterval.values)
                DropdownMenuItem(value: v, child: Text(v.label))
            ],
            onChanged: current == null
                ? null
                : (v) async {
                    if (v == null || v == current) return;
                    await AutoSyncSettings.save(v);
                    AutoSyncSettings.apply(v);
                    if (mounted) setState(() => _autoSync = v.label);
                  }),
      ]),
      Text(
          '增量同步：只处理上次同步以来的变化——先上传本机未同步的修改，再从 MySQL 拉取最新变化到本机，不会重新下载全部数据。如手动修改过 MySQL 数据，请点击“重新下载副本”。',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  List<Widget> _settingsCards() => [
        _card('在线自动同步', Icons.sync, [_autoSyncControl()]),
        const SizedBox(height: DataSettingsMetrics.sectionGap),
        _card('完整快照数据预算', Icons.photo_library_outlined,
            [const SnapshotBudgetSelector()]),
      ];

  Widget _replicaCard() => _card('本地副本', Icons.shield_outlined, [
        Wrap(spacing: 24, runSpacing: 6, children: [
          Text('大小：${_size(_replicaBytes)}'),
          if (_images != null)
            Text(
                '原图：本机已有 ${_images!.cached} / ${_images!.total} 张（${_size(_images!.cachedBytes)}），其余全屏查看时联网取回'),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.insert_drive_file_outlined,
              color: context.tokens.primaryAccent, size: 22),
          const SizedBox(width: 12),
          Expanded(
              child: Text(path.basename(widget.session.cache.path),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w500))),
          const DataSettingsBadge('系统管理'),
        ]),
        const SizedBox(height: 16),
        const DataSettingsNote('用于日常读取和离线使用，保留本机待回传记录；与独立 SQLite 分开管理。'),
        DataSettingsDetails(
            title: '查看文件位置',
            child: SelectableText(widget.session.cache.path,
                style:
                    TextStyle(fontSize: 12, color: context.tokens.textMuted))),
        Divider(height: 32, color: context.tokens.divider),
        const DataSettingsNote('重新下载会获取 MySQL 的完整数据。存在待回传任务或未完成恢复时，不能覆盖本机副本。'),
        const SizedBox(height: 16),
        Align(
            alignment: Alignment.centerLeft,
            child: Wrap(spacing: 12, runSpacing: 12, children: [
              OutlinedButton.icon(
                  icon: const Icon(Icons.photo_size_select_large, size: 18),
                  onPressed: _ready && (_images?.cached ?? 0) > 0
                      ? () => _run(_releaseOriginals)
                      : null,
                  label: const Text('释放原图空间')),
              OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: context.tokens.error),
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  onPressed: _canDownload ? () => _run(_download) : null,
                  label: const Text('重新下载副本')),
            ])),
      ]);

  Widget _exceptionCard(bool blocked) => _card(
      '整批恢复（高级）',
      Icons.rule_rounded,
      [
        if (_statusError != null || _sessionIssue != null)
          DataSettingsNote(_statusError ?? _sessionIssue ?? '', warning: true),
        if (!blocked &&
            _statusError == null &&
            _sessionIssue == null &&
            !_loading &&
            _rejectedDrafts == 0) ...[
          Row(children: [
            Icon(Icons.check_circle_outline,
                color: context.tokens.success, size: 22),
            const SizedBox(width: 10),
            const Expanded(
                child: Text('暂无需要处理的异常',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
          ]),
          const SizedBox(height: 12),
          const DataSettingsNote('待回传任务不等于冲突。普通断网产生的任务，可在恢复连接后继续同步。'),
        ],
        if (blocked || _rejectedDrafts > 0) ...[
          if (_rejectedDrafts > 0) ...[
            Text(
                '$_rejectedDrafts 条失败草稿可选择保留；已选 ${_selectedRejected.length} 条。'),
            const SizedBox(height: 12)
          ],
          if (widget.session.offline)
            const DataSettingsNote('请先恢复 MySQL 连接，再处理整批恢复。', warning: true),
          const DataSettingsNote('以下操作针对整个待处理批次，包含没有冲突的任务。确认前会列出影响范围，草稿和图片会保留。',
              warning: true),
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 12, children: [
            TextButton(
                onPressed: _ready &&
                        !widget.session.offline &&
                        !widget.session.repairPending &&
                        _rejectedDrafts > 0
                    ? () => _run(_selectRejectedDrafts)
                    : null,
                child: const Text('选择需要保留的失败草稿')),
            OutlinedButton(
                onPressed:
                    _canRepair ? () => _run(() => _repair('reedit')) : null,
                child: const Text('保留输入，修改后重新提交')),
            TextButton(
                style:
                    TextButton.styleFrom(foregroundColor: context.tokens.error),
                onPressed:
                    _canRepair ? () => _run(() => _repair('discard')) : null,
                child: const Text('放弃本批本地修改，重新获取主库数据')),
            if (widget.session.repairPending)
              FilledButton(
                  onPressed: _ready && !widget.session.offline
                      ? () => _run(_continueRepair)
                      : null,
                  child: const Text('继续上次未完成的处理')),
          ]),
        ],
      ],
      trailing: DataSettingsBadge(
          _loading
              ? '正在读取'
              : _statusError != null || _sessionIssue != null
                  ? '待确认'
                  : blocked || _rejectedDrafts > 0
                      ? '需要处理'
                      : '正常',
          status: _loading
              ? DataSettingsBadgeStatus.neutral
              : _statusError != null || blocked || _rejectedDrafts > 0
                  ? DataSettingsBadgeStatus.error
                  : _sessionIssue != null
                      ? DataSettingsBadgeStatus.warning
                      : DataSettingsBadgeStatus.success));

  Widget _diagnostics() => _card('详细信息', Icons.info_outline_rounded, [
        const DataSettingsNote('仅在排查同步问题时查看，日常使用无需操作。'),
        DataSettingsDetails(
            title: '查看同步诊断信息',
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SelectableText(
                      '主库 UUID：${widget.session.databaseUuid}\n设备 ID：${widget.session.deviceId}',
                      style: TextStyle(
                          fontSize: 12, color: context.tokens.textMuted)),
                  const SizedBox(height: 12),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                          icon:
                              const Icon(Icons.receipt_long_outlined, size: 18),
                          onPressed: _ready ? () => _run(_differences) : null,
                          label: const Text('读取完整诊断报告'))),
                  if (_technicalReport.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SelectableText(_technicalReport)
                  ],
                ])),
      ]);

  Widget _conflictCard() => _card(
      widget.session.openConflicts > 0
          ? '需要处理 · ${widget.session.openConflicts} 条冲突'
          : '需要处理',
      Icons.rule_rounded,
      [
        MissingSyncRowsPanel(
            session: widget.session,
            enabled: _ready &&
                !widget.session.offline &&
                !widget.session.repairPending,
            onResolved: (message) {
              _report = message;
              _refresh();
            }),
        SyncConflictPanel(
          session: widget.session,
          enabled: _ready && !widget.session.offline,
          onResolved: (message) {
            _report = message;
            _refresh();
          },
        ),
        if (widget.session.offline)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: DataSettingsNote('恢复 MySQL 连接后才能处理冲突。', warning: true)),
      ],
      trailing: widget.session.openConflicts > 0
          ? DataSettingsBadge('${widget.session.openConflicts} 条冲突',
              status: DataSettingsBadgeStatus.error)
          : null);

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final blocked = session.repairPending ||
        session.blockedMessage != null &&
            session.blockedMessage != legacyMissingRowMessage;
    return Scaffold(
      appBar: AppBar(title: const Text('同步与本地副本')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: DataSettingsMetrics.maxWidth),
            child: ListView(
                padding: const EdgeInsets.all(DataSettingsMetrics.padding),
                children: [
                  SettingsSectionHeader(
                      title: '同步与本地副本',
                      icon: Icons.sync_rounded,
                      color: context.tokens.primaryAccent),
                  const SizedBox(height: 12),
                  if (_busy) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 16)
                  ],
                  LayoutBuilder(builder: (context, constraints) {
                    final left = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _statusCard(blocked),
                          const SizedBox(
                              height: DataSettingsMetrics.sectionGap),
                          _replicaCard(),
                        ]);
                    final right = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _conflictCard(),
                          const SizedBox(
                              height: DataSettingsMetrics.sectionGap),
                          ..._settingsCards(),
                        ]);
                    if (constraints.maxWidth < 900) {
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _statusCard(blocked),
                            const SizedBox(
                                height: DataSettingsMetrics.sectionGap),
                            _conflictCard(),
                            const SizedBox(
                                height: DataSettingsMetrics.sectionGap),
                            _replicaCard(),
                            const SizedBox(
                                height: DataSettingsMetrics.sectionGap),
                            ..._settingsCards(),
                          ]);
                    }
                    return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 10, child: left),
                          const SizedBox(width: 16),
                          Expanded(flex: 14, child: right),
                        ]);
                  }),
                  if (_report.isNotEmpty) ...[
                    const SizedBox(height: DataSettingsMetrics.sectionGap),
                    _card('操作结果', Icons.task_alt_rounded, [
                      SelectableText(_report,
                          style: TextStyle(
                              fontSize: 13,
                              color: context.colors.onSurfaceVariant))
                    ]),
                  ],
                  const SizedBox(height: DataSettingsMetrics.sectionGap),
                  ExpansionTile(
                      key: const ValueKey('sync_technical_info'),
                      tilePadding: EdgeInsets.zero,
                      title: const Text('技术信息（排查用）',
                          style: TextStyle(fontSize: 13.5)),
                      initiallyExpanded: session.repairPending,
                      children: [
                        _exceptionCard(blocked || _conflicts.isNotEmpty),
                        const SizedBox(height: DataSettingsMetrics.sectionGap),
                        _diagnostics(),
                      ]),
                  const SizedBox(height: DataSettingsMetrics.sectionGap),
                  if (widget.extra != null) widget.extra as Widget,
                ])),
      ),
    );
  }
}
