import 'package:flutter/material.dart';
import '../../../theme/app_theme.dart';

import '../models/dental_chart_data.dart';
import 'dental_cross_view.dart';

/// 患者详情页“牙齿状况”：按日期分组，每个日期最多 3 个十字图，
/// 每个十字图下方横线显示治疗项目，并显示创建医生。
class PatientDentalConditionDisplay extends StatefulWidget {
  final String dentalConditionJson;
  final int collapsedCount;

  const PatientDentalConditionDisplay({
    super.key,
    required this.dentalConditionJson,
    this.collapsedCount = 3,
  });

  @override
  State<PatientDentalConditionDisplay> createState() =>
      _PatientDentalConditionDisplayState();
}

class _PatientDentalConditionDisplayState
    extends State<PatientDentalConditionDisplay> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final List<DentalVisit> visits;
    try {
      visits = [
        for (final v in parseDentalCondition(widget.dentalConditionJson))
          if (v.nonEmptyCharts.isNotEmpty) v,
      ];
    } on FormatException {
      return const Text('牙位历史格式异常，已保留原记录，请核对历史日期与内容');
    }
    if (visits.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text('暂无牙齿记录', style: TextStyle(color: kDentalHint)),
        ),
      );
    }
    final shown =
        _expanded ? visits : visits.take(widget.collapsedCount).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final v in shown) _VisitGroup(visit: v),
        if (visits.length > widget.collapsedCount)
          TextButton(
            key: const ValueKey('dental-toggle'),
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(_expanded ? '收起' : '显示全部 ${visits.length} 次记录'),
          ),
      ],
    );
  }
}

class _VisitGroup extends StatelessWidget {
  final DentalVisit visit;
  const _VisitGroup({required this.visit});

  @override
  Widget build(BuildContext context) {
    final charts = visit.nonEmptyCharts;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: AppTheme.managementField,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.managementBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.event,
                    size: 16,
                    color: AppTheme.pagePatient,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      visit.dateLabel,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: kDentalText,
                      ),
                    ),
                  ),
                ],
              ),
              if (visit.createdByDoctor.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.patientSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '创建医生：${visit.createdByDoctor}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.pagePatient,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              // 宽屏一行 3 个，手机竖屏一行 2 个，过窄时一行 1 个。
              final w = constraints.maxWidth;
              final perRow = w >= 520 ? 3 : (w >= 300 ? 2 : 1);
              const gap = 12.0;
              final itemWidth = (w - gap * (perRow - 1)) / perRow;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var i = 0; i < charts.length; i++)
                    SizedBox(
                      width: itemWidth,
                      child: DentalCrossView(
                        key: ValueKey('detail-cross-${visit.dateLabel}-$i'),
                        chart: charts[i],
                        compact: true,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
