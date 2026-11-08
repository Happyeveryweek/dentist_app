import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:intl/intl.dart';
import '../../widgets/confirm_dialogs.dart';
import '../../widgets/toast_manager.dart';
import 'auto_sync_settings.dart';
import 'patient_sync_session.dart';
import 'snapshot_budget_selector.dart';
import 'sync_conflict_panel.dart';
import 'sync_missing_rows_panel.dart';
import 'sync_runtime.dart';
import 'emergency_offline_panel.dart';
import 'sync_protocol.dart';
import 'sync_structure_inspector.dart';
import 'structure_report.dart';
import 'structure_report_panel.dart';
import 'sync_maintenance_widgets.dart';
import 'sync_session_factory.dart';
import 'sync_configuration.dart';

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
  final approved = await showSyncMaintenanceSheet(
    context,
    title: '重新下载完整副本？',
    description:
        '从 MySQL 重新下载完整数据。须先处理本机待回传任务、冲突及未完成恢复；下载失败时保留原副本，副本位置和名称保持不变。',
    confirmLabel: '确认重新下载',
    icon: Icons.cloud_download_outlined,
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
  int? _replicaBytes;
  bool _pathExpanded = false;
  String? _sourceName;
  final _handlingKey = GlobalKey();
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
    _loadSourceName();
    _refresh(inspectPrimary: true);
  }

  bool _loading = true;
  Future<void> _loadSourceName() async {
    final directory = SyncSessionFactory.configDirectory;
    if (directory == null) return;
    try {
      final raw = await SyncConfigurationStore(directory).read();
      final mysql = raw?['mysql'];
      final name = mysql is Map ? mysql['database'] : null;
      if (raw?['mysql_database_uuid'] == widget.session.databaseUuid &&
          name is String &&
          name.trim().isNotEmpty &&
          mounted) {
        setState(() => _sourceName = name);
      }
    } catch (_) {
      // 来源标签不可用时仍保留当前会话的真实文件名与路径。
    }
  }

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
  // 初始化丢弃旧任务，仍核验当前登录会话，不沿用普通下载的任务保护。
  bool get _canInitialize =>
      !_busy && !_loading && !_refreshing && _sessionIssue == null;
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
          _replicaBytes = file.existsSync() ? file.lengthSync() : null;
        } catch (_) {
          _replicaBytes = null;
        }
        final rawTime = state.isEmpty ? null : state.single['last_success_at'];
        final lastSuccess =
            rawTime is String ? DateTime.tryParse(rawTime) : null;
        _lastSuccess =
            lastSuccess == null
                ? (rawTime == null ? '尚无记录' : '时间待确认')
                : DateFormat('yyyy-MM-dd HH:mm').format(lastSuccess);
        _statusError = null;
        // 本地统计先呈现；主库检查期间保留数值并继续禁用维护操作。
        _loading = false;
        if (mounted) setState(() {});
        if (inspectPrimary &&
            _sessionIssue == null &&
            !session.offline &&
            !session.repairPending) {
          inspectPrimary = false;
          await session.inspectMissingRows();
          _refreshAgain = true;
        }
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
    if (!SyncRuntime.instance.configurationRequiresRestart &&
        identical(SyncRuntime.instance.session, widget.session)) {
      await _refresh();
    }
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
      '待处理 ${tasks.length} 条，冲突 ${widget.session.openConflicts} 条，'
          '失败草稿 ${rejected.length} 条，未完成恢复 ${repairs.length} 个',
      if (tasks.isNotEmpty) '— 未完成操作（按实际结果标注） —',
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

  Future<void> _initializeReplica() async {
    final issue = _sessionIssue;
    if (issue != null) throw SyncProtocolException('not_ready', issue);
    final approved = await showSyncMaintenanceSheet(
      context,
      title: '初始化本机副本',
      subtitle: '以当前 MySQL 数据重新建立这台设备的副本。',
      source: _sourceName ?? '当前配置的 MySQL 主库',
      description: '本机未上传修改、冲突记录及编辑／恢复草稿将永久丢弃，不会上传至 MySQL。',
      confirmLabel: '确认初始化',
      icon: Icons.restart_alt,
      dangerous: true,
      notes: const [
        '先下载并校验新副本，成功后清理旧文件；失败时保留原副本。',
        '仅初始化当前设备的 SQLite 副本，MySQL 主库不会被修改。',
        '完成后需要关闭并重新启动应用。',
      ],
    );
    if (approved != true || !mounted) return;
    final checked = _sessionIssue;
    if (checked != null) throw SyncProtocolException('not_ready', checked);
    final result = await widget.session.initializeReplica(confirmed: true);
    _report = result.message;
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

  bool get _hasHandling =>
      widget.session.repairPending ||
      widget.session.blockedMessage != null ||
      _conflicts.isNotEmpty ||
      _pending > 0 ||
      _rejectedDrafts > 0;

  void _showHandling() {
    final target = _handlingKey.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  Widget _overviewMetric(
    String label,
    String value,
    String caption,
    IconData icon, {
    bool actionable = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: actionable ? _showHandling : null,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: colors.onSurfaceVariant),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            caption,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _statusCard(bool blocked) {
    final colors = Theme.of(context).colorScheme;
    final uncertain = _loading || _statusError != null;
    final restarting = SyncRuntime.instance.configurationRequiresRestart;
    final status =
        _loading
            ? '正在读取'
            : restarting
            ? '等待重启'
            : _statusError != null
            ? '状态不可用'
            : _sessionIssue != null
            ? '暂不可操作'
            : blocked
            ? '同步受阻'
            : widget.session.offline
            ? '离线使用中'
            : 'MySQL 在线';
    final headline =
        _loading
            ? '正在核对同步状态'
            : _statusError != null
            ? '无法读取本机状态'
            : restarting
            ? '需要重新启动应用'
            : _sessionIssue != null
            ? '请核对当前连接'
            : widget.session.offline
            ? '连接暂时中断'
            : _hasHandling
            ? '有修改需要核对'
            : '数据已同步';
    final date = DateTime.tryParse(_lastSuccess);
    final metrics = [
      _overviewMetric(
        '上次同步',
        uncertain
            ? '待确认'
            : date == null
            ? _lastSuccess
            : DateFormat('HH:mm').format(date),
        date == null ? '尚无成功记录' : DateFormat('yyyy-MM-dd').format(date),
        Icons.schedule,
      ),
      _overviewMetric(
        '待上传修改',
        uncertain ? '待确认' : '$_pending 条',
        '保留在当前设备',
        Icons.upload_outlined,
        actionable: true,
      ),
      _overviewMetric(
        '数据冲突',
        uncertain ? '待确认' : '${_conflicts.length} 项',
        _conflicts.isEmpty ? '当前没有未解决的冲突' : '输入已保留，请核对',
        Icons.shield_outlined,
        actionable: true,
      ),
      _overviewMetric(
        '本地副本',
        _replicaBytes == null ? '待确认' : _size(_replicaBytes ?? 0),
        '由系统管理',
        Icons.storage_outlined,
      ),
    ];
    return SyncMaintenancePanel(
      key: const ValueKey('sync_overview'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _sourceName == null
                      ? '当前连接 · MySQL 主库'
                      : '当前连接 · $_sourceName',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _badge(
                _refreshing && !_loading && _statusError == null
                    ? '正在更新'
                    : status,
                _statusError != null || blocked
                    ? colors.error
                    : widget.session.offline ||
                        restarting ||
                        _sessionIssue != null
                    ? _warning
                    : _success,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            headline,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          _note(
            widget.session.offline ? '本机数据仍可查看，恢复连接后可继续同步。' : '诊所最新数据，保存在当前设备。',
          ),
          Divider(
            height: 30,
            color: colors.outlineVariant.withValues(alpha: .5),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final count = constraints.maxWidth / scale < 235 ? 1 : 2;
              final width = (constraints.maxWidth - (count - 1) * 14) / count;
              return Wrap(
                spacing: 14,
                runSpacing: 16,
                children: [
                  for (final metric in metrics)
                    SizedBox(width: width, child: metric),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: SyncMaintenanceAction(
                  label: '立即同步',
                  icon: Icons.sync,
                  primary: true,
                  onPressed:
                      !_ready ||
                              widget.session.repairPending ||
                              widget.session.offline
                          ? null
                          : () => _run(() async {
                            final result = await widget.session.synchronize();
                            _report = result.message;
                          }),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: '刷新状态',
                onPressed:
                    _busy || _refreshing || _sessionIssue != null
                        ? null
                        : () => _refresh(inspectPrimary: true),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                style: IconButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusNotice() {
    final colors = Theme.of(context).colorScheme;
    final message =
        _sessionIssue ??
        _statusError ??
        widget.session.blockedMessage ??
        (_conflicts.isNotEmpty
            ? '有 ${_conflicts.length} 项冲突需要核对，本机修改已保留。'
            : '主库暂时不可用，必要时可手动开启应急离线录入。');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: .2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _note(message),
          if (_hasHandling)
            TextButton(onPressed: _showHandling, child: const Text('查看详情')),
        ],
      ),
    );
  }

  String _size(int bytes) =>
      bytes >= 1024 * 1024
          ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
          : '${(bytes / 1024).toStringAsFixed(0)} KB';

  Future<void> _releaseOriginals() async {
    final approved = await showSyncMaintenanceSheet(
      context,
      title: '释放本机原图空间',
      subtitle: '保留业务数据与缩略图，不影响 MySQL 主库。',
      icon: Icons.photo_size_select_large,
      confirmLabel: '释放原图',
      description: '仅清理已同步的本机原图，保留未上传或有本机修改的图片。再次全屏查看已释放的原图时，需要联网取回。',
    );
    if (!approved || !mounted) return;
    _assertCurrentSession();
    final released = await widget.session.releaseCachedOriginals();
    _report =
        released == 0
            ? '没有可释放的原图（未上传或有本机修改的图片会保留）。'
            : '已释放 $released 张原图的本机空间，查看时会联网取回。';
  }

  Widget _replicaCard() {
    final colors = Theme.of(context).colorScheme;
    final images = _images;
    final bytes = _replicaBytes;
    final imageBytes = images?.cachedBytes;
    final ratio =
        bytes != null && bytes > 0 && imageBytes != null
            ? (imageBytes / bytes).clamp(0.0, 1.0)
            : null;
    return SyncMaintenancePanel(
      title: '本机专属副本',
      icon: Icons.storage_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.insert_drive_file_outlined,
                  size: 25,
                  color: colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        path.basename(widget.session.cache.path),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _sourceName == null
                            ? '来自当前配置的 MySQL 主库'
                            : '来自 MySQL 主库 · $_sourceName',
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 20,
            runSpacing: 12,
            children: [
              _replicaFact(
                '患者材料原图',
                images == null
                    ? '待确认'
                    : '${images.cached} / ${images.total} 张已下载',
              ),
              _replicaFact(
                '原图占用空间',
                imageBytes == null ? '待确认' : _size(imageBytes),
              ),
            ],
          ),
          if (ratio != null) ...[
            const SizedBox(height: 13),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 5,
                color: colors.primary.withValues(alpha: .65),
                backgroundColor: colors.primary.withValues(alpha: .12),
              ),
            ),
          ],
          const SizedBox(height: 10),
          _note('未下载的原图可在全屏查看时联网取回。'),
          Divider(
            height: 24,
            color: colors.outlineVariant.withValues(alpha: .5),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              TextButton(
                onPressed: () => setState(() => _pathExpanded = !_pathExpanded),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('查看副本路径', style: TextStyle(fontSize: 12)),
                    const SizedBox(width: 4),
                    Icon(
                      _pathExpanded ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: widget.session.cache.path),
                  );
                  if (mounted) {
                    SuccessToastManager.show(context, message: '完整副本路径已复制');
                  }
                },
                icon: const Icon(Icons.copy_outlined, size: 15),
                label: const Text(
                  '复制路径',
                  style: TextStyle(fontSize: 12),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ],
          ),
          if (_pathExpanded)
            SelectableText(
              widget.session.cache.path,
              style: TextStyle(
                fontSize: 12,
                height: 1.8,
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _replicaFact(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _note(label),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
      ),
    ],
  );

  Future<void> _explainSync() async {
    await showSyncMaintenanceSheet(
      context,
      title: '选择合适的同步方式',
      icon: Icons.sync,
      confirmLabel: '知道了',
      showCancel: false,
      description: '立即同步／自动同步：先上传本机未同步的修改，再拉取 MySQL 自上次同步以来的变化，不会重新下载全部数据。',
      notes: const [
        '重新下载：完整获取主库数据，须先处理待回传任务、冲突及未完成恢复。',
        '初始化：明确丢弃本机修改后，按主库重建，完成后需关闭并重新启动应用。',
      ],
    );
  }

  Widget _settingsCard() {
    final colors = Theme.of(context).colorScheme;
    final current =
        AutoSyncInterval.values.where((v) => v.label == _autoSync).firstOrNull;
    return SyncMaintenancePanel(
      title: '同步设置',
      icon: Icons.tune,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final description = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '在线自动同步',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 4),
                  _note('定期上传本机修改，拉取最新变化。'),
                ],
              );
              final selector = Container(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLowest,
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: .5),
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<AutoSyncInterval>(
                    value: current,
                    isDense: true,
                    hint: const Text('待确认'),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(fontSize: 12),
                    items: [
                      for (final v in AutoSyncInterval.values)
                        DropdownMenuItem(
                          value: v,
                          child: Text(
                            v == AutoSyncInterval.off ? '关闭' : '每 ${v.label}',
                          ),
                        ),
                    ],
                    onChanged:
                        current == null || _busy || _sessionIssue != null
                            ? null
                            : (v) async {
                              if (v == null || v == current) return;
                              try {
                                await AutoSyncSettings.save(v);
                                if (mounted) {
                                  setState(() => _autoSync = v.label);
                                }
                              } catch (_) {
                                if (mounted) {
                                  setState(() => _report = '自动同步设置保存失败，请重试。');
                                }
                              }
                            },
                  ),
                ),
              );
              if (constraints.maxWidth /
                      (MediaQuery.textScalerOf(context).scale(14) / 14) <
                  290) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [description, const SizedBox(height: 10), selector],
                );
              }
              return Row(
                children: [
                  Expanded(child: description),
                  const SizedBox(width: 10),
                  selector,
                ],
              );
            },
          ),
          Divider(
            height: 30,
            color: colors.outlineVariant.withValues(alpha: .5),
          ),
          const Text(
            '完整下载的数据预算',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 12),
          SnapshotBudgetSelector(enabled: !_busy && _sessionIssue == null),
        ],
      ),
    );
  }

  ButtonStyle get _outlineStyle => OutlinedButton.styleFrom(
    minimumSize: const Size(132, 44),
    backgroundColor: Theme.of(context).colorScheme.surface,
    foregroundColor: Theme.of(context).colorScheme.primary,
    side: BorderSide(color: Theme.of(context).colorScheme.outline),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );

  Widget _maintenance() {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '副本维护',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        _note('按需维护当前设备的副本，不修改 MySQL 主库。'),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: .5),
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                SyncMaintenanceListAction(
                  title: '释放原图空间',
                  description: '保留缩略图与未上传图片，查看原图时联网取回',
                  icon: Icons.photo_size_select_large,
                  onPressed:
                      _ready && (_images?.cached ?? 0) > 0
                          ? () => _run(_releaseOriginals)
                          : null,
                ),
                Divider(
                  height: 1,
                  color: colors.outlineVariant.withValues(alpha: .5),
                ),
                SyncMaintenanceListAction(
                  title: '重新下载副本',
                  description: '完整获取主库数据，须先处理本机待回传任务',
                  icon: Icons.cloud_download_outlined,
                  onPressed: _canDownload ? () => _run(_download) : null,
                ),
                Divider(
                  height: 1,
                  color: colors.outlineVariant.withValues(alpha: .5),
                ),
                SyncMaintenanceListAction(
                  title: '初始化本机副本',
                  description: '丢弃本机修改，按主库重建，完成后需重启',
                  icon: Icons.restart_alt,
                  dangerous: true,
                  onPressed:
                      _canInitialize
                          ? () =>
                              _run(_initializeReplica, allowStatusError: true)
                          : null,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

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
          _note('只有明确开启应急录入才会产生离线待回传。在线请求结果不明时先核对，主库已保存的操作只更新副本。'),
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
    final colors = Theme.of(context).colorScheme;
    final blocked =
        widget.session.repairPending ||
        widget.session.blockedMessage != null &&
            widget.session.blockedMessage != legacyMissingRowMessage;
    return Scaffold(
      appBar: AppBar(
        title: const Text('同步与本地副本'),
        actions: [
          IconButton(
            onPressed: _explainSync,
            tooltip: '了解同步方式',
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: SyncMaintenanceMetrics.maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(
                  SyncMaintenanceMetrics.pagePadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_busy) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 12),
                    ],
                    _statusCard(blocked),
                    const SizedBox(height: 16),
                    if (blocked ||
                        _statusError != null ||
                        _sessionIssue != null ||
                        _conflicts.isNotEmpty ||
                        widget.session.offline ||
                        widget.session.blockedMessage ==
                            legacyMissingRowMessage) ...[
                      _statusNotice(),
                      const SizedBox(height: 16),
                    ],
                    _replicaCard(),
                    const SizedBox(height: 16),
                    _settingsCard(),
                    const SizedBox(height: 20),
                    _maintenance(),
                    const SizedBox(height: 16),
                    EmergencyOfflinePanel(
                      session: widget.session,
                      compact: true,
                    ),
                    if (_hasHandling) ...[
                      const SizedBox(height: 16),
                      Container(key: _handlingKey, child: _conflictCard()),
                    ],
                    if (_report.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      if (_structureReport case final report?)
                        StructureReportPanel(report: report),
                      _card('操作结果', Icons.task_alt, [
                        SelectableText(
                          _report,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 12),
                    ExpansionTile(
                      key: const ValueKey('sync_technical_info'),
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        '技术信息（排查用）',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      initiallyExpanded: widget.session.repairPending,
                      children: [
                        _exceptionCard(blocked || _conflicts.isNotEmpty),
                        const SizedBox(height: 16),
                        _diagnostics(),
                      ],
                    ),
                    if (widget.extra != null) ...[
                      const SizedBox(height: 16),
                      widget.extra as Widget,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
