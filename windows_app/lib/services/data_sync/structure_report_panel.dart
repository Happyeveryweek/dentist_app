import 'package:flutter/material.dart';
import 'structure_report.dart';

class StructureReportPanel extends StatelessWidget {
  const StructureReportPanel({super.key, required this.report});
  final StructureReport report;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(report.target.label,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(report.summary),
          Text('应检表：${report.tables.length}；完全匹配表：${report.matchingTables}'),
          const Text('只读检查，未更改表结构或业务数据。'),
          for (final severity in StructureSeverity.values)
            if (report.count(severity) > 0)
              ExpansionTile(
                initiallyExpanded: severity == StructureSeverity.unavailable ||
                    severity == StructureSeverity.unknown,
                title: Text('${severity.label}（${report.count(severity)}）'),
                children: [
                  for (final table in report.issues
                      .where((item) => item.severity == severity)
                      .map((item) => item.table)
                      .toSet())
                    ExpansionTile(
                      title: Text(table),
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 280),
                          child: ListView(
                            shrinkWrap: true,
                            primary: false,
                            children: [
                              for (final item in report.issues.where((item) =>
                                  item.severity == severity &&
                                  item.table == table))
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(item.object,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall),
                                      SelectableText('期望：${item.expected}'),
                                      SelectableText('实际：${item.actual}'),
                                      SelectableText('影响：${item.impact}'),
                                      SelectableText('建议：${item.suggestion}'),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
        ],
      );
}
