import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;
import '../../features/settings/widgets/data_settings_widgets.dart';
import '../../theme/theme_context_extensions.dart';
import '../../widgets/success_toast.dart';
import 'auto_sync_settings.dart';
import 'patient_sync_session.dart';
import 'snapshot_budget_selector.dart';
import 'sync_conflict_panel.dart';
import 'sync_missing_rows_panel.dart';
import 'sync_runtime.dart';
import 'emergency_offline_panel.dart';
import 'sync_protocol.dart';
import 'sync_maintenance_widgets.dart';
import 'sync_session_factory.dart';
import 'sync_configuration.dart';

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
      // 来源标签不可用时仍显示当前会话的真实副本文件及路径。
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
          _replicaBytes = file.existsSync() ? file.lengthSync() : null;
        } catch (_) {
          _replicaBytes = null;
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

  Future<void> _run(Future<void> Function() action,
      {bool allowStatusError = false}) async {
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
    final rejected = await db.query('app_local_outbox',
        where: "status = 'rejected' AND local_applied = 0",
        orderBy: 'local_seq');
    final repairs =
        await db.query('app_local_repairs', where: "phase != 'completed'");
    final lines = <String>[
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

  Future<void> _initializeReplica() async {
    final initialIssue = _sessionIssue;
    if (initialIssue != null) {
      throw SyncProtocolException('not_ready', initialIssue);
    }
    final approved = await showSyncMaintenanceConfirmation(context,
        title: '初始化本机副本',
        subtitle: '以当前 MySQL 数据重新建立这台电脑的副本。',
        icon: Icons.restart_alt,
        dangerous: true,
        source: _sourceName ?? '当前配置的 MySQL 主库',
        description: '本机未上传修改、冲突记录及编辑／恢复草稿将永久丢弃，不会上传至 MySQL。',
        confirmLabel: '确认初始化',
        notes: const [
          '先下载并校验新副本，成功后清理旧文件；失败时保留原副本。',
          '仅初始化当前电脑的 SQLite 副本，MySQL 主库不会被修改。',
          '完成后需要关闭并重新启动应用。'
        ]);
    if (approved != true || !mounted) return;
    final issue = _sessionIssue;
    if (issue != null) throw SyncProtocolException('not_ready', issue);
    final result = await widget.session.initializeReplica(confirmed: true);
    _report = result.message;
  }

  Future<void> _download() async {
    final approved = await showSyncMaintenanceConfirmation(context,
        title: '重新下载 MySQL 专属副本',
        subtitle: '从当前 MySQL 主库获取完整数据。',
        icon: Icons.cloud_download_outlined,
        source: _sourceName ?? '当前配置的 MySQL 主库',
        description: '须先处理本机待回传修改、冲突和未完成恢复。下载失败时保留原副本，副本位置和名称保持不变。',
        confirmLabel: '确认重新下载');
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
          padding: const EdgeInsets.all(SyncMaintenanceMetrics.panelPadding),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DataSettingsHeading(title: title, icon: icon, trailing: trailing),
            const SizedBox(height: DataSettingsMetrics.sectionGap),
            ...children,
          ]));

  (String, DataSettingsBadgeStatus) _status(bool blocked) {
    if (_loading) return ('正在读取', DataSettingsBadgeStatus.neutral);
    if (SyncRuntime.instance.configurationRequiresRestart) {
      return ('等待重启', DataSettingsBadgeStatus.warning);
    }
    if (_statusError != null) return ('状态不可用', DataSettingsBadgeStatus.error);
    if (_sessionIssue != null) {
      return ('暂不可操作', DataSettingsBadgeStatus.warning);
    }
    if (blocked) return ('同步受阻', DataSettingsBadgeStatus.error);
    return widget.session.offline
        ? ('离线使用中', DataSettingsBadgeStatus.warning)
        : ('MySQL 在线', DataSettingsBadgeStatus.success);
  }

  Widget _pageHeading(bool blocked) {
    final (status, tone) = _status(blocked);
    final title =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const Text('同步与本地副本',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
            DataSettingsBadge(status, status: tone),
          ]),
      const SizedBox(height: 6),
      Text('连接主库，保持这台电脑的数据与诊所同步。',
          style: TextStyle(fontSize: 13, color: context.tokens.textMuted)),
    ]);
    final actions = Wrap(spacing: 10, runSpacing: 10, children: [
      SyncMaintenanceAction(
          label: '刷新状态',
          icon: Icons.refresh,
          onPressed: _busy || _refreshing || _sessionIssue != null
              ? null
              : () => _refresh(inspectPrimary: true)),
      SyncMaintenanceAction(
          label: '立即同步',
          icon: Icons.sync,
          primary: true,
          onPressed: !_ready || widget.session.repairPending
              ? null
              : () => _run(() async {
                    final result = await widget.session.synchronize();
                    _report = result.message;
                  })),
    ]);
    return LayoutBuilder(builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth / scale <
          SyncMaintenanceMetrics.operationsWidth) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              const SizedBox(height: 16),
              Align(alignment: Alignment.centerRight, child: actions)
            ]);
      }
      return Row(children: [
        Expanded(child: title),
        const SizedBox(width: 20),
        actions
      ]);
    });
  }

  Widget _summary() {
    final unknown = _loading || _statusError != null;
    final date = DateTime.tryParse(_lastSuccess);
    final time =
        date == null ? _lastSuccess : DateFormat('HH:mm:ss').format(date);
    final day =
        date == null ? '尚无成功同步记录' : DateFormat('yyyy-MM-dd').format(date);
    final metrics = [
      SyncMaintenanceMetric(
          label: '上次同步',
          icon: Icons.schedule,
          value: unknown ? '待确认' : time,
          caption: unknown ? '正在核对副本状态' : day),
      SyncMaintenanceMetric(
          label: '待上传修改',
          icon: Icons.upload_outlined,
          value: unknown ? '待确认' : '$_pending 条',
          caption: '尚未上传至 MySQL 的本机修改',
          onTap: _showHandling),
      SyncMaintenanceMetric(
          label: '数据冲突',
          icon: Icons.shield_outlined,
          value: unknown ? '待确认' : '${_conflicts.length} 项',
          caption: _conflicts.isEmpty ? '当前没有未解决的冲突' : '本机修改已保留，请核对处理',
          color: _conflicts.isEmpty ? null : context.tokens.error,
          onTap: _showHandling),
      SyncMaintenanceMetric(
          label: '本地副本',
          icon: Icons.storage_outlined,
          value: _replicaBytes == null ? '待确认' : _size(_replicaBytes ?? 0),
          caption: '当前电脑 · 系统管理'),
    ];
    return DataSettingsCard(
        key: const ValueKey('sync_overview'),
        padding: EdgeInsets.zero,
        child: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth /
              (MediaQuery.textScalerOf(context).scale(14) / 14);
          final count = width >= SyncMaintenanceMetrics.metricsWidth
              ? 4
              : width >= 330
                  ? 2
                  : 1;
          return Column(children: [
            for (var index = 0; index < metrics.length; index += count) ...[
              if (index > 0) Divider(height: 1, color: context.tokens.border),
              IntrinsicHeight(
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    for (var offset = 0;
                        offset < count && index + offset < metrics.length;
                        offset++) ...[
                      if (offset > 0)
                        VerticalDivider(
                            width: 1,
                            indent: 18,
                            endIndent: 18,
                            color: context.tokens.border),
                      Expanded(child: metrics[index + offset]),
                    ],
                  ])),
            ],
          ]);
        }));
  }

  bool get _hasHandling =>
      widget.session.repairPending ||
      widget.session.blockedMessage != null ||
      _conflicts.isNotEmpty ||
      _pending > 0 ||
      _rejectedDrafts > 0;

  void _showHandling() {
    final target = _handlingKey.currentContext;
    if (target == null) {
      AppToastManager.showSuccess(context, message: '当前没有需要处理的本机修改或冲突');
      return;
    }
    Scrollable.ensureVisible(target,
        duration: const Duration(milliseconds: 250), alignment: .1);
  }

  Widget _notice(bool blocked) {
    final message = _sessionIssue ??
        _statusError ??
        (widget.session.blockedMessage == legacyMissingRowMessage
            ? '主库存在无业务行的版本索引，请在下方核对处理。'
            : widget.session.blockedMessage) ??
        (widget.session.offline
            ? '主库暂时不可用，本地副本仍可读取。必要时可手动开启应急录入。'
            : '有 ${_conflicts.length} 项数据冲突需要核对，本机修改已保留。');
    return Container(
        key: const ValueKey('sync_status_notice'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: blocked || _statusError != null
                ? context.tokens.errorContainer.withValues(alpha: .45)
                : context.tokens.warningContainer.withValues(alpha: .6),
            borderRadius:
                BorderRadius.circular(context.tokens.smallBorderRadius),
            border: Border.all(color: context.tokens.border)),
        child: LayoutBuilder(builder: (context, constraints) {
          final note = DataSettingsNote(message, warning: true);
          if (!_hasHandling) return note;
          if (constraints.maxWidth < 500) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  note,
                  const SizedBox(height: 10),
                  SyncMaintenanceAction(label: '查看详情', onPressed: _showHandling)
                ]);
          }
          return Row(children: [
            Expanded(child: note),
            const SizedBox(width: 16),
            SyncMaintenanceAction(label: '查看详情', onPressed: _showHandling)
          ]);
        }));
  }

  String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(0)} KB';

  Future<void> _releaseOriginals() async {
    final approved = await showSyncMaintenanceConfirmation(context,
        title: '释放本机原图空间',
        subtitle: '保留业务数据和缩略图，不影响 MySQL 主库。',
        icon: Icons.photo_size_select_large,
        confirmLabel: '释放原图',
        description: '仅清理已同步的本机原图，保留未上传或有本机修改的图片。再次全屏查看已释放的原图时，需要联网取回。');
    if (!approved || !mounted) return;
    _assertCurrentSession();
    final released = await widget.session.releaseCachedOriginals();
    _report = released == 0
        ? '没有可释放的原图（未上传或有本机修改的图片会保留）。'
        : '已释放 $released 张原图的本机空间，查看时会联网取回。';
  }

  Widget _replicaCard() {
    final images = _images;
    final bytes = _replicaBytes;
    final imageBytes = images?.cachedBytes;
    final ratio = bytes != null && bytes > 0 && imageBytes != null
        ? (imageBytes / bytes).clamp(0.0, 1.0)
        : null;
    final recordBytes = bytes == null || imageBytes == null
        ? null
        : (bytes - imageBytes).clamp(0, bytes);
    return _card(
        '本机专属副本',
        Icons.storage_outlined,
        [
          Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: context.tokens.mutedBackground,
                  borderRadius:
                      BorderRadius.circular(context.tokens.smallBorderRadius),
                  border: Border.all(color: context.tokens.border)),
              child: Row(children: [
                Icon(Icons.insert_drive_file_outlined,
                    size: 29, color: context.tokens.primaryAccent),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(path.basename(widget.session.cache.path),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(
                          _sourceName == null
                              ? '来自当前配置的 MySQL 主库'
                              : '来自 MySQL 主库 · $_sourceName',
                          style: TextStyle(
                              fontSize: 11, color: context.tokens.textMuted)),
                    ])),
              ])),
          const SizedBox(height: 18),
          Wrap(spacing: 32, runSpacing: 12, children: [
            _replicaFact(
                '患者材料原图',
                images == null
                    ? '待确认'
                    : '${images.cached} / ${images.total} 张已下载'),
            _replicaFact(
                '原图占用空间', imageBytes == null ? '待确认' : _size(imageBytes)),
          ]),
          if (ratio != null && recordBytes != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 5,
                    color: context.tokens.primaryAccent.withValues(alpha: .65),
                    backgroundColor:
                        context.tokens.primaryAccent.withValues(alpha: .16))),
            const SizedBox(height: 8),
            Text(
                '原图 ${_size(imageBytes ?? 0)} · 业务数据与缩略图 ${_size(recordBytes)}',
                style:
                    TextStyle(fontSize: 11, color: context.tokens.textMuted)),
          ],
          const SizedBox(height: 12),
          Text('未下载的原图可在全屏查看时联网取回。',
              style: TextStyle(fontSize: 11, color: context.tokens.textMuted)),
          Divider(height: 28, color: context.tokens.border),
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 20,
              runSpacing: 8,
              children: [
                TextButton(
                    onPressed: () =>
                        setState(() => _pathExpanded = !_pathExpanded),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Text('查看文件位置', style: TextStyle(fontSize: 12)),
                      const SizedBox(width: 4),
                      Icon(
                          _pathExpanded ? Icons.expand_less : Icons.expand_more,
                          size: 16)
                    ])),
                TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: widget.session.cache.path));
                      if (mounted) {
                        AppToastManager.showSuccess(context,
                            message: '完整副本路径已复制');
                      }
                    },
                    icon: const Icon(Icons.copy_outlined, size: 15),
                    label: const Text('复制路径',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(fontSize: 12))),
              ]),
          if (_pathExpanded)
            Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: context.tokens.mutedBackground,
                    borderRadius: BorderRadius.circular(
                        context.tokens.smallBorderRadius)),
                child: SelectableText(widget.session.cache.path,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.7,
                        color: context.tokens.textMuted))),
        ],
        trailing: const DataSettingsBadge('系统管理'));
  }

  Widget _replicaFact(String label, String value) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
        const SizedBox(height: 5),
        Text(value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
      ]);

  Future<void> _explainSync() => showSyncMaintenanceConfirmation(context,
          title: '选择合适的同步方式',
          subtitle: '日常同步与副本维护的区别',
          icon: Icons.sync,
          confirmLabel: '知道了',
          showCancel: false,
          description: '立即同步／自动同步：先上传本机未同步的修改，再拉取 MySQL 自上次同步以来的变化，不会重新下载全部数据。',
          notes: const [
            '重新下载副本：获取主库完整数据。须先处理待回传修改、冲突及未完成恢复，继续使用原副本位置。',
            '初始化本机副本：明确丢弃本机未上传修改后，按主库重建全新副本，完成后必须完整重启。',
          ]).then((_) {});

  Widget _settingsPanel() {
    final current = AutoSyncInterval.values
        .where((value) => value.label == _autoSync)
        .firstOrNull;
    return _card(
        '同步设置',
        Icons.tune_outlined,
        [
          LayoutBuilder(builder: (context, constraints) {
            final label =
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('在线自动同步',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              const SizedBox(height: 4),
              Text('定期上传本机修改，拉取主库最新变化。',
                  style:
                      TextStyle(fontSize: 12, color: context.tokens.textMuted)),
            ]);
            final selector = Container(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                decoration: BoxDecoration(
                    color: context.tokens.mutedBackground,
                    border: Border.all(color: context.tokens.border),
                    borderRadius: BorderRadius.circular(9)),
                child: DropdownButtonHideUnderline(
                    child: DropdownButton<AutoSyncInterval>(
                        value: current,
                        hint: const Text('待确认'),
                        isDense: true,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 12, color: context.tokens.textPrimary),
                        items: [
                          for (final value in AutoSyncInterval.values)
                            DropdownMenuItem(
                                value: value,
                                child: Text(value == AutoSyncInterval.off
                                    ? '关闭'
                                    : '每 ${value.label}'))
                        ],
                        onChanged: _busy ||
                                _sessionIssue != null ||
                                current == null
                            ? null
                            : (value) async {
                                if (value == null || value == current) return;
                                try {
                                  await AutoSyncSettings.save(value);
                                  if (mounted) {
                                    setState(() => _autoSync = value.label);
                                  }
                                } catch (_) {
                                  if (mounted) {
                                    setState(() => _report = '自动同步设置保存失败，请重试。');
                                  }
                                }
                              })));
            if (constraints.maxWidth /
                    (MediaQuery.textScalerOf(context).scale(14) / 14) <
                360) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [label, const SizedBox(height: 12), selector]);
            }
            return Row(children: [
              Expanded(child: label),
              const SizedBox(width: 12),
              selector
            ]);
          }),
          Divider(height: 34, color: context.tokens.border),
          const Text('完整下载的数据预算',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
          const SizedBox(height: 12),
          SnapshotBudgetSelector(enabled: !_busy && _sessionIssue == null),
        ],
        trailing: TextButton(
            onPressed: _explainSync,
            child: const Text('了解同步方式',
                maxLines: 1, softWrap: false, style: TextStyle(fontSize: 12))));
  }

  Widget _contentPanels() => LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (constraints.maxWidth / scale < SyncMaintenanceMetrics.wideWidth) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _replicaCard(),
                const SizedBox(height: 20),
                _settingsPanel()
              ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              flex: 115,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(
                      minHeight: SyncMaintenanceMetrics.desktopPanelMinHeight),
                  child: _replicaCard())),
          const SizedBox(width: 20),
          Expanded(
              flex: 100,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(
                      minHeight: SyncMaintenanceMetrics.desktopPanelMinHeight),
                  child: _settingsPanel())),
        ]);
      });

  Widget _maintenance() {
    final cards = [
      SyncMaintenanceOperation(
          title: '释放原图空间',
          icon: Icons.photo_size_select_large,
          description: '保留业务数据、缩略图及未上传图片。再次查看已释放的原图时，需要联网。',
          actionLabel: '释放原图空间',
          onPressed: _ready && (_images?.cached ?? 0) > 0
              ? () => _run(_releaseOriginals)
              : null),
      SyncMaintenanceOperation(
          title: '重新下载副本',
          icon: Icons.cloud_download_outlined,
          description: '重新获取 MySQL 完整数据。须先处理待回传任务、冲突及未完成恢复。',
          actionLabel: '重新下载',
          onPressed: _canDownload ? () => _run(_download) : null),
      SyncMaintenanceOperation(
          title: '初始化本机副本',
          icon: Icons.restart_alt,
          dangerous: true,
          description: '丢弃本机未上传修改与冲突，按主库重建。完成后需关闭并重新启动应用。',
          actionLabel: '初始化副本',
          onPressed: _canInitialize
              ? () => _run(_initializeReplica, allowStatusError: true)
              : null),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('副本维护',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text('按需维护这台电脑的副本，不修改 MySQL 主库。',
          style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
      const SizedBox(height: 13),
      LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (constraints.maxWidth / scale <
            SyncMaintenanceMetrics.operationsWidth) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < cards.length; index++) ...[
                  if (index > 0) const SizedBox(height: 12),
                  cards[index]
                ],
              ]);
        }
        return IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var index = 0; index < cards.length; index++) ...[
            if (index > 0) const SizedBox(width: 16),
            Expanded(child: cards[index])
          ],
        ]));
      }),
    ]);
  }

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
          const DataSettingsNote(
              '只有明确开启应急录入才会产生离线待回传。在线请求结果不明时先核对，主库已保存的操作只更新副本。'),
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
      appBar: AppBar(
          title: Text('系统设置 / 同步与本地副本',
              style: TextStyle(fontSize: 13, color: context.tokens.textMuted))),
      body: SingleChildScrollView(
        child: Center(
            child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: SyncMaintenanceMetrics.maxWidth),
          child: Padding(
              padding: const EdgeInsets.all(DataSettingsMetrics.padding),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _pageHeading(blocked),
                    const SizedBox(height: 22),
                    _summary(),
                    const SizedBox(height: 20),
                    if (_busy) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 8),
                      Text('正在处理，请稍候…',
                          style: TextStyle(
                              fontSize: 12, color: context.tokens.textMuted)),
                      const SizedBox(height: 16),
                    ],
                    if (blocked ||
                        session.offline ||
                        _statusError != null ||
                        _sessionIssue != null ||
                        _conflicts.isNotEmpty ||
                        session.blockedMessage == legacyMissingRowMessage) ...[
                      _notice(blocked),
                      const SizedBox(height: 20),
                    ],
                    _contentPanels(),
                    const SizedBox(height: 24),
                    _maintenance(),
                    const SizedBox(height: 20),
                    EmergencyOfflinePanel(session: session, compact: true),
                    if (_hasHandling) ...[
                      const SizedBox(height: 20),
                      Container(key: _handlingKey, child: _conflictCard()),
                    ],
                    if (_report.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _card('操作结果', Icons.task_alt_rounded, [
                        SelectableText(_report,
                            style: TextStyle(
                                fontSize: 13,
                                color: context.tokens.textPrimary)),
                      ]),
                    ],
                    const SizedBox(height: 16),
                    ExpansionTile(
                        key: const ValueKey('sync_technical_info'),
                        tilePadding: EdgeInsets.zero,
                        title: Text('技术信息（排查用）',
                            style: TextStyle(
                                fontSize: 12, color: context.tokens.textMuted)),
                        initiallyExpanded: session.repairPending,
                        children: [
                          _exceptionCard(blocked || _conflicts.isNotEmpty),
                          const SizedBox(height: 20),
                          _diagnostics(),
                        ]),
                    if (widget.extra != null) ...[
                      const SizedBox(height: 20),
                      widget.extra as Widget,
                    ],
                  ])),
        )),
      ),
    );
  }
}
