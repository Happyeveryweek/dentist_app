import 'package:flutter/material.dart';

import 'patient_sync_session.dart';

const _masterColor = Color(0xFFE8F0FE);
const _localColor = Color(0xFFFEF7E0);

/// 同步页「需要处理」卡片内容：冲突逐条中文说明，二选一。两端共用，Windows 为准。
/// [compact] 为 true（手机）时只列摘要，点「逐条处理」进入处理页；否则直接展开对比与按钮。
class SyncConflictPanel extends StatefulWidget {
  const SyncConflictPanel({
    super.key,
    required this.session,
    this.compact = false,
    this.enabled = true,
    this.onResolved,
  });

  final PatientSyncSession session;
  final bool compact;
  final bool enabled;
  final ValueChanged<String>? onResolved;

  @override
  State<SyncConflictPanel> createState() => _SyncConflictPanelState();
}

class _SyncConflictPanelState extends State<SyncConflictPanel> {
  List<SyncConflictItem>? _items;
  String? _error;
  bool _busy = false;
  int _seen = -1;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.session.addStateListener(_changed);
    _load();
  }

  @override
  void dispose() {
    widget.session.removeStateListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (widget.session.openConflicts != _seen) {
      _load();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _load() async {
    try {
      // 没有冲突时不读队列（常见情况，也避免无谓查询）。
      final items =
          widget.session.openConflicts == 0
              ? const <SyncConflictItem>[]
              : await widget.session.listOpenConflicts();
      if (!mounted) return;
      setState(() {
        _items = items;
        _seen = widget.session.openConflicts;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '冲突列表无法读取：$e');
    }
  }

  Future<void> _resolve(SyncConflictItem item, bool useMaster) async {
    setState(() => _busy = true);
    try {
      final result =
          useMaster
              ? await widget.session.resolveUseMaster(item.operationId)
              : await widget.session.resolveUseLocal(item.operationId);
      widget.onResolved?.call(result.message);
    } catch (e) {
      widget.onResolved?.call('处理未完成：$e');
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _openResolver() async {
    final items = _items;
    if (items == null || items.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => SyncConflictResolverPage(
              session: widget.session,
              onResolved: widget.onResolved,
            ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    if (_error != null) {
      return Text(
        _error!,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    if (items == null) return const LinearProgressIndicator();
    if (items.isEmpty) {
      final blocked = widget.session.blockedMessage;
      if (blocked != null && blocked != legacyMissingRowMessage ||
          widget.session.repairPending) {
        return Text(
          blocked ?? '有未完成的同步恢复，请继续处理。',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        );
      }
      return Row(
        children: [
          Icon(
            Icons.check_circle_outline,
            color: Colors.green.shade700,
            size: 20,
          ),
          const SizedBox(width: 8),
          const Expanded(child: Text('当前没有待处理的数据冲突')),
        ],
      );
    }
    return Column(
      key: const ValueKey('sync_conflict_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(),
        // 条目随数量增长，超过上限（桌面约 5 条/480px，手机 360px）后在卡片内滚动。
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.compact ? 360 : 480),
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: items.length > 3,
            child: SingleChildScrollView(
              controller: _scroll,
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in items)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE3E6EA)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${item.title}${item.table == 'patients' ? '的资料' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              item.reason,
                              if (item.differences.isNotEmpty)
                                '本机改了：${item.differences.map((d) => d.label).join('、')}',
                              if (item.waiting > 0)
                                '同一记录另有 ${item.waiting} 条修改在等待',
                            ].join(' · '),
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                          if (!widget.compact) ...[
                            ConflictDiffTable(item: item),
                            ConflictChoiceButtons(
                              item: item,
                              enabled: widget.enabled && !_busy,
                              onChoose:
                                  (useMaster) => _resolve(item, useMaster),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (widget.compact) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(
              onPressed: widget.enabled && !_busy ? _openResolver : null,
              child: const Text('逐条处理'),
            ),
          ),
        ],
      ],
    );
  }
}

/// 字段 | 主库的 | 本机的
class ConflictDiffTable extends StatelessWidget {
  const ConflictDiffTable({super.key, required this.item});

  final SyncConflictItem item;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final rows = item.differences;
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          item.remoteMissing
              ? '冲突检测时未取得主库业务行，无法对比字段；这不等于已确认删除。'
              : '本次修改没有可展示的字段对比，请核对上方原因。',
          style: TextStyle(fontSize: 12, color: muted),
        ),
      );
    }
    Widget cell(String text, Color? color) => Container(
      margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration:
          color == null
              ? null
              : BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
      child: Text(text, style: const TextStyle(fontSize: 12.5)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Table(
        columnWidths: const {0: IntrinsicColumnWidth()},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              for (final h in ['字段', 'MySQL 主库值（检测时）', '本机待上传值'])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 2,
                  ),
                  child: Text(
                    h,
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                ),
            ],
          ),
          for (final d in rows)
            TableRow(
              children: [
                cell(d.label, null),
                cell(item.remoteMissing ? '（未取得业务行）' : d.master, _masterColor),
                cell(d.local, _localColor),
              ],
            ),
        ],
      ),
    );
  }
}

class ConflictChoiceButtons extends StatelessWidget {
  const ConflictChoiceButtons({
    super.key,
    required this.item,
    required this.onChoose,
    this.enabled = true,
    this.vertical = false,
  });

