import 'package:flutter/material.dart';

import '../../../widgets/confirm_dialogs.dart';
import '../../patients/models/dental_chart_data.dart';
import 'assistant_visual.dart';

/// 调整牙位页里的一个十字（对应纸上一行）。
class ToothAdjustCross {
  ToothAdjustCross({
    required this.ref,
    required this.rowLabel,
    required Map<DentalQuadrant, String> teeth,
    this.needsCheck = false,
  }) : teeth = Map.of(teeth),
       original = Map.of(teeth);

  /// 行引用 imageId#rowIndex。
  final String ref;

  /// 例如“第2行”“图2 第6行”。
  final String rowLabel;
  final Map<DentalQuadrant, String> teeth;
  final Map<DentalQuadrant, String> original;

  final bool needsCheck;

  bool get changed =>
      DentalQuadrant.values.any((q) => (teeth[q] ?? '') != (original[q] ?? ''));
}

/// 调整页的暂存编辑：所有改动只在内存里，点【保存】才写回草稿。
class ToothAdjustDraft {
  ToothAdjustDraft(this.crosses)
    : selected =
          crosses.isEmpty ? DentalQuadrant.topLeft : _first(crosses.first);

  final List<ToothAdjustCross> crosses;
  int crossIndex = 0;
  DentalQuadrant selected;

  /// 默认选中第一个有字的象限（多为要核对的那一格）；全空选左上。
  static DentalQuadrant _first(ToothAdjustCross cross) =>
      DentalQuadrant.values.firstWhere(
        (q) => (cross.teeth[q] ?? '').trim().isNotEmpty,
        orElse: () => DentalQuadrant.topLeft,
      );

  ToothAdjustCross get cross => crosses[crossIndex];
  String text(DentalQuadrant q) => cross.teeth[q] ?? '';

  void selectCross(int index) {
    crossIndex = index;
    selected = _first(cross);
  }

  /// 切换恒牙 1–8。
  void toggleDigit(int digit) {
    final split = splitToothText(text(selected));
    final digits = {...split.digits};
    if (!digits.remove(digit)) digits.add(digit);
    _set(selected, composeToothText(selected, digits, split.extra));
  }

  /// 切换乳牙 A–E（保留在“其他内容”里，按点选顺序）。
  void toggleLetter(String letter) {
    final split = splitToothText(text(selected));
    final extra =
        split.extra.contains(letter)
            ? split.extra.replaceAll(letter, '')
            : '${split.extra}$letter';
    _set(selected, composeToothText(selected, split.digits, extra));
  }

  /// 移到目标象限时目标已有内容，需要确认合并。
  bool moveNeedsConfirm(DentalQuadrant target) =>
      target != selected && text(target).trim().isNotEmpty;

  /// 合并后的预览文字。
  String mergedText(DentalQuadrant target) {
    final a = splitToothText(text(target));
    final b = splitToothText(text(selected));
    return composeToothText(target, {
      ...a.digits,
      ...b.digits,
    }, '${a.extra}${b.extra}');
  }

  /// 把本象限整段内容移到 [target]（目标有内容时合并），选中跟到目标象限。
  void moveTo(DentalQuadrant target) {
    if (target == selected || text(selected).trim().isEmpty) return;
    final merged =
        text(target).trim().isEmpty ? text(selected) : mergedText(target);
    _set(target, merged);
    _set(selected, '');
    selected = target;
  }

  void clearSelected() => _set(selected, '');

  void _set(DentalQuadrant q, String value) {
    cross.teeth[q] = value;
  }

  /// 保存的内容：行引用 → 四个象限（键 topLeft 等）。每个十字都写回，
  /// 没改的十字也写回，以便一起清掉确认提示。
  Map<String, Map<String, String>> result() => {
    for (final c in crosses)
      c.ref: {for (final q in DentalQuadrant.values) q.name: c.teeth[q] ?? ''},
  };
}

const _orange = Color(0xFFF08A24);

/// “调整牙位”底部面板。返回 [ToothAdjustDraft.result]，取消返回 null。
class ToothAdjustSheet extends StatefulWidget {
  const ToothAdjustSheet({
    super.key,
    required this.title,
    required this.draft,
    this.onOpenImage,
  });

  /// 例如“患者 2 · 第2行 张建国”。
  final String title;
  final ToothAdjustDraft draft;

  /// 查看整张原图（按当前十字的行引用）。
  final void Function(String ref)? onOpenImage;

  static Future<Map<String, Map<String, String>>?> show(
    BuildContext context, {
    required String title,
    required ToothAdjustDraft draft,
    void Function(String ref)? onOpenImage,
  }) {
    return showModalBottomSheet<Map<String, Map<String, String>>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (_) => ToothAdjustSheet(
            title: title,
            draft: draft,
            onOpenImage: onOpenImage,
          ),
    );
  }

  @override
  State<ToothAdjustSheet> createState() => _ToothAdjustSheetState();
}

class _ToothAdjustSheetState extends State<ToothAdjustSheet> {
  bool _letters = false;

  ToothAdjustDraft get d => widget.draft;

  Future<void> _move(DentalQuadrant target) async {
    if (d.text(d.selected).trim().isEmpty) return;
    if (d.moveNeedsConfirm(target)) {
      final ok = await ModernDeleteDialogManager.show(
        context,
        title: '移到${target.label}',
        message:
            '${target.label}已有「${d.text(target)}」，'
            '合并后为「${d.mergedText(target)}」。',
        confirmText: '合并',
        icon: Icons.swap_horiz_rounded,
        accentColor: AssistantVisual.primary,
      );
      if (!ok || !mounted) return;
    }
    setState(() => d.moveTo(target));
  }

