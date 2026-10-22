import 'package:flutter/material.dart';
import '../../widgets/confirm_dialogs.dart';
import 'patient_sync_session.dart';
import 'sync_runtime.dart';

/// 仅在设置页展示，不参与全局同步受阻横幅。
class MissingSyncRowsPanel extends StatefulWidget {
  const MissingSyncRowsPanel({
    super.key,
    required this.session,
    this.enabled = true,
    this.onResolved,
  });
  final PatientSyncSession session;
  final bool enabled;
  final ValueChanged<String>? onResolved;
  @override
  State<MissingSyncRowsPanel> createState() => _MissingSyncRowsPanelState();
}

class _MissingSyncRowsPanelState extends State<MissingSyncRowsPanel> {
  List<MissingSyncRow> _rows = [];
  String? _error;
  bool _admin = false;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    widget.session.addStateListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.session.removeStateListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.session.listMissingRows();
      var admin = false;
      if (rows.isNotEmpty) {
        final users = await widget.session.cache.query(
          'users',
          columns: ['role'],
          where: 'id = ?',
          whereArgs: [widget.session.actorUserId],
        );
        admin = users.length == 1 && users.single['role'] == 'admin';
      }
      if (mounted) {
        setState(() {
          _rows = rows;
          _admin = admin;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = '缺失记录状态读取失败，请刷新状态后重试。');
    }
  }

  Future<void> _resolve() async {
    final rows = List<MissingSyncRow>.of(_rows);
    final actor = widget.session.actorUserId;
    final approved = await DeleteConfirmDialogManager.show(
      context,
      title: '确认删除无业务行的版本索引？',
      message:
          '将删除设置页列出的 ${rows.length} 条无业务行的版本索引，不会删除业务数据，不保留删除标记。\n\n'
          '其他设备请重新下载完整副本。若需保留业务数据，请取消并先恢复业务行。',
      confirmText: '删除',
    );
    if (!approved || !mounted) return;
    if (!identical(SyncRuntime.instance.session, widget.session) ||
        actor != widget.session.actorUserId ||
        SyncRuntime.instance.configurationRequiresRestart) {
      setState(() => _error = '账号或主库连接已变化，请重新打开页面。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? failure;
    try {
      await widget.session.deleteMissingIndexes(rows);
      widget.onResolved?.call('已删除 ${rows.length} 条无业务行的版本索引；请在各设备重新下载完整副本。');
    } catch (error) {
      failure = '版本索引删除未完成：$error';
    }
    await _load();
    if (mounted) {
      setState(() {
        _busy = false;
        if (failure != null) _error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_rows.isEmpty && _error == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_rows.isNotEmpty) ...[
          Text(
            '有 ${_rows.length} 条同步版本记录找不到对应业务行',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'MySQL 同步版本表 app_sync_row_state 中有这些 ID 的版本记录，状态仍为“未删除”；但对应业务表中没有相同 ID 的数据行。\n这属于版本索引与业务数据不一致，不是本机修改与主库修改冲突。其他正常数据仍可增量／全量同步和查看。\n若业务数据确已删除，可由管理员删除对应的版本索引；若需保留数据，请先恢复主库业务行。',
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final row in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SelectableText(row.label),
                  ),
              ],
            ),
          ),
          if (_admin)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: widget.enabled && !_busy ? _resolve : null,
                child: const Text('删除无业务行的版本索引'),
              ),
            )
          else
            const Text('请管理员核对后删除无业务行的版本索引。'),
          const SizedBox(height: 16),
        ],
        if (_error case final error?)
          Text(error, style: TextStyle(color: colors.error)),
      ],
    );
  }
}
