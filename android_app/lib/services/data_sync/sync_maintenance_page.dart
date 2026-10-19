import 'dart:convert';
import 'package:flutter/material.dart';
import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'sync_structure_inspector.dart';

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
  String _report = '恢复会冻结整个待处理批次，包括没有冲突的独立任务。草稿和图片保留。';
  final _encoder = const JsonEncoder.withIndent('  ');
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _report = '操作未完成：$error';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _differences() async {
    final db = widget.session.cache;
    _report = _encoder.convert({
      'database_uuid': widget.session.databaseUuid,
      'device_id': widget.session.deviceId,
      'tasks': await widget.session.repairScope(),
      'rejected_history': await db.query(
        'app_local_outbox',
        where: "status = 'rejected' AND local_applied = 0",
      ),
      'conflicts': await db.query(
        'app_local_conflicts',
        where: 'resolution IS NULL',
      ),
      'repairs': await db.query(
        'app_local_repairs',
        where: "phase != 'completed'",
      ),
    });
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
                              title: Text(
                                '${row['command_type']} ${row['operation_id']}',
                              ),
                              subtitle: Text('${row['error_code'] ?? ""}'),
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
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(action == 'discard' ? '确认整批放弃本地未提交意图' : '确认冻结整批并重新编辑'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: SelectableText(
                  '共 ${tasks.length} 条，以下全部进入恢复范围。服务器已提交的操作会保留。\n${_encoder.convert(tasks.map((r) => {'operation_id': r['operation_id'], 'command_type': r['command_type'], 'status': r['status']}).toList())}',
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
                child: const Text('确认整个批次'),
              ),
            ],
          ),
    );
    if (confirm != true) return;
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
        final controller = TextEditingController(
          text: _encoder.convert(
            (jsonDecode(task['payload_json'] as String) as Map)['payload'],
          ),
        );
        final choice = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder:
              (context) => AlertDialog(
                title: Text('审阅草稿 $operation'),
                content: SizedBox(
                  width: 680,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          '只修改业务字段；不要修改引用、协议和图片哈希。账号及配置意图请放弃后从原页面重新提交。取消会保留恢复状态，稍后可继续。',
                        ),
                        TextField(
                          controller: controller,
                          maxLines: null,
                          decoration: const InputDecoration(
                            labelText: '完整草稿 JSON',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, 'cancel'),
                    child: const Text('稍后继续'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, 'discard'),
                    child: const Text('放弃此草稿'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, 'keep'),
                    child: const Text('确认编辑后的草稿'),
                  ),
                ],
              ),
        );
        final text = controller.text;
        // Dispose after the route's closing animation releases its TextField.
        Future<void>.delayed(
          const Duration(milliseconds: 400),
          controller.dispose,
        );
        if (choice == 'cancel' || choice == null) {
          _report = '恢复草稿保留，可继续未完成恢复';
          return;
        }
        decisions[operation] =
            choice == 'discard'
                ? null
                : Map<String, Object?>.from(jsonDecode(text) as Map);
      }
      await session.rebuildRepair(id, decisions);
    }
    await _differences();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('同步维护')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_busy) const LinearProgressIndicator(),
        Text(
          '数据库：${widget.session.databaseUuid}\n${SyncRuntime.instance.lastMessage}',
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: _busy ? null : () => _run(_selectRejectedDrafts),
              child: const Text('选择加入恢复的失败草稿'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run(_differences),
              child: const Text('查看冲突与整个批次'),
            ),
            TextButton(
              onPressed:
                  _busy
                      ? null
                      : () => _run(() async {
                        final issues = await SyncStructureInspector(
                          widget.session.registry,
                        ).inspectSqlite(widget.session.cache, replica: true);
                        _report =
                            issues.isEmpty
                                ? '副本只读结构检测通过，未修改任何表或数据'
                                : issues.join('\n');
                      }),
              child: const Text('只读重新检测副本结构'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run(() => _repair('discard')),
              child: const Text('整批放弃未提交意图'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run(() => _repair('reedit')),
              child: const Text('编辑后重建整个批次'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _run(_continueRepair),
              child: const Text('继续未完成恢复'),
            ),
          ],
        ),
        SelectableText(_report),
        if (widget.extra != null) widget.extra as Widget,
      ],
    ),
  );
}