  final SyncConflictItem item;
  final ValueChanged<bool> onChoose;
  final bool enabled;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final master = FilledButton.tonal(
      key: ValueKey('use_master_${item.operationId}'),
      onPressed: enabled ? () => onChoose(true) : null,
      child: Text(
        item.remoteMissing
            ? '放弃本机修改并重新拉取主库'
            : vertical
            ? '用主库的（放弃本机这次修改）'
            : '用主库的',
      ),
    );
    final local = FilledButton(
      key: ValueKey('use_local_${item.operationId}'),
      onPressed: enabled && !item.remoteMissing ? () => onChoose(false) : null,
      child: Text(vertical ? '用本机的（覆盖主库）' : '用本机的'),
    );
    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          master,
          const SizedBox(height: 8),
          local,
          if (item.remoteMissing)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '未取得主库业务行，不能直接覆盖；请先核对主库业务数据与同步版本记录。',
                style: TextStyle(fontSize: 12),
              ),
            ),
        ],
      );
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [master, local]);
  }
}

/// 手机端逐条处理页：处理冲突（1/N），底部选择保留哪一份。
class SyncConflictResolverPage extends StatefulWidget {
  const SyncConflictResolverPage({
    super.key,
    required this.session,
    this.onResolved,
  });

  final PatientSyncSession session;
  final ValueChanged<String>? onResolved;

  @override
  State<SyncConflictResolverPage> createState() =>
      _SyncConflictResolverPageState();
}

class _SyncConflictResolverPageState extends State<SyncConflictResolverPage> {
  List<SyncConflictItem>? _items;
  int _total = 0;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  Future<void> _load({bool first = false}) async {
    final items = await widget.session.listOpenConflicts();
    if (!mounted) return;
    if (items.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _items = items;
      if (first) _total = items.length;
    });
  }

  Future<void> _choose() async {
    final item = _items!.first;
    final choice = await showModalBottomSheet<bool>(
      context: context,
      builder:
          (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '选择保留哪一份',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  ConflictChoiceButtons(
                    item: item,
                    vertical: true,
                    onChoose: (useMaster) => Navigator.pop(context, useMaster),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('稍后再说'),
                  ),
                  const Text(
                    '只有涉及同一条记录的修改会等待；其他修改已继续上传。',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
    );
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final result =
          choice
              ? await widget.session.resolveUseMaster(item.operationId)
              : await widget.session.resolveUseLocal(item.operationId);
      _message = result.message;
      widget.onResolved?.call(result.message);
    } catch (e) {
      _message = '处理未完成：$e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final item = items == null || items.isEmpty ? null : items.first;
    final index =
        item == null ? 0 : (_total - items!.length + 1).clamp(1, _total);
    return Scaffold(
      appBar: AppBar(
        title: Text(item == null ? '处理冲突' : '处理冲突（$index/$_total）'),
      ),
      body:
          item == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${item.title}${item.table == 'patients' ? '的资料' : ''}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${item.reason}${item.detectedAt == null ? '' : ' · 发现于 ${item.detectedAt}'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          ConflictDiffTable(item: item),
                          const Text(
                            '仅列出本次提交中可展示的字段；未列出不代表其他字段一致。',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        _message!,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('conflict_choose'),
                    onPressed: _busy ? null : _choose,
                    child: const Text('选择保留哪一份'),
                  ),
                ],
              ),
    );
  }
}

/// 整批恢复「保留输入，修改后重新提交」的草稿审阅：按中文字段逐项编辑，不再显示 JSON。
/// 返回 'keep' 时 [payload] 的 fields 已按输入更新；'discard' 放弃；null 稍后继续。
Future<String?> reviewDraftDialog(
  BuildContext context, {
  required String title,
  required Map<String, Object?> payload,
}) async {
  final fields =
      payload['fields'] is Map
          ? Map<String, Object?>.from(payload['fields'] as Map)
          : <String, Object?>{};
  final editable = [
    for (final entry in fields.entries)
      if (entry.value == null ||
          entry.value is String ||
          entry.value is num ||
          entry.value is bool)
        if (!const {
          'id',
          'created_at',
          'updated_at',
          'name_pinyin',
          'name_initials',
          'address_pinyin',
          'password',
        }.contains(entry.key))
          entry.key,
  ];
  final controllers = {
    for (final key in editable)
      key: TextEditingController(
        text: fields[key] == null ? '' : '${fields[key]}',
      ),
  };
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder:
        (context) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '核对并修改本机这次输入的内容；关联记录和图片保持不变。选择「稍后继续」会保留恢复状态。',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  if (editable.isEmpty) const Text('这条修改没有可编辑的文字字段，可直接确认或放弃。'),
                  for (final key in editable)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextField(
                        controller: controllers[key],
                        decoration: InputDecoration(
                          labelText: syncFieldLabel(key),
                          isDense: true,
                        ),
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
              child: const Text('放弃这条修改'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'keep'),
              child: const Text('确认并重新提交'),
            ),
          ],
        ),
  );
  if (choice == 'keep') {
    for (final key in editable) {
      final text = controllers[key]!.text;
      final original = fields[key];
      fields[key] =
          original is int
              ? (int.tryParse(text.trim()) ?? original)
              : original is double
              ? (double.tryParse(text.trim()) ?? original)
              : original == null && text.isEmpty
              ? null
              : text;
    }
    payload['fields'] = fields;
  }
  Future<void>.delayed(const Duration(milliseconds: 400), () {
    for (final c in controllers.values) {
      c.dispose();
    }
  });
  return choice == 'cancel' ? null : choice;
}
