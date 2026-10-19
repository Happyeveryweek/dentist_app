import 'dart:convert';
import 'package:flutter/material.dart';
import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'legacy_template_import_panel.dart';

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
  void _onSessionChanged() { _refresh(); }
  @override
  void dispose() {
    widget.session.removeStateListener(_onSessionChanged);
    super.dispose();
  }
  @override
  void initState() { super.initState(); widget.session.addStateListener(_onSessionChanged); _refresh(); }
  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final session = widget.session;
      _pending = (await session.repairScope()).length;
      _conflicts = await session.cache.rawQuery('SELECT c.*, o.command_type FROM app_local_conflicts c LEFT JOIN app_local_outbox o ON c.operation_id = o.operation_id WHERE c.resolution IS NULL');
      final state = await session.cache.query('app_local_sync_state');
      _lastSuccess = state.isEmpty ? '尚无记录' : '${state.single['last_success_at'] ?? '尚无记录'}';
      _statusError = null;
    } catch (_) { _statusError = '副本状态无法读取，禁止覆盖；请到数据库结构检测查看。'; }
    finally { _refreshing = false; }
    if (mounted) setState(() {});
  }
  final _encoder = const JsonEncoder.withIndent('  ');
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _report = '操作未完成：$error';
    }
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _differences() async {
    final db = widget.session.cache;
    _technicalReport = _encoder.convert({
      'database_uuid': widget.session.databaseUuid,
      'device_id': widget.session.deviceId,
      'tasks': await widget.session.repairScope(),
      'rejected_history': await db.query('app_local_outbox',
          where: "status = 'rejected' AND local_applied = 0"),
      'conflicts':
          await db.query('app_local_conflicts', where: 'resolution IS NULL'),
      'repairs':
          await db.query('app_local_repairs', where: "phase != 'completed'")
    });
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
                                    title: Text(
                                        '${row['command_type']} ${row['operation_id']}'),
                                    subtitle:
                                        Text('${row['error_code'] ?? ""}'),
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
    final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title:
                    Text(action == 'discard' ? '放弃本批本地修改，重新获取主库数据' : '保留输入，修改后重新提交'),
                content: SizedBox(
                    width: 640,
                    child: SingleChildScrollView(
                        child: SelectableText(
                            '共 ${tasks.length} 条，以下全部进入恢复范围。服务器已提交的操作会保留。\n${_encoder.convert(tasks.map((r) => {
                                  'operation_id': r['operation_id'],
                                  'command_type': r['command_type'],
                                  'status': r['status'],
                                }).toList())}'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('确认整个批次'))
                ]));
    if (confirm != true) return;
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
        final controller = TextEditingController(
            text: _encoder.convert((jsonDecode(task['payload_json'] as String)
                as Map)['payload']));
        final choice = await showDialog<String>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
                    title: Text('审阅草稿 $operation'),
                    content: SizedBox(
                        width: 680,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              const Text(
                                  '只修改业务字段；不要修改引用、协议和图片哈希。账号及配置意图请放弃后从原页面重新提交。取消会保留恢复状态，稍后可继续。'),
                              TextField(
                                  controller: controller,
                                  maxLines: null,
                                  decoration: const InputDecoration(
                                      labelText: '完整草稿 JSON')),
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, 'cancel'),
                          child: const Text('稍后继续')),
                      TextButton(
                          onPressed: () => Navigator.pop(context, 'discard'),
                          child: const Text('放弃此草稿')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, 'keep'),
                          child: const Text('确认编辑后的草稿'))
                    ]));
        final text = controller.text;
        // Dispose after the route's closing animation releases its TextField.
        Future<void>.delayed(
            const Duration(milliseconds: 400), controller.dispose);
        if (choice == 'cancel' || choice == null) {
          _report = '恢复草稿保留，可继续未完成恢复';
          return;
        }
        decisions[operation] = choice == 'discard'
            ? null
            : Map<String, Object?>.from(jsonDecode(text) as Map);
      }
      await session.rebuildRepair(id, decisions);
    }
    await _differences();
  }

  Future<void> _download() async {
    final approved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('重新下载 MySQL 专属副本'),
      content: SelectableText('目标副本：${widget.session.cache.path}\n用当前主库完整数据更新此专属副本，不影响独立 SQLite。存在待回传任务或未完成恢复时拒绝覆盖；此操作不修复缺表。'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认重新下载'))]));
    if (approved != true) return;
    await widget.session.downloadPrimarySnapshot();
    _report = 'MySQL 专属副本下载完成。';
  }
  Widget _card(String title, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 20), child: Padding(padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 12), ...children])));
  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final blocked = _conflicts.isNotEmpty || session.repairPending || session.blockedMessage != null;
    return Scaffold(appBar: AppBar(title: const Text('同步与本地副本')),
      body: Align(alignment: Alignment.topCenter, child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          if (_busy) const LinearProgressIndicator(),
          _card('当前同步状态', [
            Text(SyncRuntime.instance.configurationRequiresRestart ? '配置已保存，等待完整重启'
              : blocked ? '同步受阻，请处理下方异常' : session.offline ? '正在使用离线专属副本' : 'MySQL 在线'),
            Text('待回传：$_pending 条；最近成功：$_lastSuccess'),
            Text(session.blockedMessage ?? SyncRuntime.instance.lastMessage),
            if (_statusError != null) Text(_statusError ?? ''),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              FilledButton.icon(icon: const Icon(Icons.sync), label: const Text('立即同步'),
                onPressed: _busy ? null : () => _run(() async {
                  final result = await SyncRuntime.instance.synchronize(); _report = result.message;
                })),
              OutlinedButton(onPressed: _busy ? null : () => _run(_refresh), child: const Text('刷新状态'))]),
            const Text('立即同步先回传本地任务，再获取主库更新。离线时尽量避免录入，必要输入会持久保存。'),
          ]),
          _card('MySQL 专属 SQLite 副本', [SelectableText(session.cache.path),
            const Text('此文件由系统管理，供离线读取和任务回传；与独立 SQLite 无关。'),
            Align(alignment: Alignment.centerLeft, child: OutlinedButton(
              onPressed: _busy || _statusError != null ? null : () => _run(_download),
              child: const Text('重新下载 MySQL 专属副本')))]),
          _card('异常处理', [
            if (!blocked && _statusError == null) const Text('当前无需处理。待回传任务不等于冲突。'),
            for (final conflict in _conflicts) ListTile(
              title: Text('${_module(conflict['command_type'])}：${conflict['operation_id']}'),
              subtitle: Text('发生时间：${conflict['detected_at']}\n原因：${_reason(conflict['error_code'])}')),
            if (blocked) ...[
              const Text('以下处理针对整个待处理批次，包含没有冲突的任务。确认前将列出影响范围，草稿和图片会保留。'),
              Wrap(spacing: 12, runSpacing: 12, children: [
                TextButton(onPressed: _busy ? null : () => _run(_selectRejectedDrafts), child: const Text('选择需要保留的失败草稿')),
                OutlinedButton(onPressed: _busy ? null : () => _run(() => _repair('reedit')), child: const Text('保留输入，修改后重新提交')),
                TextButton(onPressed: _busy ? null : () => _run(() => _repair('discard')), child: const Text('放弃本批本地修改，重新获取主库数据')),
                if (session.repairPending) FilledButton(onPressed: _busy ? null : () => _run(_continueRepair), child: const Text('继续上次未完成的处理'))]),
            ],
          ]),
          if (_report.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: SelectableText(_report)),
          ExpansionTile(title: const Text('详细信息'), children: [
            SelectableText('主库 UUID：${session.databaseUuid}\n设备 ID：${session.deviceId}'),
            TextButton(onPressed: _busy ? null : () => _run(_differences), child: const Text('读取完整诊断报告')),
            if (_technicalReport.isNotEmpty) SelectableText(_technicalReport)]),
          ExpansionTile(title: const Text('高级工具'), subtitle: const Text('旧治疗方案、医嘱 JSON 导入'),
            children: [LegacyTemplateImportPanel(session: session)]),
          if (widget.extra != null) widget.extra as Widget,
        ]))));
  }
  String _module(Object? command) {
    final prefix = command?.toString().split('.').first;
    return const <String, String>{'patient':'患者','appointment':'预约','financial':'财务',
      'purchase':'采购','material':'材料','patient_material':'患者材料','material_image':'患者图片',
      'medical_record':'病历','record_template':'病历模板','clinical_text_template':'文本模板','user':'用户'}[prefix] ?? '记录';
  }
  String _reason(Object? code) => switch (code) {
    'version_conflict' => '该记录已在另一设备变更，需要核对后重新提交',
    'permission_denied' => '当前账号没有执行该操作的权限',
    'schema_mismatch' => '数据库结构与同步协议不匹配',
    _ => '提交未完成（$code），请展开详细信息核对'
  };
}
