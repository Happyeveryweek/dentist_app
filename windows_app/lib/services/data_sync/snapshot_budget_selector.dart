import 'package:flutter/material.dart';

import 'snapshot_budget_settings.dart';

/// 设置页「完整快照数据预算」：100M / 300M（默认）/ 500M / 1G / 5G。
/// 选中即保存，下次完整快照生效。只在 MySQL 主库模式下由调用方显示。两端共用，Windows 为准。
class SnapshotBudgetSelector extends StatefulWidget {
  const SnapshotBudgetSelector({super.key, this.enabled = true});

  final bool enabled;

  @override
  State<SnapshotBudgetSelector> createState() => _SnapshotBudgetSelectorState();
}

class _SnapshotBudgetSelectorState extends State<SnapshotBudgetSelector> {
  SnapshotBudget? _value;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    SnapshotBudgetSettings.load().then((v) {
      if (mounted) setState(() => _value = v);
    });
  }

  Future<void> _select(SnapshotBudget value) async {
    if (_saving || value == _value) return;
    final previous = _value;
    setState(() {
      _value = value;
      _saving = true;
      _message = null;
    });
    try {
      await SnapshotBudgetSettings.save(value);
      _message = '已保存，下次完整快照（首次下载或重新下载缓存）生效';
    } catch (e) {
      _value = previous;
      _message = '保存失败：$e';
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    final value = _value;
    return Column(
      key: const ValueKey('snapshot_budget_selector'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '完整快照总量在预算内时连同原图一起下载；超出时只下载缩略图，原图在全屏查看时联网取回。',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 12),
        if (value == null)
          const Text('读取中…', style: TextStyle(fontSize: 12))
        else
          SegmentedButton<SnapshotBudget>(
            showSelectedIcon: false,
            segments: [
              for (final v in SnapshotBudget.values)
                ButtonSegment(
                  value: v,
                  label: Text(v.label, style: const TextStyle(fontSize: 12)),
                ),
            ],
            selected: {value},
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onSelectionChanged:
                widget.enabled && !_saving ? (s) => _select(s.single) : null,
          ),
        if (_message != null) ...[
          const SizedBox(height: 8),
          Text(_message!, style: TextStyle(fontSize: 12, color: muted)),
        ],
      ],
    );
  }
}
