import 'package:flutter/material.dart';

import '../models/dental_chart_data.dart';
import '../services/treatment_preset_store.dart';
import 'dental_cross_view.dart';

/// 点击十字图象限后弹出的选牙底部面板。返回编辑后的图表，取消返回 null。
class ToothPickerSheet extends StatefulWidget {
  final DentalChartData chart;
  final int chartNumber;
  final DentalQuadrant initialQuadrant;

  /// 为 false 时不显示「横线上的治疗项目」（预约牙位用）。
  final bool showTreatment;

  const ToothPickerSheet({
    super.key,
    required this.chart,
    required this.chartNumber,
    this.initialQuadrant = DentalQuadrant.topLeft,
    this.showTreatment = true,
  });

  static Future<DentalChartData?> show(
    BuildContext context, {
    required DentalChartData chart,
    required int chartNumber,
    DentalQuadrant initialQuadrant = DentalQuadrant.topLeft,
    bool showTreatment = true,
  }) {
    return showModalBottomSheet<DentalChartData>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (_) => ToothPickerSheet(
            chart: chart,
            chartNumber: chartNumber,
            initialQuadrant: initialQuadrant,
            showTreatment: showTreatment,
          ),
    );
  }

  @override
  State<ToothPickerSheet> createState() => _ToothPickerSheetState();
}

class _ToothPickerSheetState extends State<ToothPickerSheet> {
  static const _letters = ['A', 'B', 'C', 'D', 'E'];

  late DentalQuadrant _quadrant = widget.initialQuadrant;
  late final Map<DentalQuadrant, Set<int>> _digits;
  late final Map<DentalQuadrant, String> _extra;
  late final TextEditingController _treatment = TextEditingController(
    text: widget.chart.treatment,
  );
  final TextEditingController _extraController = TextEditingController();
  List<String> _presets = List.of(TreatmentPresetStore.builtIn);

  @override
  void initState() {
    super.initState();
    _digits = {};
    _extra = {};
    for (final q in DentalQuadrant.values) {
      final split = splitToothText(widget.chart.tooth(q));
      _digits[q] = split.digits;
      _extra[q] = split.extra;
    }
    _extraController.text = _extra[_quadrant] ?? '';
    TreatmentPresetStore.load().then((items) {
      if (mounted) setState(() => _presets = items);
    });
  }

  @override
  void dispose() {
    _treatment.dispose();
    _extraController.dispose();
    super.dispose();
  }

  void _switchQuadrant(DentalQuadrant q) {
    setState(() {
      _extra[_quadrant] = _extraController.text;
      _quadrant = q;
      _extraController.text = _extra[q] ?? '';
    });
  }

  DentalChartData _result() {
    _extra[_quadrant] = _extraController.text;
    return DentalChartData(
      teeth: {
        for (final q in DentalQuadrant.values)
          q: composeToothText(q, _digits[q]!, _extra[q] ?? ''),
      },
      treatment: _treatment.text.trim(),
    );
  }

  void _toggleLetter(String letter) {
    final text = _extraController.text;
    setState(() {
      _extraController.text =
          text.contains(letter) ? text.replaceAll(letter, '') : '$text$letter';
    });
  }

  void _applyPreset(String item) {
    final current = _treatment.text.trim();
    setState(() {
      _treatment.text =
          current.isEmpty
              ? item
              : (current.contains(item) ? current : '$current、$item');
    });
  }

  Future<void> _editPresets() async {
    final updated = await showDialog<List<String>>(
      context: context,
      builder: (_) => _PresetEditorDialog(initial: _presets),
    );
    if (updated == null) return;
    await TreatmentPresetStore.save(updated);
    if (mounted) {
      setState(() => _presets = TreatmentPresetStore.normalize(updated));
    }
  }

