import 'package:flutter/material.dart';

import 'auto_sync_settings.dart';

/// 设置页「在线自动同步」选项：30 秒 / 1 分钟（默认）/ 5 分钟 / 关闭。
/// 选中即保存并立即生效。只在 MySQL 主库模式下由调用方显示。两端共用，Windows 为准。
class AutoSyncIntervalSelector extends StatefulWidget {
  const AutoSyncIntervalSelector({super.key, this.enabled = true});

  final bool enabled;

  @override
  State<AutoSyncIntervalSelector> createState() =>
      _AutoSyncIntervalSelectorState();
}

class _AutoSyncIntervalSelectorState extends State<AutoSyncIntervalSelector> {
  AutoSyncInterval? _value;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    AutoSyncSettings.load().then((v) {
      if (mounted) setState(() => _value = v);
    });
  }

  Future<void> _select(AutoSyncInterval value) async {
    if (_saving || value == _value) return;
    final previous = _value;
    setState(() {
      _value = value;
      _saving = true;
      _message = null;
    });
    try {
      await AutoSyncSettings.save(value);
      _message =
          value == AutoSyncInterval.off ? '已关闭在线自动同步' : '已保存，立即生效';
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
      key: const ValueKey('auto_sync_interval_selector'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '在线时按周期从主库拉取增量（含其他设备的修改和删除）。回到前台时也会立即同步一次。',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 12),
        if (value == null)
          const LinearProgressIndicator()
        else
          SegmentedButton<AutoSyncInterval>(
            showSelectedIcon: false,
            segments: [
              for (final v in AutoSyncInterval.values)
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