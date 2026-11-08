import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'assistant_visual.dart';

const _line = Color(0xFFB39DDB);

/// AI 查询患者详情里的紧凑牙位图：每个就诊日期一行，
/// 左边日期标签，右边只画有内容的十字图，备注写在十字下方的横线上。
/// 只给 AI 助手用，不影响患者详情页的 PatientDentalConditionDisplay。
class CompactDentalChart extends StatelessWidget {
  const CompactDentalChart({
    super.key,
    required this.dentalConditionJson,
    this.highlight = const {},
  });

  final String dentalConditionJson;

  /// 需要淡色标出的十字（例如本次就诊表新增），形如 '分组编号:十字序号'。
  final Set<String> highlight;

  @override
  Widget build(BuildContext context) {
    final visits = parseDentalVisits(dentalConditionJson);
    if (visits.isEmpty) {
      return const Text(
        '暂无牙齿状况记录',
        style: TextStyle(fontSize: 12, color: AssistantVisual.muted),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 520;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < visits.length; i++) ...[
              if (i > 0) const Divider(height: 14, color: AssistantVisual.line),
              _VisitRow(visit: visits[i], wide: wide, highlight: highlight),
            ],
          ],
        );
      },
    );
  }
}

class DentalCross {
  const DentalCross(
    this.tl,
    this.tr,
    this.bl,
    this.br,
    this.note, {
    this.slot = '',
  });
  final String tl, tr, bl, br, note;

  /// '分组编号:十字序号'，对应 JSON 键里的 -i 后缀和 chartN。
  final String slot;
}

class DentalVisit {
  const DentalVisit(this.date, this.doctor, this.charts);
  final String date;
  final String doctor;
  final List<DentalCross> charts;
}

/// 解析 dental_condition JSON（键形如 date-1、chart2-top-left-1、chart2-note-1、
/// created_by_doctor-1），按日期倒序，只保留有内容的十字图。
List<DentalVisit> parseDentalVisits(String raw) {
  Map<String, dynamic> data;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const [];
    data = Map<String, dynamic>.from(decoded);
  } catch (_) {
    return const [];
  }
  String v(String key) => (data[key]?.toString() ?? '').trim();
  final indexes = <String>{};
  for (final key in data.keys) {
    final dash = key.lastIndexOf('-');
    if (dash > 0) indexes.add(key.substring(dash + 1));
  }
  final visits = <DentalVisit>[];
  for (final i in indexes) {
    final charts = <DentalCross>[];
    for (var c = 1; c <= 3; c++) {
      var note = v('chart$c-note-$i');
      if (note.startsWith('请在此输入') && note.endsWith('的备注')) note = '';
      final cross = DentalCross(
        v('chart$c-top-left-$i'),
        v('chart$c-top-right-$i'),
        v('chart$c-bottom-left-$i'),
        v('chart$c-bottom-right-$i'),
        note,
        slot: '$i:$c',
      );
      if ([
        cross.tl,
        cross.tr,
        cross.bl,
        cross.br,
        note,
      ].any((s) => s.isNotEmpty)) {
        charts.add(cross);
      }
    }
    if (charts.isEmpty) continue;
    visits.add(DentalVisit(v('date-$i'), v('created_by_doctor-$i'), charts));
  }
  visits.sort((a, b) => b.date.compareTo(a.date));
  return visits;
}

class _VisitRow extends StatelessWidget {
  const _VisitRow({
    required this.visit,
    required this.wide,
    this.highlight = const {},
  });

  final DentalVisit visit;
  final bool wide;
  final Set<String> highlight;

  @override
  Widget build(BuildContext context) {
    final chips = Wrap(
      spacing: 6,
      runSpacing: 4,
      direction: wide ? Axis.vertical : Axis.horizontal,
      children: [
        _chip(Icons.calendar_today, visit.date.isEmpty ? '未设置日期' : visit.date),
        if (visit.doctor.isNotEmpty) _chip(Icons.person, visit.doctor),
      ],
    );
    final crosses = LayoutBuilder(
      builder: (context, constraints) {
        final scaledWidth = MediaQuery.textScalerOf(context).scale(100);
        final columns = (constraints.maxWidth / scaledWidth).floor().clamp(
          1,
          3,
        );
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final chart in visit.charts)
              SizedBox(
                width: width,
                child: _Cross(
                  cross: chart,
                  highlighted: highlight.contains(chart.slot),
                ),
              ),
          ],
        );
      },
    );
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 118, child: chips),
          const SizedBox(width: 10),
          Expanded(child: crosses),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [chips, const SizedBox(height: 6), crosses],
    );
  }

  Widget _chip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: AssistantVisual.primary),
          const SizedBox(width: 3),
          Flexible(child: Text(text, style: AssistantVisual.detailLabel)),
        ],
      ),
    );
  }
}

