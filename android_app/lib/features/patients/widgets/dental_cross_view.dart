import 'package:flutter/material.dart';

import '../models/dental_chart_data.dart';

const Color kDentalPrimary = Color(0xFF1A73E8);
const Color kDentalText = Color(0xFF202124);
const Color kDentalSubText = Color(0xFF5F6368);
const Color kDentalHint = Color(0xFF9AA0A6);

/// 十字图 + 下方横线治疗文字。[onQuadrantTap] 为空时只读。
class DentalCrossView extends StatelessWidget {
  final DentalChartData chart;
  final void Function(DentalQuadrant quadrant)? onQuadrantTap;
  final VoidCallback? onTreatmentTap;
  final bool compact;
  final String emptyHint;

  /// 为 false 时不画十字下方的治疗横线（预约牙位用）。
  final bool showTreatment;

  const DentalCrossView({
    super.key,
    required this.chart,
    this.onQuadrantTap,
    this.onTreatmentTap,
    this.compact = false,
    this.emptyHint = '点此填写',
    this.showTreatment = true,
  });

  bool get _editable => onQuadrantTap != null;

  @override
  Widget build(BuildContext context) {
    final cellHeight = compact ? 30.0 : 44.0;
    // 牙位数字按格宽自动缩小（不省略），保证一个象限能放下 8 颗牙。
    final fontSize = compact ? 13.0 : 16.0;
    final line = BorderSide(color: kDentalPrimary.withValues(alpha: 0.8));

    Widget cell(DentalQuadrant q) {
      final text = chart.tooth(q);
      final alignRight = q.isLeft;
      final child = Container(
        height: cellHeight,
        alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child:
            text.isEmpty
                ? Text(
                  _editable ? emptyHint : '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: kDentalHint),
                )
                : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment:
                      alignRight ? Alignment.centerRight : Alignment.centerLeft,
                  child: Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w600,
                      color: kDentalText,
                      letterSpacing: 1,
                    ),
                  ),
                ),
      );
      if (!_editable) return child;
      return InkWell(
        key: ValueKey('quadrant-${q.key}'),
        onTap: () => onQuadrantTap!(q),
        child: child,
      );
    }

    final treatment = chart.treatment.trim();
    final treatmentRow = Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: kDentalSubText, width: 0.8)),
      ),
      child: Text(
        treatment.isEmpty ? (_editable ? '横线：填写治疗项目' : '—') : treatment,
        textAlign: TextAlign.center,
        maxLines: compact ? 2 : 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 12.5 : 14,
          color: treatment.isEmpty ? kDentalHint : kDentalText,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: Border(right: line, bottom: line),
                ),
                child: cell(DentalQuadrant.topLeft),
              ),
            ),
            Expanded(
              child: Container(
                decoration: BoxDecoration(border: Border(bottom: line)),
                child: cell(DentalQuadrant.topRight),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(border: Border(right: line)),
                child: cell(DentalQuadrant.bottomLeft),
              ),
            ),
            Expanded(child: cell(DentalQuadrant.bottomRight)),
          ],
        ),
        if (!showTreatment)
          const SizedBox.shrink()
        else if (onTreatmentTap != null)
          InkWell(
            key: const ValueKey('treatment-line'),
            onTap: onTreatmentTap,
            child: treatmentRow,
          )
        else
          treatmentRow,
      ],
    );
  }
}
