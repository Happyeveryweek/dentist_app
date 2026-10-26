import 'package:flutter/material.dart';

import '../../../widgets/stats_mobile_chrome.dart';
import '../services/purchase_date_range_service.dart';

/// 采购统计时间范围选择器（胶囊筛选卡）
class PurchaseDateRangeSelector extends StatelessWidget {
  final DateTime startDate;
  final DateTime endDate;
  final DateTime earliestDate;
  final Function(String) onPresetApplied;
  final VoidCallback onCustomDatePicker;

  const PurchaseDateRangeSelector({
    super.key,
    required this.startDate,
    required this.endDate,
    required this.earliestDate,
    required this.onPresetApplied,
    required this.onCustomDatePicker,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: StatsDateFilterCard(
        rangeText: PurchaseDateRangeService.formatDateRangeDisplay(
          startDate,
          endDate,
        ),
        accent: StatsMobileTheme.purchaseAccent,
        soft: StatsMobileTheme.purchaseAccentSoft,
        presets: PurchaseDateRangeService.presets,
        isActive:
            (key) => PurchaseDateRangeService.isPresetActive(
              key,
              startDate,
              endDate,
              earliestDate,
            ),
        onPreset: onPresetApplied,
        onCustom: onCustomDatePicker,
      ),
    );
  }
}
