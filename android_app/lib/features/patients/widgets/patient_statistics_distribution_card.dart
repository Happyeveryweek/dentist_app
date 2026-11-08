import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/database_models.dart';
import 'patient_statistics_style.dart';

enum PatientDistributionKind { address, age, gender }

class PatientStatisticsDistributionCard extends StatefulWidget {
  const PatientStatisticsDistributionCard({
    super.key,
    required this.title,
    required this.kind,
    required this.groups,
    required this.onGroupTap,
  });
  final String title;
  final PatientDistributionKind kind;
  final Map<String, List<Patient>> groups;
  final void Function(String label, List<Patient> patients) onGroupTap;

  @override
  State<PatientStatisticsDistributionCard> createState() =>
      _PatientStatisticsDistributionCardState();
}

class _PatientStatisticsDistributionCardState
    extends State<PatientStatisticsDistributionCard> {
  bool _expanded = false;
  Color _color(int index) {
    final colors =
        widget.kind == PatientDistributionKind.gender
            ? const [
              PatientStatsStyle.male,
              PatientStatsStyle.female,
              PatientStatsStyle.unknown,
            ]
            : PatientStatsStyle.palette;
    return colors[index % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.groups.entries.toList();
    final address = widget.kind == PatientDistributionKind.address;
    if (address) {
      entries.sort((a, b) => b.value.length.compareTo(a.value.length));
    }
    final total = entries.fold<int>(0, (sum, item) => sum + item.value.length);
    final pie = [
      for (var i = 0; i < entries.length; i++)
        if (entries[i].value.isNotEmpty) (i, entries[i]),
    ];
    final visible =
        address && !_expanded && entries.length > 5 ? 5 : entries.length;
    final chart = SizedBox(
      width: 100,
      height: 100,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Semantics(
            label: '${widget.title}，共 $total 人',
            child: PieChart(
              PieChartData(
                centerSpaceRadius: 33,
                // 大量小分类时固定间隙会擦掉扇区，密集地址图使用完整色环。
                sectionsSpace: pie.length > 30 ? 0 : 1,
                sections:
                    total == 0
                        ? [
                          PieChartSectionData(
                            value: 1,
                            radius: 13,
                            color: PatientStatsStyle.border,
                            showTitle: false,
                          ),
                        ]
                        : [
                          for (final (index, entry) in pie)
                            PieChartSectionData(
                              value: entry.value.length.toDouble(),
                              radius: 13,
                              color: _color(index),
                              showTitle: false,
                            ),
                        ],
                pieTouchData: PieTouchData(
                  enabled: total > 0,
                  touchCallback: (event, response) {
                    final index = response?.touchedSection?.touchedSectionIndex;
                    if (event is FlTapUpEvent &&
                        index != null &&
                        index >= 0 &&
                        index < pie.length) {
                      final entry = pie[index].$2;
                      widget.onGroupTap(entry.key, entry.value);
                    }
                  },
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: SizedBox(
              width: 64,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    child: Text(
                      NumberFormat.decimalPattern().format(total),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: PatientStatsStyle.ink,
                      ),
                    ),
                  ),
                  const FittedBox(
                    child: Text(
                      '患者总数',
                      style: TextStyle(
                        fontSize: 9,
                        color: PatientStatsStyle.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final legend = Column(
      children: [
        for (var i = 0; i < visible; i++)
          InkWell(
            onTap:
                entries[i].value.isEmpty
                    ? null
                    : () => widget.onGroupTap(entries[i].key, entries[i].value),
            borderRadius: BorderRadius.circular(6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _color(i),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        entries[i].key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: PatientStatsStyle.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${entries[i].value.length}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: PatientStatsStyle.ink,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${total == 0 ? '0.0' : (entries[i].value.length / total * 100).toStringAsFixed(1)}%',
                      style: const TextStyle(
                        fontSize: 10,
                        color: PatientStatsStyle.muted,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 14,
                      color: PatientStatsStyle.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    return PatientStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PatientStatsHeading(
            title: widget.title,
            tag:
                address
                    ? '可下钻'
                    : widget.kind == PatientDistributionKind.age
                    ? '${entries.length} 个年龄段'
                    : '点击筛选',
          ),
          const SizedBox(height: 10),
          if (total == 0)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                '所选日期范围暂无患者',
                style: TextStyle(fontSize: 11, color: PatientStatsStyle.muted),
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 280 ||
                  MediaQuery.textScalerOf(context).scale(11) > 14;
              if (stacked) {
                return Column(
                  children: [
                    Center(child: chart),
                    const SizedBox(height: 10),
                    legend,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(padding: const EdgeInsets.only(top: 8), child: chart),
                  const SizedBox(width: 12),
                  Expanded(child: legend),
                ],
              );
            },
          ),
          if (address && entries.length > 5)
            Column(
              children: [
                const Divider(height: 12, color: PatientStatsStyle.border),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    key: const ValueKey('patient-stats-expand-address'),
                    onPressed: () => setState(() => _expanded = !_expanded),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _expanded ? '收起地址' : '查看全部 ${entries.length} 类地址',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        Icon(
                          _expanded ? Icons.expand_less : Icons.expand_more,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          if (widget.kind == PatientDistributionKind.gender &&
              entries.any(
                (item) =>
                    item.key != '男' && item.key != '女' && item.value.isNotEmpty,
              ))
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '未填写／其他性别单列，占比按患者总数计算。',
                style: TextStyle(fontSize: 10, color: PatientStatsStyle.muted),
              ),
            ),
        ],
      ),
    );
  }
}