  @override
  Widget build(BuildContext context) {
    final order =
        _quadrant.isLeft ? [8, 7, 6, 5, 4, 3, 2, 1] : [1, 2, 3, 4, 5, 6, 7, 8];
    final selected = _digits[_quadrant]!;
    final idx = DentalQuadrant.values.indexOf(_quadrant);
    final isLast = idx == DentalQuadrant.values.length - 1;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFDADCE0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '图 ${widget.chartNumber} · 选择牙位',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: kDentalText,
                    ),
                  ),
                ),
                TextButton(
                  onPressed:
                      () => setState(() {
                        for (final q in DentalQuadrant.values) {
                          _digits[q] = {};
                          _extra[q] = '';
                        }
                        _extraController.clear();
                        _treatment.clear();
                      }),
                  child: const Text('清空'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final q in DentalQuadrant.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _Pill(
                        key: ValueKey('tab-${q.key}'),
                        label: q.label,
                        badge:
                            composeToothText(q, _digits[q]!, '').isEmpty
                                ? null
                                : composeToothText(q, _digits[q]!, ''),
                        selected: q == _quadrant,
                        onTap: () => _switchQuadrant(q),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final d in order)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: _Pill(
                        key: ValueKey('tooth-$d'),
                        label: '$d',
                        selected: selected.contains(d),
                        height: 42,
                        onTap:
                            () => setState(() {
                              selected.contains(d)
                                  ? selected.remove(d)
                                  : selected.add(d);
                            }),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              '乳牙 / 其他（可直接输入，如 E、残根）',
              style: TextStyle(fontSize: 12, color: kDentalSubText),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final l in _letters)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SizedBox(
                      width: 38,
                      child: _Pill(
                        label: l,
                        selected: _extraController.text.contains(l),
                        onTap: () => _toggleLetter(l),
                      ),
                    ),
                  ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('extra-input'),
                    controller: _extraController,
                    onChanged: (_) => setState(() {}),
                    decoration: _inputDecoration('自由输入'),
                  ),
                ),
              ],
            ),
            if (widget.showTreatment) ...[
              const SizedBox(height: 14),
              const Text(
                '横线上的治疗项目',
                style: TextStyle(fontSize: 12, color: kDentalSubText),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('treatment-input'),
                controller: _treatment,
                maxLines: 2,
                minLines: 1,
                decoration: _inputDecoration('例如：种植一期（左下6）'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final p in _presets)
                    ActionChip(
                      label: Text(p, style: const TextStyle(fontSize: 13)),
                      backgroundColor: const Color(0xFFF1F3F4),
                      side: BorderSide.none,
                      onPressed: () => _applyPreset(p),
                    ),
                  TextButton.icon(
                    key: const ValueKey('edit-presets'),
                    onPressed: _editPresets,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('编辑常用'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed:
                        idx == 0
                            ? null
                            : () =>
                                _switchQuadrant(DentalQuadrant.values[idx - 1]),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                    child: const Text('上一象限'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('picker-next'),
                    style: FilledButton.styleFrom(
                      backgroundColor: kDentalPrimary,
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed:
                        isLast
                            ? () => Navigator.pop(context, _result())
                            : () =>
                                _switchQuadrant(DentalQuadrant.values[idx + 1]),
                    child: Text(isLast ? '完成' : '下一象限'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                key: const ValueKey('picker-done'),
                onPressed: () => Navigator.pop(context, _result()),
                child: const Text('完成并关闭'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _inputDecoration(String hint) => InputDecoration(
  hintText: hint,
  isDense: true,
  filled: true,
  fillColor: const Color(0xFFF8F9FA),
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: Color(0xFFDADCE0)),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: Color(0xFFDADCE0)),
  ),
);

class _Pill extends StatelessWidget {
  final String label;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;
  final double height;

  const _Pill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
    this.height = 38,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? kDentalPrimary : const Color(0xFFF1F3F4),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Center(
            child: Text(
              badge == null ? label : '$label·$badge',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : kDentalText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PresetEditorDialog extends StatefulWidget {
  final List<String> initial;
  const _PresetEditorDialog({required this.initial});

  @override
  State<_PresetEditorDialog> createState() => _PresetEditorDialogState();
}

class _PresetEditorDialogState extends State<_PresetEditorDialog> {
  late final List<String> _items = List.of(widget.initial);
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    final v = _input.text.trim();
    if (v.isEmpty || _items.contains(v)) return;
    setState(() {
      _items.add(v);
      _input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑常用治疗项目'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (var i = 0; i < _items.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(_items[i]),
                      trailing: IconButton(
                        tooltip: '移除',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => setState(() => _items.removeAt(i)),
                      ),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('preset-input'),
                    controller: _input,
                    decoration: _inputDecoration('新增项目'),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                IconButton(
                  key: const ValueKey('preset-add'),
                  icon: const Icon(Icons.add_circle, color: kDentalPrimary),
                  onPressed: _add,
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed:
              () => setState(() {
                _items
                  ..clear()
                  ..addAll(TreatmentPresetStore.builtIn);
              }),
          child: const Text('恢复默认'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('preset-save'),
          onPressed: () => Navigator.pop(context, _items),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
