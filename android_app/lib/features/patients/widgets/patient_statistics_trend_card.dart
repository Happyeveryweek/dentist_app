import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../models/database_models.dart';
import 'patient_statistics_style.dart';

class PatientStatisticsTrendCard extends StatefulWidget {
  const PatientStatisticsTrendCard({
    super.key,
    required this.title,
    required this.months,
    required this.includesReturns,
    required this.onMonthTap,
    this.compact = false,
    this.onShowAll,
  });
  final String title;
  final Map<String, List<Patient>> months;
  final bool includesReturns, compact;
  final void Function(String month, List<Patient> patients) onMonthTap;
  final VoidCallback? onShowAll;

  @override
  State<PatientStatisticsTrendCard> createState() =>
      _PatientStatisticsTrendCardState();
}

class _PatientStatisticsTrendCardState
    extends State<PatientStatisticsTrendCard> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _showLatest();
  }

  @override
  void didUpdateWidget(covariant PatientStatisticsTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.months, oldWidget.months)) _showLatest();
  }

  void _showLatest() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients && !widget.compact) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final axisScale = MediaQuery.textScalerOf(context).scale(9) / 9;
    final visibleLimit = axisScale > 1.3 ? 4 : 7;
    var entries = widget.months.entries.toList();
    if (widget.compact && entries.length > visibleLimit) {
      entries = entries.sublist(entries.length - visibleLimit);
    }
    final data = entries;
    final maximum = data.fold<int>(
      0,
      (value, entry) => math.max(value, entry.value.length),
    );
    final step =
        maximum <= 5
            ? 1
            : maximum <= 20
            ? 5
            : maximum <= 50
            ? 10
            : maximum <= 100
            ? 20
            : (maximum / 50).ceil() * 10;
    final upper = math.max(step, (maximum / step).ceil() * step).toDouble();
    final ticks = (upper / step).round();
    final color =
        widget.includesReturns
            ? PatientStatsStyle.visits
            : PatientStatsStyle.accent;
    final height =
        (widget.compact ? 142.0 : 180.0) + math.max(0, axisScale - 1) * 36;
    final axisPainter = TextPainter(
      text: TextSpan(
        text: '${upper.toInt()}',
        style: DefaultTextStyle.of(context).style.copyWith(fontSize: 9),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    )..layout();
    final axisWidth = math.max(27.0, axisPainter.width + 6);
    axisPainter.dispose();
    final plotPadding = 12 * axisScale;
    return PatientStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PatientStatsHeading(
            title: widget.title,
            tag: widget.includesReturns ? '含复诊' : '初诊',
          ),
          const SizedBox(height: 4),
          Text(
            widget.includesReturns ? '每位患者每月仅计 1 人 · 按月统计' : '首次就诊患者数 · 按月统计',
            style: const TextStyle(
              fontSize: 10,
              color: PatientStatsStyle.muted,
            ),
          ),
          const SizedBox(height: 12),
          if (data.isEmpty)
            const SizedBox(
              height: 100,
              child: Center(child: Text('所选日期范围暂无就诊数据')),
            )
          else
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: axisWidth,
                    height: height - 25,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var i = ticks; i >= 0; i--)
                          Positioned(
                            top: (height - 25) * (ticks - i) / ticks,
                            left: 0,
                            child: FractionalTranslation(
                              translation: const Offset(0, -.5),
                              child: Text(
                                '${i * step}',
                                style: const TextStyle(
                                  fontSize: 9,
                                  color: PatientStatsStyle.muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final visibleCount = math.min(
                          visibleLimit,
                          data.length,
                        );
                        final spacing =
                            (constraints.maxWidth - plotPadding * 2) /
                            math.max(1, visibleCount - 1);
                        final width =
                            widget.compact
                                ? constraints.maxWidth
                                : math.max(
                                  constraints.maxWidth,
                                  (data.length - 1) * spacing + plotPadding * 2,
                                );
                        return SingleChildScrollView(
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: width,
                            height: height,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: plotPadding,
                              ),
                              child: LineChart(
                                LineChartData(
                                  minX: 0,
                                  maxX: math.max(1, data.length - 1).toDouble(),
                                  minY: 0,
                                  maxY: upper,
                                  borderData: FlBorderData(show: false),
                                  gridData: FlGridData(
                                    show: true,
                                    drawVerticalLine: false,
                                    horizontalInterval: step.toDouble(),
                                    getDrawingHorizontalLine:
                                        (_) => const FlLine(
                                          color: PatientStatsStyle.border,
                                          strokeWidth: 1,
                                        ),
                                  ),
                                  titlesData: FlTitlesData(
                                    topTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    rightTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    leftTitles: const AxisTitles(
                                      sideTitles: SideTitles(showTitles: false),
                                    ),
                                    bottomTitles: AxisTitles(
                                      sideTitles: SideTitles(
                                        showTitles: true,
                                        reservedSize: 25,
                                        interval: 1,
                                        getTitlesWidget: (value, meta) {
                                          final index = value.round();
                                          if (index < 0 ||
                                              index >= data.length ||
                                              value != index) {
                                            return const SizedBox.shrink();
                                          }
                                          final month = data[index].key;
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              top: 7,
                                            ),
                                            child: Text(
                                              month
                                                  .substring(2)
                                                  .replaceAll('-', '.'),
                                              style: const TextStyle(
                                                fontSize: 9,
                                                color: PatientStatsStyle.muted,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  lineBarsData: [
                                    LineChartBarData(
                                      spots: [
                                        for (var i = 0; i < data.length; i++)
                                          FlSpot(
                                            i.toDouble(),
                                            data[i].value.length.toDouble(),
                                          ),
                                      ],
                                      isCurved: true,
                                      preventCurveOverShooting: true,
                                      color: color,
                                      barWidth: 2.2,
                                      isStrokeCapRound: true,
                                      dotData: FlDotData(
                                        show: true,
                                        getDotPainter:
                                            (_, __, ___, ____) =>
                                                FlDotCirclePainter(
                                                  radius: 2.8,
                                                  color: color,
                                                  strokeColor:
                                                      PatientStatsStyle.surface,
                                                  strokeWidth: 1.3,
                                                ),
                                      ),
                                      belowBarData: BarAreaData(
                                        show: true,
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            color.withValues(alpha: .2),
                                            color.withValues(alpha: .02),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  lineTouchData: LineTouchData(
                                    touchTooltipData: LineTouchTooltipData(
                                      fitInsideHorizontally: true,
                                      fitInsideVertically: true,
                                      getTooltipColor:
                                          (_) => PatientStatsStyle.ink,
                                      getTooltipItems:
                                          (spots) =>
                                              spots.map((spot) {
                                                final index = spot.x.round();
                                                if (index < 0 ||
                                                    index >= data.length) {
                                                  return null;
                                                }
                                                return LineTooltipItem(
                                                  '${data[index].key}\n${data[index].value.length} 人',
                                                  const TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        PatientStatsStyle
                                                            .surface,
                                                  ),
                                                );
                                              }).toList(),
                                    ),
                                    touchCallback: (event, response) {
                                      final spots = response?.lineBarSpots;
                                      if (event is! FlTapUpEvent ||
                                          spots == null ||
                                          spots.isEmpty) {
                                        return;
                                      }
                                      final index = spots.first.x.round();
                                      if (index >= 0 && index < data.length) {
                                        widget.onMonthTap(
                                          data[index].key,
                                          data[index].value,
                                        );
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  widget.compact ? '最近月份概览' : '左右滑动查看月份',
                  style: const TextStyle(
                    fontSize: 10,
                    color: PatientStatsStyle.muted,
                  ),
                ),
                if (widget.onShowAll != null)
                  InkWell(
                    onTap: widget.onShowAll,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '查看完整趋势 ›',
                        style: TextStyle(
                          fontSize: 10,
                          color: PatientStatsStyle.accent,
                        ),
                      ),
                    ),
                  )
                else
                  const Text(
                    '点击月份查看患者',
                    style: TextStyle(
                      fontSize: 10,
                      color: PatientStatsStyle.accent,
                    ),
                  ),
              ],
            ),
          ),
          if (data.isNotEmpty && maximum == 0)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '所选日期范围暂无就诊数据',
                style: TextStyle(fontSize: 11, color: PatientStatsStyle.muted),
              ),
            ),
        ],
      ),
    );
  }
}
