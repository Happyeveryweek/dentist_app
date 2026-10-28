import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../widgets/confirm_dialogs.dart';
import '../../widgets/toast_manager.dart';
import 'auto_sync_settings.dart';
import 'patient_sync_session.dart';
import 'snapshot_budget_selector.dart';
import 'sync_conflict_panel.dart';
import 'sync_missing_rows_panel.dart';
import 'sync_runtime.dart';
import 'sync_protocol.dart';
import 'sync_structure_inspector.dart';
import 'structure_report.dart';
import 'structure_report_panel.dart';

const _success = Color(0xFF2E8B57);
const _warning = Color(0xFFB36B00);

/// 两个设置入口共用同一下载确认；弹窗前后都检查会话和待处理任务。
Future<bool> confirmAndDownloadReplica(
  BuildContext context,
  PatientSyncSession session,
) async {
  Future<void> check() async {
    if (SyncRuntime.instance.configurationRequiresRestart ||
        !identical(SyncRuntime.instance.session, session) ||
        !session.authenticatedForMaintenance) {
      throw SyncProtocolException('not_ready', '当前连接或登录状态已变化，请重新打开页面');
    }
    if (session.offline ||
        session.repairPending ||
        (session.blockedMessage != null &&
            session.blockedMessage != legacyMissingRowMessage)) {
      throw SyncProtocolException('not_ready', '请先恢复连接并完成冲突或恢复处理');
    }
    if ((await session.repairScope()).isNotEmpty ||
        (await session.cache.query(
          'app_local_conflicts',
          where: 'resolution IS NULL',
          limit: 1,
        )).isNotEmpty) {
      throw SyncProtocolException('not_ready', '仍有待回传任务或冲突，禁止覆盖本地副本');
    }
  }

  await check();
  if (!context.mounted) return false;
  final approved = await ModernDeleteDialogManager.show(
    context,
    title: '重新下载完整副本？',
    message: '从 MySQL 重新下载全部数据（全量下载），替换本机副本。\n有待上传的修改或未处理的冲突时不能执行。',
    confirmText: '确认重新下载',
    icon: Icons.cloud_download_outlined,
    accentColor: Theme.of(context).colorScheme.primary,
  );
  if (approved != true || !context.mounted) return false;
  await check();
  await session.downloadPrimarySnapshot();
  if (context.mounted) {
    SuccessToastManager.show(context, message: '已从 MySQL 重新下载本机副本');
  }
  return true;
}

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
  StructureReport? _structureReport;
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
    if (mounted) setState(() {});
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
          'SELECT c.*, o.command_type FROM app_local_conflicts c LEFT JOIN app_local_outbox o ON c.operation_id = o.operation_id WHERE c.resolution IS NULL',
        );
        final state = await session.cache.query('app_local_sync_state');
        final rejected = await session.cache.query(
          'app_local_outbox',
          columns: ['operation_id'],
          where: "status = 'rejected' AND local_applied = 0",
        );
        if (!mounted) break;
        _pending = pending;
        _conflicts = conflicts;
        _rejectedDrafts = rejected.length;
        _selectedRejected.retainAll(
          rejected.map((row) => row['operation_id']).whereType<String>(),
        );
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
        final rawTime = state.isEmpty ? null : state.single['last_success_at'];
        final lastSuccess =
            rawTime is String ? DateTime.tryParse(rawTime) : null;
        _lastSuccess =
            lastSuccess == null
                ? (rawTime == null ? '尚无记录' : '时间待确认')
                : DateFormat('yyyy-MM-dd HH:mm').format(lastSuccess);
        _statusError = null;
      } catch (_) {
        _statusError = '副本状态无法读取，已暂停同步和恢复操作；请检查数据库结构后重试。';
      }
    } while (_refreshAgain && mounted);
    _refreshing = false;
    _loading = false;
    if (mounted) setState(() {});
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool allowStatusError = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_sessionIssue != null || !allowStatusError) _assertCurrentSession();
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
    final rejected = await db.query(
      'app_local_outbox',
      where: "status = 'rejected' AND local_applied = 0",
      orderBy: 'local_seq',
    );
    final repairs = await db.query(
      'app_local_repairs',
      where: "phase != 'completed'",
    );
    _technicalReport = [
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
    ].join('\n');
  }

  Future<void> _selectRejectedDrafts() async {
    final rows = await widget.session.cache.query(
      'app_local_outbox',
      where: "status='rejected' AND local_applied=0",
      orderBy: 'local_seq',
    );
    if (!mounted) return;
    final selected = _selectedRejected.toSet();
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, update) => AlertDialog(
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
                              value: selected.contains(row['operation_id']),
                              title: Text(syncTaskSummary(row)),
                              onChanged:
                                  (value) => update(() {
                                    if (value == true) {
                                      selected.add(
                                        row['operation_id'] as String,
                                      );
                                    } else {
                                      selected.remove(row['operation_id']);
                                    }
                                  }),
                            ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('确认选择'),
                    ),
                  ],
                ),
          ),
    );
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
    final confirm = await ModernDeleteDialogManager.show(
      context,
      title: action == 'discard' ? '确认放弃本批本地修改？' : '确认冻结整批并重新编辑？',
      message:
          '${action == 'discard' ? '将放弃以下本机修改，并重新获取主库数据' : '将冻结以下修改，逐条核对后重新提交'}（共 ${tasks.length} 条）：\n${tasks.take(6).map((r) => '· ${syncTaskSummary(r)}').join('\n')}${tasks.length > 6 ? '\n……' : ''}\n已提交到服务器的操作会保留。',
      confirmText: '确认整个批次',
      icon: Icons.restore_rounded,
      accentColor: Colors.orange.shade700,
    );
    if (confirm != true) return;
    _assertCurrentSession();
    final id = await widget.session.beginRepair(
      action,
      tasks.map((r) => r['operation_id'] as String).toList(),
      selectedRejected: selected,
    );
    await widget.session.resumeRepair(id);
    await _continueRepair();
  }

  Future<void> _continueRepair() async {
    final session = widget.session;
    var repairs = await session.cache.query(
      'app_local_repairs',
      where: "phase != 'completed'",
    );
    if (repairs.isEmpty) {
      await _differences();
      return;
    }
    final id = repairs.single['repair_id'] as String;
    await session.resumeRepair(id);
    repairs = await session.cache.query(
      'app_local_repairs',
      where: 'repair_id = ?',
      whereArgs: [id],
    );
    if (repairs.single['phase'] == 'rebuilding') {
      final drafts = jsonDecode(repairs.single['drafts_json'] as String) as Map;
      final decisions = <String, Map<String, Object?>?>{};
      for (final task in drafts['tasks'] as List) {
        final operation = task['operation_id'] as String;
        final current = await session.cache.query(
          'app_local_outbox',
          where: 'operation_id = ?',
          whereArgs: [operation],
        );
        if (current.single['status'] != 'cancelled') continue;
        if (!mounted) return;
        final payload = Map<String, Object?>.from(
          (jsonDecode(task['payload_json'] as String) as Map)['payload'] as Map,
        );
        final choice = await reviewDraftDialog(
          context,
          title: '审阅草稿：${syncCommandLabel(current.single['command_type'])}',
          payload: payload,
        );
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
    if (await confirmAndDownloadReplica(context, widget.session)) {
      _report = 'MySQL 专属副本下载完成。';
    }
  }

  Widget _badge(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
    ),
  );

  Widget _card(
    String title,
    IconData icon,
    List<Widget> children, {
    Widget? badge,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 21, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (badge != null) badge,
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _note(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      height: 1.6,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  Widget _metric(String title, String value) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _note(title),
          const SizedBox(height: 6),
          SizedBox(
            height: 20,
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _statusCard(bool blocked) {
    final colors = Theme.of(context).colorScheme;
    final String status;
    final Color color;
    if (_loading) {
      status = '正在读取';
      color = colors.onSurfaceVariant;
    } else if (SyncRuntime.instance.configurationRequiresRestart) {
      status = '等待重启';
      color = _warning;
    } else if (_statusError != null) {
      status = '状态不可用';
      color = colors.error;
    } else if (_sessionIssue != null) {
      status = '暂不可操作';
      color = _warning;
    } else if (blocked) {
      status = '同步受阻';
      color = colors.error;
    } else if (widget.session.offline) {
      status = '离线使用中';
      color = _warning;
    } else {
      status = 'MySQL 在线';
      color = _success;
    }
    return _card('同步状态', Icons.sync, [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _metric(
            '上次同步',
            _loading || _statusError != null ? '待确认' : _lastSuccess,
          ),
          const SizedBox(width: 10),
          _metric(
            '自动同步',
            _autoSync.isEmpty
                ? '待确认'
                : (_autoSync == '关闭' ? '已关闭' : '每 $_autoSync'),
          ),
          const SizedBox(width: 10),
          _metric(
            '待上传',
            _loading || _statusError != null ? '待确认' : '$_pending 条',
          ),
        ],
      ),
      const SizedBox(height: 8),
      _autoSyncControl(),
      const SizedBox(height: 12),
      _note(
        _sessionIssue ??
            _statusError ??
            widget.session.blockedMessage ??
            (widget.session.offline
                ? '当前使用本机副本，恢复连接后可继续同步。'
                : '点「立即同步」马上执行一次增量同步：先上传本机未同步的修改，再拉取 MySQL 自上次同步以来的变化（不是全量下载）。如手动修改过 MySQL 数据，请点击“重新下载副本”。'),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            style: _primaryStyle,
            onPressed:
                !_ready ||
                        widget.session.offline ||
                        widget.session.repairPending
                    ? null
                    : () => _run(() async {
                      final result = await widget.session.synchronize();
                      _report = result.message;
                    }),
            icon: const Icon(Icons.sync, size: 18),
            label: const Text('立即同步'),
          ),
          OutlinedButton.icon(
            style: _outlineStyle,
            onPressed:
                _busy || _refreshing || _sessionIssue != null
                    ? null
                    : () => _refresh(inspectPrimary: true),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('刷新状态'),
          ),
        ],
      ),
    ], badge: _badge(status, color));
  }

  String _size(int bytes) =>
      bytes >= 1024 * 1024
          ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
          : '${(bytes / 1024).toStringAsFixed(0)} KB';

  Future<void> _releaseOriginals() async {
    final released = await widget.session.releaseCachedOriginals();
    _report =
        released == 0
            ? '没有可释放的原图（未上传或有本机修改的图片会保留）。'
            : '已释放 $released 张原图的本机空间，查看时会联网取回。';
  }

  Widget _autoSyncControl() {
    final current =
        AutoSyncInterval.values.where((v) => v.label == _autoSync).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('自动同步间隔'),
            const SizedBox(width: 12),
            DropdownButton<AutoSyncInterval>(
              value: current,
              hint: const Text('待确认'),
              items: [
                for (final v in AutoSyncInterval.values)
                  DropdownMenuItem(value: v, child: Text(v.label)),
              ],
              onChanged:
                  current == null
                      ? null
                      : (v) async {
                        if (v == null || v == current) return;
                        await AutoSyncSettings.save(v);
                        AutoSyncSettings.apply(v);
                        if (mounted) setState(() => _autoSync = v.label);
                      },
            ),
          ],
        ),
        Text(
          '增量同步：只处理上次同步以来的变化——先上传本机未同步的修改，再从 MySQL 拉取最新变化到本机，不会重新下载全部数据。如手动修改过 MySQL 数据，请点击“重新下载副本”。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  // 页面内按钮统一尺寸与样式：主操作实心、次操作描边，不再使用主题的青绿/红字样式。
  static final _primaryStyle = FilledButton.styleFrom(
    minimumSize: const Size(132, 44),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );
  ButtonStyle get _outlineStyle => OutlinedButton.styleFrom(
    minimumSize: const Size(132, 44),
    backgroundColor: Theme.of(context).colorScheme.surface,
    foregroundColor: Theme.of(context).colorScheme.primary,
    side: BorderSide(color: Theme.of(context).colorScheme.outline),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );

  Widget _replicaCard() => _card('本地副本', Icons.shield_outlined, [
    _note('大小：${_size(_replicaBytes)}'),
    if (_images != null)
      _note(
        '原图：本机已有 ${_images!.cached} / ${_images!.total} 张（${_size(_images!.cachedBytes)}），其余全屏查看时联网取回',
      ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          style: _outlineStyle,
          onPressed:
              _ready && (_images?.cached ?? 0) > 0
                  ? () => _run(_releaseOriginals)
                  : null,
          icon: const Icon(Icons.cleaning_services_outlined, size: 18),
          label: const Text('释放原图空间'),
        ),
        OutlinedButton.icon(
          style: _outlineStyle,
          onPressed: _canDownload ? () => _run(_download) : null,
          icon: const Icon(Icons.cloud_download_outlined, size: 18),
          label: const Text('重新下载副本'),
        ),
      ],
    ),
    const SizedBox(height: 8),
    _note('存在待回传任务、冲突或未完成恢复时禁止重新下载；下载前需确认。'),
    ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('查看副本路径', style: TextStyle(fontSize: 13)),
      children: [
        SelectableText(
          widget.session.cache.path,
          style: const TextStyle(fontSize: 12),
        ),
      ],
    ),
  ]);

  Widget _conflictCard() => _card(
    '需要处理',
    Icons.rule_outlined,
    [
      MissingSyncRowsPanel(
        session: widget.session,
        enabled:
            _ready && !widget.session.offline && !widget.session.repairPending,
        onResolved: (message) {
          _report = message;
          _refresh();
        },
      ),
      SyncConflictPanel(
        session: widget.session,
        compact: true,
        enabled: _ready && !widget.session.offline,
        onResolved: (message) {
          _report = message;
          _refresh();
        },
      ),
      if (widget.session.offline) _note('恢复 MySQL 连接后才能处理冲突。'),
    ],
    badge:
        widget.session.openConflicts > 0
            ? _badge(
              '${widget.session.openConflicts} 条冲突',
              Theme.of(context).colorScheme.error,
            )
            : null,
  );

  Widget _exceptionCard(bool blocked) {
    final uncertain = _statusError != null || _sessionIssue != null;
    final needsAction = blocked || _rejectedDrafts > 0;
    return _card(
      '整批恢复（高级）',
      Icons.rule_outlined,
      [
        if (uncertain) _note(_statusError ?? _sessionIssue ?? ''),
        if (!_loading && !uncertain && !needsAction) ...[
          const Row(
            children: [
              Icon(Icons.check_circle_outline, color: _success, size: 20),
              SizedBox(width: 8),
              Expanded(child: Text('暂无需要处理的异常')),
            ],
          ),
          const SizedBox(height: 10),
          _note('普通断网不等于冲突，待回传任务可在恢复连接后继续同步。'),
        ],
        if (needsAction) ...[
          if (widget.session.blockedMessage case final message?) _note(message),
          if (_rejectedDrafts > 0)
            _note('$_rejectedDrafts 条失败草稿；已选 ${_selectedRejected.length} 条。'),
          if (widget.session.offline) _note('请先恢复 MySQL 连接，再进行恢复。'),
          _note('恢复针对整个待处理批次，也包含没有冲突的任务；确认前会列出影响范围。草稿和图片保留。'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_rejectedDrafts > 0)
                OutlinedButton(
                  onPressed:
                      _ready &&
                              !widget.session.offline &&
                              !widget.session.repairPending
                          ? () => _run(_selectRejectedDrafts)
                          : null,
                  child: const Text('选择需要保留的失败草稿'),
                ),
              OutlinedButton(
                onPressed:
                    _canRepair ? () => _run(() => _repair('reedit')) : null,
                child: const Text('保留输入，修改后重新提交'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed:
                    _canRepair ? () => _run(() => _repair('discard')) : null,
                child: const Text('放弃本批本地修改'),
              ),
              if (widget.session.repairPending)
                FilledButton(
                  onPressed:
                      _ready && !widget.session.offline
                          ? () => _run(_continueRepair)
                          : null,
                  child: const Text('继续未完成恢复'),
                ),
            ],
          ),
        ],
      ],
      badge: _badge(
        _loading
            ? '正在读取'
            : uncertain
            ? '待确认'
            : needsAction
            ? '需要处理'
            : '正常',
        _loading
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : uncertain
            ? _warning
            : needsAction
            ? Theme.of(context).colorScheme.error
            : _success,
      ),
    );
  }

  Widget _diagnostics() => _card('详细信息', Icons.info_outline, [
    _note('只读检测和诊断不会修改表结构或业务记录。'),
    ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('查看同步诊断信息', style: TextStyle(fontSize: 13)),
      children: [
        SelectableText(
          '主库 UUID：${widget.session.databaseUuid}\n设备 ID：${widget.session.deviceId}',
          style: const TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: _outlineStyle,
                onPressed:
                    _busy || _sessionIssue != null
                        ? null
                        : () => _run(() async {
                          final report = await SyncStructureInspector(
                            widget.session.registry,
                          ).diagnoseSqlite(widget.session.cache, replica: true);
                          _structureReport = report;
                          _report = report.summary;
                        }, allowStatusError: true),
                child: const Text('只读检测副本结构'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                style: _outlineStyle,
                onPressed: _ready ? () => _run(_differences) : null,
                child: const Text('读取完整诊断报告'),
              ),
            ),
          ],
        ),
        if (_technicalReport.isNotEmpty)
          SelectableText(
            _technicalReport,
            style: const TextStyle(fontSize: 12),
          ),
      ],
    ),
  ]);

  @override
  Widget build(BuildContext context) {
    final blocked =
        widget.session.repairPending ||
        widget.session.blockedMessage != null &&
            widget.session.blockedMessage != legacyMissingRowMessage;
    return Scaffold(
      appBar: AppBar(title: const Text('同步与本地副本')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_busy)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: LinearProgressIndicator(),
                ),
              _statusCard(blocked),
              const SizedBox(height: 16),
              _conflictCard(),
              const SizedBox(height: 16),
              _replicaCard(),
              const SizedBox(height: 16),
              _card('完整快照数据预算', Icons.photo_library_outlined, [
                const SnapshotBudgetSelector(),
              ]),
              const SizedBox(height: 16),
              if (_report.isNotEmpty) ...[
                if (_structureReport case final report?)
                  StructureReportPanel(report: report),
                _card('操作结果', Icons.task_alt, [
                  SelectableText(_report, style: const TextStyle(fontSize: 13)),
                ]),
                const SizedBox(height: 16),
              ],
              ExpansionTile(
                key: const ValueKey('sync_technical_info'),
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  '技术信息（排查用）',
                  style: TextStyle(fontSize: 13.5),
                ),
                initiallyExpanded: widget.session.repairPending,
                children: [
                  _exceptionCard(blocked || _conflicts.isNotEmpty),
                  const SizedBox(height: 16),
                  _diagnostics(),
                ],
              ),
              if (widget.extra case final extra?) extra,
            ],
          ),
        ),
      ),
    );
  }
}