/// 单个紧凑十字（牙位待确认卡片用），样式与按日期的牙位图一致。
class CompactToothCross extends StatelessWidget {
  const CompactToothCross({
    super.key,
    required this.cross,
    this.showNote = true,
    this.digitStyle,
    this.size,
  });

  final DentalCross cross;

  /// 编辑表单里十字下方不需要备注横线。
  final bool showNote;

  /// 编辑表单用更大字号。
  final TextStyle? digitStyle;

  /// 强制十字区域高度（不含备注）；为空时按字号推算。
  final double? size;

  @override
  Widget build(BuildContext context) => _Cross(
    cross: cross,
    showNote: showNote,
    digitStyle: digitStyle,
    size: size,
  );
}

class _Cross extends StatelessWidget {
  const _Cross({
    required this.cross,
    this.highlighted = false,
    this.showNote = true,
    this.digitStyle,
    this.size,
  });

  final DentalCross cross;
  final bool highlighted;
  final bool showNote;
  final TextStyle? digitStyle;
  final double? size;

  static const _text = TextStyle(fontSize: 12, height: 1.1);
  static const _quadrantGap = 3.0;

  double _verticalExtent(BuildContext context, double width, double height) {
    final style = DefaultTextStyle.of(context).style.merge(digitStyle ?? _text);
    final availableWidth = math.max(0.0, width / 2 - 4);
    final availableHeight = math.max(0.0, height / 2 - _quadrantGap);
    var textHeight = 0.0;
    final values = [cross.tl, cross.tr, cross.bl, cross.br];
    for (final value
        in values.every((value) => value.isEmpty) ? ['0'] : values) {
      if (value.isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final scale = math.min(
        1.0,
        math.min(
          painter.width > 0 ? availableWidth / painter.width : 1.0,
          painter.height > 0 ? availableHeight / painter.height : 1.0,
        ),
      );
      textHeight = math.max(textHeight, painter.height * scale);
      painter.dispose();
    }
    // 两排文字靠近横线，竖线只需包住文字及少量留白。
    return math.min(height / 2, textHeight + _quadrantGap + 2);
  }

  Widget _q(String s, Alignment a, EdgeInsets pad) => Expanded(
    child: Container(
      alignment: a,
      padding: pad,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: a,
        child: Text(
          s,
          textAlign: a.x > 0 ? TextAlign.right : TextAlign.left,
          style: digitStyle ?? _text,
          maxLines: 1,
          softWrap: false,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final body = _body(context);
    if (!highlighted) return body;
    return Container(
      key: const ValueKey('compact-cross-new'),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      decoration: BoxDecoration(
        color: AssistantVisual.blueLight,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Stack(
        children: [
          body,
          Positioned(
            top: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: AssistantVisual.primary,
                borderRadius: BorderRadius.circular(3),
              ),
              child: const Text(
                '新',
                style: TextStyle(fontSize: 8, color: Colors.white, height: 1.3),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final base = (digitStyle?.fontSize ?? 14);
    final height =
        size ?? MediaQuery.textScalerOf(context).scale(base) * 4.4 + 12;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: height,
          child: LayoutBuilder(
            builder:
                (context, constraints) => Stack(
                  children: [
                    Center(child: Container(height: 1.6, color: _line)),
                    Center(
                      child: Container(
                        key: const ValueKey('compact-cross-vertical-line'),
                        width: 1.6,
                        height:
                            _verticalExtent(
                              context,
                              constraints.maxWidth,
                              height,
                            ) *
                            2,
                        color: _line,
                      ),
                    ),
                    Column(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              _q(
                                cross.tl,
                                Alignment.bottomRight,
                                const EdgeInsets.only(
                                  right: 4,
                                  bottom: _quadrantGap,
                                ),
                              ),
                              _q(
                                cross.tr,
                                Alignment.bottomLeft,
                                const EdgeInsets.only(
                                  left: 4,
                                  bottom: _quadrantGap,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              _q(
                                cross.bl,
                                Alignment.topRight,
                                const EdgeInsets.only(
                                  right: 4,
                                  top: _quadrantGap,
                                ),
                              ),
                              _q(
                                cross.br,
                                Alignment.topLeft,
                                const EdgeInsets.only(
                                  left: 4,
                                  top: _quadrantGap,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
          ),
        ),
        if (showNote) ...[
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _line)),
            ),
            child: Text(
              cross.note,
              style: AssistantVisual.detailLabel,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ],
    );
  }
}
