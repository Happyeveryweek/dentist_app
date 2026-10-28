import 'package:flutter/material.dart';

import '../models/dental_chart_data.dart';
import '../services/treatment_preset_store.dart';
import 'dental_quadrant_selector.dart';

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
    final colors = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final hasQuadrant = selected.isNotEmpty || _extraController.text.isNotEmpty;
    final hasContent =
        hasQuadrant ||
        _treatment.text.isNotEmpty ||
        _digits.values.any((v) => v.isNotEmpty) ||
        _extra.entries.any((e) => e.key != _quadrant && e.value.isNotEmpty);
    final secondaryStyle = OutlinedButton.styleFrom(
      foregroundColor: colors.onSurfaceVariant,
      backgroundColor: colors.surface,
      side: BorderSide(color: colors.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight:
              (media.size.height -
                  media.viewInsets.bottom -
                  media.padding.top) *
              0.86,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '图 ${widget.chartNumber} · 选择牙位',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('picker-close'),
                      tooltip: '关闭，不保存本次修改',
                      onPressed: () => Navigator.pop(context),
                      style: IconButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant,
                        backgroundColor: colors.surfaceContainerHighest,
                      ),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    key: const ValueKey('picker-content'),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DentalQuadrantSelector(
                          compact: true,
                          teeth: {
                            for (final q in DentalQuadrant.values)
                              q: composeToothText(
                                q,
                                _digits[q]!,
                                q == _quadrant
                                    ? _extraController.text
                                    : _extra[q] ?? '',
                              ),
                          },
                          selected: _quadrant,
                          onSelected: _switchQuadrant,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '点击象限切换 · 正在编辑${_quadrant.label}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final start in [0, 4])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                for (final d in order.skip(start).take(4))
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      child: _Pill(
                                        key: ValueKey('tooth-$d'),
                                        label: '$d',
                                        selected: selected.contains(d),
                                        height: 44,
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
                          ),
                        const SizedBox(height: 6),
                        Text(
                          '乳牙 / 其他牙位',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            for (final letter in _letters)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: _Pill(
                                    label: letter,
                                    selected: _extraController.text.contains(
                                      letter,
                                    ),
                                    onTap: () => _toggleLetter(letter),
                                  ),
                                ),
                              ),
                            Expanded(
                              flex: 3,
                              child: TextField(
                                key: const ValueKey('extra-input'),
                                controller: _extraController,
                                onChanged: (_) => setState(() {}),
                                decoration: _inputDecoration('如：残根'),
                              ),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            key: const ValueKey('clear-quadrant'),
                            style: secondaryStyle,
                            onPressed:
                                !hasQuadrant
                                    ? null
                                    : () => setState(() {
                                      _digits[_quadrant]?.clear();
                                      _extra[_quadrant] = '';
                                      _extraController.clear();
                                    }),
                            icon: const Icon(
                              Icons.backspace_outlined,
                              size: 16,
                            ),
                            label: const Text('清空本象限'),
                          ),
                        ),
                        if (widget.showTreatment) ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '治疗项目',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey('edit-presets'),
                                style: secondaryStyle,
                                onPressed: _editPresets,
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('编辑常用'),
                              ),
                            ],
                          ),
                          TextField(
                            key: const ValueKey('treatment-input'),
                            controller: _treatment,
                            onChanged: (_) => setState(() {}),
                            maxLines: 2,
                            minLines: 1,
                            decoration: _inputDecoration('例如：种植一期（左下6）'),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 0,
                            children: [
                              for (final preset in _presets)
                                ActionChip(
                                  label: Text(
                                    preset,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  backgroundColor:
                                      colors.surfaceContainerHighest,
                                  side: BorderSide.none,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  onPressed: () => _applyPreset(preset),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('clear-chart'),
                        style: secondaryStyle.copyWith(
                          minimumSize: const WidgetStatePropertyAll(
                            Size.fromHeight(48),
                          ),
                        ),
                        onPressed:
                            !hasContent
                                ? null
                                : () => setState(() {
                                  for (final q in DentalQuadrant.values) {
                                    _digits[q]?.clear();
                                    _extra[q] = '';
                                  }
                                  _extraController.clear();
                                  _treatment.clear();
                                }),
                        child: const Text('清空整图'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: const ValueKey('picker-done'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => Navigator.pop(context, _result()),
                        child: const Text('完成'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
  final bool selected;
  final VoidCallback onTap;
  final double height;

  const _Pill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.height = 38,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? colors.primary : colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: selected ? colors.onPrimary : colors.onSurface,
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
                  icon: Icon(
                    Icons.add_circle,
                    color: Theme.of(context).colorScheme.primary,
                  ),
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
