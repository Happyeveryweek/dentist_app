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
    final colors = Theme.of(context).colorScheme;
    final value = _value;
    final message = _message;
    return Column(
      key: const ValueKey('snapshot_budget_selector'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value == null)
          const Text('读取中…', style: TextStyle(fontSize: 12))
        else
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: .5),
              ),
              borderRadius: BorderRadius.circular(9),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
                final columns = constraints.maxWidth / scale < 260 ? 3 : 5;
                final width =
                    (constraints.maxWidth - (columns - 1) * 4) / columns;
                return Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final budget in SnapshotBudget.values)
                      SizedBox(
                        width: width,
                        child: TextButton(
                          onPressed:
                              widget.enabled && !_saving
                                  ? () => _select(budget)
                                  : null,
                          style: TextButton.styleFrom(
                            backgroundColor:
                                value == budget
                                    ? colors.surface
                                    : Colors.transparent,
                            foregroundColor:
                                value == budget
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                            disabledForegroundColor: colors.onSurface
                                .withValues(alpha: .38),
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          child: Text(
                            budget.label,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        const SizedBox(height: 12),
        Text(
          '预算内连同原图一起下载；超出预算时保留缩略图，查看原图时再联网取回。',
          style: TextStyle(
            fontSize: 12,
            height: 1.7,
            color: colors.onSurfaceVariant,
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
