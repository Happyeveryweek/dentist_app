import 'package:flutter/material.dart';

import '../../patients/models/dental_chart_data.dart';
import '../../patients/widgets/dental_cross_view.dart';
import '../../patients/widgets/tooth_picker_sheet.dart';
import '../services/latest_patient_teeth.dart';

/// 预约牙位：固定两个十字（患者管理同款样式，无下方横线）。
/// [onChanged] 为空时只读；两个都为空时只读模式显示「未填写牙位」。
/// 超过两个的历史牙位不显示，但会原样保留在 [teethData] 里。
class AppointmentTeethCrosses extends StatelessWidget {
  const AppointmentTeethCrosses({
    super.key,
    required this.teethData,
    this.onChanged,
  });

  final List<Map<String, String>> teethData;
  final ValueChanged<List<Map<String, String>>>? onChanged;

  static DentalChartData toChart(Map<String, String> map) => DentalChartData(
    teeth: {for (final q in DentalQuadrant.values) q: map[q.name] ?? ''},
  );

  static Map<String, String> fromChart(DentalChartData chart) => {
    for (final q in DentalQuadrant.values) q.name: chart.tooth(q),
  };

  Future<void> _edit(
    BuildContext context,
    List<Map<String, String>> data,
    int index,
    DentalQuadrant quadrant,
  ) async {
    final result = await ToothPickerSheet.show(
      context,
      chart: toChart(data[index]),
      chartNumber: index + 1,
      initialQuadrant: quadrant,
      showTreatment: false,
    );
    if (result == null) return;
    final next = [for (final m in data) Map<String, String>.of(m)];
    next[index] = fromChart(result);
    onChanged!(next);
  }

  @override
  Widget build(BuildContext context) {
    final data = normalizeAppointmentTeethData(teethData);
    final editable = onChanged != null;
    final charts = [
      for (var i = 0; i < appointmentDentalChartCount; i++) toChart(data[i]),
    ];
    if (!editable && charts.every((c) => !c.hasTeeth)) {
      return const Padding(
        key: ValueKey('appointment-teeth-empty'),
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Text(
          '未填写牙位',
          style: TextStyle(fontSize: 14, color: kDentalHint),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < charts.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: Column(
              key: ValueKey('appointment-cross-$i'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '十字图 ${i + 1}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: kDentalSubText),
                ),
                const SizedBox(height: 4),
                DentalCrossView(
                  chart: charts[i],
                  compact: !editable,
                  showTreatment: false,
                  onQuadrantTap:
                      editable ? (q) => _edit(context, data, i, q) : null,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
