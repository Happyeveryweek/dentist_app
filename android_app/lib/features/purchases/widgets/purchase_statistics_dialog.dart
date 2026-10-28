import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../models/purchase_record.dart';
import '../../../models/purchase_item.dart';
import '../../../providers/purchase_provider.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../widgets/modern_date_range_picker.dart';
import '../../../widgets/stats_mobile_chrome.dart';
import '../services/purchase_date_range_service.dart';
import '../services/purchase_data_filter.dart';
import 'purchase_date_range_selector.dart';
import 'purchase_ui_style.dart';
import 'purchase_overview_tab.dart';
import 'purchase_trend_tab.dart';
import 'purchase_ranking_tab.dart';

/// 采购图表明细加载过程中的数据快照。
class PurchaseStatisticsSnapshot {
  final Map<int, List<PurchaseItem>> recordItemsMap;
  final List<int> failedRecordIds;
  final bool isLoading;
  final int loadedRecordCount;
  final int totalRecordCount;

  const PurchaseStatisticsSnapshot({
    required this.recordItemsMap,
    required this.failedRecordIds,
    required this.isLoading,
    required this.loadedRecordCount,
    required this.totalRecordCount,
  });
}

/// 图表立即打开，采购明细在后台加载并刷新图表内容。
class ProgressivePurchaseStatisticsDialog extends StatelessWidget {
  final List<PurchaseRecord> purchaseRecords;
  final PurchaseProvider purchaseProvider;
  final ValueListenable<PurchaseStatisticsSnapshot> statisticsListenable;

  const ProgressivePurchaseStatisticsDialog({
    super.key,
    required this.purchaseRecords,
    required this.purchaseProvider,
    required this.statisticsListenable,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PurchaseStatisticsSnapshot>(
      valueListenable: statisticsListenable,
      builder: (context, snapshot, child) {
        return PurchaseStatisticsDialog(
          purchaseRecords: purchaseRecords,
          recordItemsMap: snapshot.recordItemsMap,
          purchaseProvider: purchaseProvider,
          failedRecordIds: snapshot.failedRecordIds,
          isLoading: snapshot.isLoading,
          loadedRecordCount: snapshot.loadedRecordCount,
          totalRecordCount: snapshot.totalRecordCount,
        );
      },
    );
  }
}

/// 采购统计图表对话框 - 移动端版本
class PurchaseStatisticsDialog extends StatefulWidget {
  final List<PurchaseRecord> purchaseRecords;
  final Map<int, List<PurchaseItem>> recordItemsMap;
  final PurchaseProvider purchaseProvider;
  final List<int> failedRecordIds;
  final bool isLoading;
  final int loadedRecordCount;
  final int totalRecordCount;

  const PurchaseStatisticsDialog({
    super.key,
    required this.purchaseRecords,
    required this.recordItemsMap,
    required this.purchaseProvider,
    this.failedRecordIds = const [],
    this.isLoading = false,
    this.loadedRecordCount = 0,
    this.totalRecordCount = 0,
  });

  @override
  State<PurchaseStatisticsDialog> createState() =>
      _PurchaseStatisticsDialogState();
}

class _PurchaseStatisticsDialogState extends State<PurchaseStatisticsDialog>
    with SingleTickerProviderStateMixin {
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();
  DateTime _earliestDate = DateTime.now();
  TabController? _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _initializeDateRange();
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  void _initializeDateRange() {
    final defaultRange = PurchaseDateRangeService.getDefaultDateRange();
    final start = defaultRange['start'];
    final end = defaultRange['end'];
    if (start == null || end == null) {
      throw Exception('默认日期范围无效');
    }
    _startDate = start;
    _endDate = end;
    _earliestDate = PurchaseDateRangeService.getEarliestPurchaseDate(
      widget.purchaseRecords.map((r) => r.purchaseDate).toList(),
    );
  }

  void _applyPreset(String preset) {
    final newRange = PurchaseDateRangeService.applyPreset(
      preset,
      _earliestDate,
    );
    final start = newRange['start'];
    final end = newRange['end'];
    if (start == null || end == null) {
      throw Exception('预设日期范围无效');
    }
    setState(() {
      _startDate = start;
      _endDate = end;
    });
  }

  Future<void> _showCustomDatePicker() async {
    await showPickerSheet(
      context: context,
      builder:
          (context) => ModernDateRangePicker(
            accentColor: PurchaseUiStyle.accent,
            initialStartDate: _startDate,
            initialEndDate: _endDate,
            firstDate: DateTime(2020),
            lastDate: DateTimeFormatter.nowLocal().add(
              const Duration(days: 365),
            ),
            onDateRangeSelected: (startDate, endDate) {
              if (!mounted) return;
              setState(() {
                _startDate = startDate;
                _endDate = endDate;
              });
            },
          ),
    );
  }

  List<PurchaseRecord> _getFilteredRecords() {
    return PurchaseDataFilter.getFilteredRecords(
      widget.purchaseRecords,
      _startDate,
      _endDate,
    );
  }

  List<PurchaseItem> _getFilteredItems() {
    return PurchaseDataFilter.getFilteredItems(
      _getFilteredRecords(),
      widget.recordItemsMap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(12),
      child: Container(
        width: MediaQuery.of(context).size.width,
        height: MediaQuery.of(context).size.height * 0.92,
        decoration: BoxDecoration(
          color: StatsMobileTheme.bg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Scaffold(
            backgroundColor: StatsMobileTheme.bg,
            appBar: StatsGradientAppBar(
              title: '采购统计图表',
              gradient: StatsMobileTheme.purchaseGradient,
              accent: StatsMobileTheme.purchaseAccent,
              tabController: _tabController,
              showBack: false,
              actions: [
                StatsGlassIconButton(
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新',
                  onTap: () => setState(() {}),
                ),
                StatsGlassIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 4),
              ],
            ),
            body: Column(
              children: [
                if (widget.isLoading)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                    child: StatsProgressiveLoadCard(
                      accent: StatsMobileTheme.purchaseAccent,
                      loaded: widget.loadedRecordCount,
                      total: widget.totalRecordCount,
                    ),
                  ),
                if (widget.failedRecordIds.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: StatsSectionCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        '${widget.failedRecordIds.length} 条采购记录的明细加载失败，材料种类与排行可能不完整。',
                        style: TextStyle(
                          color: Colors.orange.shade900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                PurchaseDateRangeSelector(
                  startDate: _startDate,
                  endDate: _endDate,
                  earliestDate: _earliestDate,
                  onPresetApplied: _applyPreset,
                  onCustomDatePicker: _showCustomDatePicker,
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      PurchaseOverviewTab(
                        filteredRecords: _getFilteredRecords(),
                        filteredItems: _getFilteredItems(),
                        onOpenRanking: () => _tabController?.animateTo(2),
                      ),
                      PurchaseTrendTab(
                        filteredRecords: _getFilteredRecords(),
                        startDate: _startDate,
                        endDate: _endDate,
                      ),
                      PurchaseRankingTab(
                        filteredItems: _getFilteredItems(),
                        filteredRecords: _getFilteredRecords(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
