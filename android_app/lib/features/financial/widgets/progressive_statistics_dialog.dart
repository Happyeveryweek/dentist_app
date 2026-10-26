import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../models/financial_item.dart';
import '../../../models/financial_record.dart';
import '../../../providers/financial_provider.dart';
import 'financial_statistics_dialog.dart';

/// 图表加载过程中的可观察数据快照。
class FinancialStatisticsSnapshot {
  final List<FinancialRecord> records;
  final Map<int, List<FinancialItem>> itemsMap;
  final bool isLoading;
  final int loadedRecordCount;
  final int? totalRecordCount;
  final String? errorMessage;

  const FinancialStatisticsSnapshot({
    required this.records,
    required this.itemsMap,
    required this.isLoading,
    this.loadedRecordCount = 0,
    this.totalRecordCount,
    this.errorMessage,
  });

  const FinancialStatisticsSnapshot.empty()
    : records = const [],
      itemsMap = const {},
      isLoading = true,
      loadedRecordCount = 0,
      totalRecordCount = null,
      errorMessage = null;
}

/// 图表立即打开，随后台统计数据批次刷新。
class ProgressiveStatisticsDialog extends StatelessWidget {
  final FinancialProvider financialProvider;
  final ValueListenable<FinancialStatisticsSnapshot> statisticsListenable;
  final DateTime? initialStartDate;
  final DateTime? initialEndDate;

  const ProgressiveStatisticsDialog({
    super.key,
    required this.financialProvider,
    required this.statisticsListenable,
    this.initialStartDate,
    this.initialEndDate,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FinancialStatisticsSnapshot>(
      valueListenable: statisticsListenable,
      builder: (context, snapshot, child) {
        return FinancialStatisticsDialog(
          key: ValueKey(
            '${snapshot.records.length}-${snapshot.itemsMap.length}',
          ),
          financialRecords: snapshot.records,
          recordItemsMap: snapshot.itemsMap,
          financialProvider: financialProvider,
          initialStartDate: initialStartDate,
          initialEndDate: initialEndDate,
          isLoading: snapshot.isLoading,
          loadedRecordCount: snapshot.loadedRecordCount,
          totalRecordCount: snapshot.totalRecordCount,
          errorMessage: snapshot.errorMessage,
        );
      },
    );
  }
}
