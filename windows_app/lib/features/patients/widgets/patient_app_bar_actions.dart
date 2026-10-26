import 'package:flutter/material.dart';

import '../../../widgets/data_list/data_list.dart';

class PatientAppBarActions extends StatelessWidget {
  final VoidCallback onExport;
  final VoidCallback onAddPatient;
  final VoidCallback onShowStatistics;
  final Future<void> Function() onRefresh;

  const PatientAppBarActions({
    Key? key,
    required this.onExport,
    required this.onAddPatient,
    required this.onShowStatistics,
    required this.onRefresh,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ListHeaderActions(
      actions: [
        ListHeaderAction(
          icon: Icons.file_download_outlined,
          tooltip: '导出患者数据',
          onPressed: onExport,
        ),
        ListHeaderAction(
          icon: Icons.bar_chart_rounded,
          tooltip: '患者统计图表',
          onPressed: onShowStatistics,
        ),
        ListHeaderAction(
          icon: Icons.refresh_rounded,
          tooltip: '刷新数据',
          onPressed: () {
            onRefresh();
          },
        ),
      ],
      primaryLabel: '新增患者',
      onPrimary: onAddPatient,
    );
  }
}