  @override
  Widget build(BuildContext context) {
    final cross = d.cross;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '调整牙位',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AssistantVisual.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.title,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AssistantVisual.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('tooth-adjust-close'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (d.crosses.length > 1) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (var i = 0; i < d.crosses.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              key: ValueKey('tooth-adjust-tab-$i'),
                              label: Text('十字 ${i + 1}'),
                              selected: d.crossIndex == i,
                              onSelected:
                                  (_) => setState(() => d.selectCross(i)),
                            ),
                          ),
                        const Spacer(),
                        const Text(
                          '一行有多个十字时切换',
                          style: TextStyle(
                            fontSize: 10,
                            color: AssistantVisual.quiet,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (widget.onOpenImage != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('tooth-adjust-open-image'),
                        onPressed: () => widget.onOpenImage!(cross.ref),
                        icon: const Icon(Icons.image_outlined, size: 16),
                        label: Text('查看整张原图 · ${cross.rowLabel}'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        '识别结果',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AssistantVisual.ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (cross.needsCheck)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF1E0),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            '⚠ 牙位请对照原图确认',
                            style: TextStyle(fontSize: 10, color: _orange),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _crossGrid(),
                  const SizedBox(height: 4),
                  Center(
                    child: Text(
                      '点象限选中后编辑 · 已选：${d.selected.label}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AssistantVisual.muted,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _editor(),
                ],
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
                    key: const ValueKey('tooth-adjust-cancel'),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('tooth-adjust-save'),
                    onPressed: () => Navigator.pop(context, d.result()),
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _crossGrid() {
    Widget cell(DentalQuadrant q) {
      final text = d.text(q);
      final selected = d.selected == q;
      final color = selected ? AssistantVisual.primary : Colors.transparent;
      return Expanded(
        child: GestureDetector(
          key: ValueKey('tooth-adjust-${q.name}'),
          onTap: () => setState(() => d.selected = q),
          child: Container(
            height: 70,
            margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              border: Border.all(color: color, width: 1.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 6,
                  top: 4,
                  child: Text(
                    q.label,
                    style: const TextStyle(
                      fontSize: 9,
                      color: AssistantVisual.quiet,
                    ),
                  ),
                ),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      text.isEmpty ? (selected ? '点选牙位' : '—') : text,
                      style: TextStyle(
                        fontSize: text.isEmpty ? 12 : 24,
                        fontWeight: FontWeight.w600,
                        color:
                            text.isEmpty
                                ? (selected
                                    ? AssistantVisual.primary
                                    : AssistantVisual.quiet)
                                : AssistantVisual.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final line = AssistantVisual.primary.withValues(alpha: 0.6);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF3FD),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              cell(DentalQuadrant.topLeft),
              Container(width: 1.5, height: 70, color: line),
              cell(DentalQuadrant.topRight),
            ],
          ),
          Container(height: 1.5, color: line),
          Row(
            children: [
              cell(DentalQuadrant.bottomLeft),
              Container(width: 1.5, height: 70, color: line),
              cell(DentalQuadrant.bottomRight),
            ],
          ),
        ],
      ),
    );
  }

  Widget _editor() {
    final q = d.selected;
    final split = splitToothText(d.text(q));
    final order =
        q.isLeft ? [8, 7, 6, 5, 4, 3, 2, 1] : [1, 2, 3, 4, 5, 6, 7, 8];
    final others = [
      for (final t in DentalQuadrant.values)
        if (t != q) t,
    ];
    Widget key(String label, bool on, VoidCallback tap, String id) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: on ? AssistantVisual.primary : const Color(0xFFF3F5F9),
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            key: ValueKey(id),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(tap),
            child: SizedBox(
              height: 40,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: on ? Colors.white : AssistantVisual.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${q.label}象限',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
                ),
                segments: const [
                  ButtonSegment(value: false, label: Text('恒牙 1-8')),
                  ButtonSegment(value: true, label: Text('乳牙 A-E')),
                ],
                selected: {_letters},
                onSelectionChanged:
                    (value) => setState(() => _letters = value.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!_letters)
            for (final rowDigits in [order.sublist(0, 4), order.sublist(4)])
              Row(
                children: [
                  for (final digit in rowDigits)
                    key(
                      '$digit',
                      split.digits.contains(digit),
                      () => d.toggleDigit(digit),
                      'tooth-adjust-digit-$digit',
                    ),
                ],
              )
          else
            Row(
              children: [
                for (final letter in const ['A', 'B', 'C', 'D', 'E'])
                  key(
                    letter,
                    split.extra.contains(letter),
                    () => d.toggleLetter(letter),
                    'tooth-adjust-letter-$letter',
                  ),
              ],
            ),
          const SizedBox(height: 6),
          Text(
            '已选：${d.text(q).isEmpty ? '无' : d.text(q)}'
            '${d.cross.changed ? '（待保存）' : ''}',
            style: const TextStyle(fontSize: 11, color: AssistantVisual.muted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PopupMenuButton<DentalQuadrant>(
                  key: const ValueKey('tooth-adjust-move'),
                  enabled: d.text(q).trim().isNotEmpty,
                  onSelected: _move,
                  itemBuilder:
                      (_) => [
                        for (final t in others)
                          PopupMenuItem(value: t, child: Text('移到${t.label}')),
                      ],
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF3FD),
                      border: Border.all(
                        color: AssistantVisual.primary.withValues(alpha: 0.4),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '⇄ 移到… ${others.map((t) => t.label).join(' / ')}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AssistantVisual.primary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  key: const ValueKey('tooth-adjust-clear'),
                  onTap: () => setState(d.clearSelected),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF0F0),
                      border: Border.all(color: const Color(0xFFF5B5B5)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '清空本象限',
                      style: TextStyle(fontSize: 12, color: Color(0xFFD93025)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
