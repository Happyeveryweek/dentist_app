import 'package:flutter/material.dart';

import '../ai_rules.dart';
import '../services/entry_start_review.dart';
import 'assistant_visual.dart';

class EntryStartReviewCard extends StatefulWidget {
  const EntryStartReviewCard({
    super.key,
    required this.review,
    required this.imageIds,
    required this.appointment,
    required this.busy,
    required this.onSource,
    required this.onConfirm,
  });
  final EntryStartReview review;
  final List<String> imageIds;
  final bool appointment, busy;
  final ValueChanged<PaperRow> onSource;
  final ValueChanged<PaperRow> onConfirm;
  @override
  State<EntryStartReviewCard> createState() => _EntryStartReviewCardState();
}

class _EntryStartReviewCardState extends State<EntryStartReviewCard> {
  PaperRow? _selected;
  bool _showAll = false;

  @override
  void didUpdateWidget(EntryStartReviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = _selected;
    if (selected != null &&
        !widget.review.rows.any(
          (row) => entryStartSignature(row) == entryStartSignature(selected),
        )) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _showAll ? widget.review.rows : widget.review.suggested;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('确认录入起点', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(widget.review.reason),
            const SizedBox(height: 8),
            const Text(
              '包含选中行及后续记录。这里只确认起点，不修改姓名、不确认关联患者，也不会直接录入。',
              style: TextStyle(color: AssistantVisual.muted),
            ),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('没有可靠的推荐行。可查看其他识别行手动选择，或在对话中重新指定。'),
              ),
            for (final row in rows) _candidate(row),
            if (widget.review.rows.length > widget.review.suggested.length)
              TextButton(
                onPressed:
                    widget.busy
                        ? null
                        : () => setState(() => _showAll = !_showAll),
                child: Text(_showAll ? '仅看推荐行' : '查看其他识别行，手动选择'),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed:
                  widget.busy || _selected == null
                      ? null
                      : () {
                        final selected = _selected;
                        if (selected != null) widget.onConfirm(selected);
                      },
              child: Text(widget.busy ? '正在生成清单…' : '确认从选中行往下'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _candidate(PaperRow row) {
    final selected =
        _selected != null &&
        entryStartSignature(_selected!) == entryStartSignature(row);
    final tooth = row.tooth;
    final details = [
      '${widget.appointment ? '预约日期' : '就诊日期'}：${(widget.appointment ? row.appointmentDate : row.visitDate) ?? '未识别'}',
      '病历号：${row.recordNumber ?? '未识别'}',
      '牙位：${tooth == null ? '未填写' : toothCrossText(toothCrossJson(tooth)) ?? '未填写'}',
      '项目：${(widget.appointment ? row.appointmentItem : row.visitItem) ?? '未填写'}',
      if (!widget.appointment)
        '收费：${row.chargeItem ?? '未填写'}；应收 ${row.receivableText ?? '未填'}，实收 ${row.receivedText ?? '未填'}',
    ].join('\n');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: selected ? AssistantVisual.blueLight : AssistantVisual.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.busy ? null : () => setState(() => _selected = row),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: AssistantVisual.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '图 ${widget.imageIds.indexOf(row.imageId) + 1} · 第 ${row.rowIndex} 行 · ${row.name ?? '未识别姓名'}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(details),
                TextButton.icon(
                  onPressed: () => widget.onSource(row),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('对照原图'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
