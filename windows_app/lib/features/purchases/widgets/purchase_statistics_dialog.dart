import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';

import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'package:dentist_app_windows/widgets/stats/soft_stats_chrome.dart';
import '../../../models/purchase_record.dart';
import '../../../models/purchase_item.dart';
import '../../../widgets/reusable_date_range_picker.dart';

class PurchaseStatisticsData {
  const PurchaseStatisticsData({
    required this.purchaseRecords,
    required this.purchaseItems,
  });

  final List<PurchaseRecord> purchaseRecords;
  final List<PurchaseItem> purchaseItems;
}

class PurchaseStatsDialog extends StatefulWidget {
  final List<PurchaseRecord> purchaseRecords;
  final List<PurchaseItem> purchaseItems;
  final String? searchQuery;
  final DateTime? initialStartDate;
  final DateTime? initialEndDate;
  final Future<PurchaseStatisticsData> Function()? onRefresh;

  const PurchaseStatsDialog({
    Key? key,
    required this.purchaseRecords,
    required this.purchaseItems,
    this.searchQuery,
    this.initialStartDate,
    this.initialEndDate,
    this.onRefresh,
  }) : super(key: key);

  @override
  PurchaseStatsDialogState createState() => PurchaseStatsDialogState();
}

class PurchaseStatsDialogState extends State<PurchaseStatsDialog> {
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 365));
  DateTime _endDate = DateTime.now();
  String _activePreset = '6m'; // 记录当前激活的预设按钮
  late List<PurchaseRecord> _purchaseRecords;
  late List<PurchaseItem> _allItems;
  bool _isRefreshing = false;

  // 获取最早的采购日期（用于"全部"时间范围）
  DateTime _getEarliestPurchaseDate() {
    if (_purchaseRecords.isEmpty) {
      final now = DateTime.now();
      return DateTime(now.year, now.month - 11, 1);
    }
    DateTime earliest = DateTime(9999);
    for (final r in _purchaseRecords) {
      final d = DateTime(
          r.purchaseDate.year, r.purchaseDate.month, r.purchaseDate.day);
      if (d.isBefore(earliest)) earliest = d;
    }
    return earliest;
  }

  @override
  void initState() {
    super.initState();
    _purchaseRecords = List<PurchaseRecord>.from(widget.purchaseRecords);
    _allItems = List<PurchaseItem>.from(widget.purchaseItems);
    _setDefaultDateRange();
  }

  void _setDefaultDateRange() {
    final startDate = widget.initialStartDate;
    final endDate = widget.initialEndDate;
    // 如果父页面传递了日期范围，使用父页面的日期范围
    if (startDate != null && endDate != null) {
      _startDate = startDate;
      _endDate = endDate;
      _activePreset = ''; // 自定义日期范围
    } else {
      // 默认显示全部数据
      _startDate = _getEarliestPurchaseDate();
      _endDate = DateTime.now();
      _activePreset = 'all'; // 默认是全部
    }
  }

  Future<void> _showCustomDateRangePicker() async {
    final picked = await ReusableDateRangePicker.show(context,
        start: _startDate, end: _endDate, title: '选择日期范围');
    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
        _activePreset = ''; // 自定义日期范围，清除预设
      });
    }
  }

  bool _isWithinRange(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    final s = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final e = DateTime(_endDate.year, _endDate.month, _endDate.day);
    return (d.isAtSameMomentAs(s) || d.isAfter(s)) &&
        (d.isAtSameMomentAs(e) || d.isBefore(e));
  }

  List<PurchaseRecord> _getFilteredRecords() {
    return _purchaseRecords
        .where((r) => _isWithinRange(r.purchaseDate))
        .toList();
  }

  List<PurchaseItem> _getFilteredItems() {
    final filteredRecordIds = _getFilteredRecords().map((r) => r.id).toSet();
    return _allItems
        .where((item) => filteredRecordIds.contains(item.purchaseRecordId))
        .toList();
  }

  void _applyPreset(String preset) {
    final now = DateTime.now();
    DateTime start;
    DateTime end = DateTime(now.year, now.month, now.day);
    if (preset == 'this_month') {
      start = DateTime(now.year, now.month, 1);
    } else if (preset == 'last_month') {
      final lastMonth = DateTime(now.year, now.month - 1);
      start = DateTime(lastMonth.year, lastMonth.month, 1);
      end = DateTime(lastMonth.year, lastMonth.month + 1, 0);
    } else if (preset == '6m') {
      start = DateTime(now.year, now.month - 5, 1);
    } else if (preset == '30d') {
      // 30天：严格的最近30天（包括今天），起始日期是30天前
      start = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 30));
    } else if (preset == '90d') {
      start = now.subtract(const Duration(days: 90));
    } else if (preset == '12m') {
      start = DateTime(now.year, now.month - 11, 1);
    } else if (preset == 'this_year') {
      start = DateTime(now.year, 1, 1);
      end = DateTime(now.year, now.month, now.day);
    } else if (preset == 'last_year') {
      start = DateTime(now.year - 1, 1, 1);
      end = DateTime(now.year - 1, 12, 31);
    } else {
      // 'all'
      start = _getEarliestPurchaseDate();
      end = DateTime.now();
    }
    if (mounted) {
      setState(() {
        _startDate = start;
        _endDate = end;
        _activePreset = preset; // 记录当前激活的预设
      });
    }
  }

  bool _isPresetActive(String preset) {
    // 直接比较是否是当前激活的预设
    return _activePreset == preset;
  }

  Widget _buildPresetButton(String label, String key) {
    return SoftStatsPresetPill(
      label: label,
      active: _isPresetActive(key),
      onTap: () => _applyPreset(key),
    );
  }

  // 计算统计数据
  double _calculateTotalAmount() {
    return _getFilteredRecords()
        .fold(0.0, (sum, record) => sum + record.totalAmount);
  }

  int _calculateTotalQuantity() {
    return _getFilteredRecords()
        .fold(0, (sum, record) => sum + record.totalQuantity);
  }

  int _getUniqueMaterialCount() {
    return _getFilteredItems().map((item) => item.materialName).toSet().length;
  }

  Map<String, double> _calculateMonthlyAmount() {
    final Map<String, double> monthlyData = {};

    // 生成时间范围内的所有月份
    DateTime currentMonth = DateTime(_startDate.year, _startDate.month, 1);
    final endMonth = DateTime(_endDate.year, _endDate.month, 1);

    while (currentMonth.isBefore(endMonth) ||
        currentMonth.isAtSameMomentAs(endMonth)) {
      final monthKey = DateFormat('yyyy-MM').format(currentMonth);
      monthlyData[monthKey] = 0.0;
      currentMonth = DateTime(currentMonth.year, currentMonth.month + 1, 1);
    }

    // 填充实际数据
    for (final record in _getFilteredRecords()) {
      final monthKey = DateFormat('yyyy-MM').format(record.purchaseDate);
      if (monthlyData.containsKey(monthKey)) {
        monthlyData[monthKey] =
            (monthlyData[monthKey] ?? 0) + record.totalAmount;
      }
    }

    return monthlyData;
  }

  List<MapEntry<String, double>> _calculateTopMaterialsByAmount() {
    final Map<String, double> materialTotals = {};
    for (final item in _getFilteredItems()) {
      materialTotals[item.materialName] =
          (materialTotals[item.materialName] ?? 0) + item.totalPrice;
    }
    final sortedMaterials = materialTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sortedMaterials.take(30).toList();
  }

  List<MapEntry<String, int>> _calculateTopMaterialsByQuantity() {
    final Map<String, int> materialTotals = {};
    for (final item in _getFilteredItems()) {
      materialTotals[item.materialName] =
          (materialTotals[item.materialName] ?? 0) + item.quantity;
    }
    final sortedMaterials = materialTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sortedMaterials.take(30).toList();
  }

  List<MapEntry<String, double>> _calculateSupplierShare() {
    final Map<String, double> totals = {};
    for (final record in _getFilteredRecords()) {
      final name = (record.supplier == null || record.supplier!.trim().isEmpty)
          ? '未填写'
          : record.supplier!.trim();
      totals[name] = (totals[name] ?? 0) + record.totalAmount;
    }
    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (sorted.length <= 5) return sorted;
    final top = sorted.take(4).toList();
    final other = sorted.skip(4).fold<double>(0, (s, e) => s + e.value);
    return [...top, MapEntry('其他', other)];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    final totalAmount = _calculateTotalAmount();
    final totalQuantity = _calculateTotalQuantity();
    final totalRecords = _getFilteredRecords().length;
    final uniqueMaterials = _getUniqueMaterialCount();
    final searchQuery = widget.searchQuery;

    final monthlyAmountData = _calculateMonthlyAmount();
    final sortedMonths = monthlyAmountData.keys.toList()..sort();

    final topMaterialsByAmount = _calculateTopMaterialsByAmount();
    final topMaterialsByQuantity = _calculateTopMaterialsByQuantity();
    final supplierShare = _calculateSupplierShare();

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Scaffold(
        backgroundColor: tokens.pageBackground,
        body: Column(
          children: [
            SoftStatsHeader(
              title: '采购图表统计',
              subtitle: 'Purchase Statistics · 金额趋势与材料排行',
              actions: [
                SoftStatsIconBtn(
                  icon: Icons.refresh,
                  tooltip: '刷新',
                  busy: _isRefreshing,
                  onTap: _isRefreshing ? null : _refreshData,
                ),
                SoftStatsIconBtn(
                  icon: Icons.close,
                  tooltip: '关闭',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            SoftStatsFilterDock(
              presets: [
                _buildPresetButton('本月', 'this_month'),
                _buildPresetButton('上个月', 'last_month'),
                _buildPresetButton('今年', 'this_year'),
                _buildPresetButton('上一年', 'last_year'),
                _buildPresetButton('30天', '30d'),
                _buildPresetButton('90天', '90d'),
                _buildPresetButton('半年', '6m'),
                _buildPresetButton('一年', '12m'),
                _buildPresetButton('全部', 'all'),
              ],
              dateLabel:
                  '${DateFormat('yyyy-MM-dd').format(_startDate)} — ${DateFormat('yyyy-MM-dd').format(_endDate)}',
              onPickDate: _showCustomDateRangePicker,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (searchQuery != null && searchQuery.isNotEmpty) ...[
                      SoftStatsInfoBanner(
                        text: '当前显示搜索结果的统计数据：${widget.searchQuery}',
                      ),
                      const SizedBox(height: 12),
                    ],
                    _buildSummaryCards(totalRecords, totalAmount, totalQuantity,
                        uniqueMaterials),
                    const SizedBox(height: 14),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final totalH = constraints.maxHeight;
                          return SizedBox(
                            height: totalH,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    children: [
                                      Expanded(
                                        flex: 6,
                                        child: SoftStatsSectionCard(
                                          title: '月度采购金额趋势',
                                          badge: '金额',
                                          child: _buildMonthlyAmountChart(
                                              sortedMonths, monthlyAmountData),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Expanded(
                                        flex: 5,
                                        child: SoftStatsSectionCard(
                                          title: '供应商采购占比',
                                          badge: '按金额',
                                          child: _buildSupplierShare(
                                              supplierShare),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 4,
                                  child: _buildTopMaterialsCard(
                                      topMaterialsByAmount, '采购材料排行', '¥',
                                      badge: '按金额'),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 4,
                                  child: _buildTopMaterialsCard(
                                      topMaterialsByQuantity, '采购材料排行', '',
                                      badge: '按数量'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshData() async {
    final onRefresh = widget.onRefresh;
    if (onRefresh == null || _isRefreshing) return;

    setState(() => _isRefreshing = true);
    try {
      final data = await onRefresh();
      if (!mounted) return;
      setState(() {
        _purchaseRecords = List<PurchaseRecord>.from(data.purchaseRecords);
        _allItems = List<PurchaseItem>.from(data.purchaseItems);
        _setDefaultDateRange();
      });
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  Widget _buildSummaryCards(int totalRecords, double totalAmount,
      int totalQuantity, int uniqueMaterials) {
    final tokens = context.tokens;
    return Row(
      children: [
        Expanded(
          child: SoftStatsKpiCard(
            label: '总记录数',
            value: totalRecords.toString(),
            icon: Icons.receipt_long_outlined,
            accent: tokens.primaryAccent,
            hint: '采购单数量',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SoftStatsKpiCard(
            label: '总采购额',
            value: '¥${totalAmount.toStringAsFixed(2)}',
            icon: Icons.monetization_on_outlined,
            accent: tokens.secondaryAccent,
            hint: '筛选范围合计',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SoftStatsKpiCard(
            label: '总采购量',
            value: totalQuantity.toString(),
            icon: Icons.inventory_2_outlined,
            accent: tokens.warning,
            hint: '材料件数累计',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SoftStatsKpiCard(
            label: '材料种类',
            value: uniqueMaterials.toString(),
            icon: Icons.category_outlined,
            accent: tokens.error,
            hint: '去重后种类数',
          ),
        ),
      ],
    );
  }

  Widget _buildSupplierShare(List<MapEntry<String, double>> share) {
    final tokens = context.tokens;
    final colors = context.colors;
    final total = share.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0 || share.isEmpty) {
      return Center(
          child: Text('暂无数据', style: TextStyle(color: tokens.textMuted)));
    }
    final palette = tokens.chartPalette;
    final sections = <PieChartSectionData>[];
    for (var i = 0; i < share.length; i++) {
      sections.add(PieChartSectionData(
        color: palette[i % palette.length],
        value: share[i].value,
        title: '',
        radius: 28,
      ));
    }
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: 92,
                height: 92,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        sectionsSpace: 2,
                        centerSpaceRadius: 24,
                        sections: sections,
                        startDegreeOffset: -90,
                      ),
                    ),
                    Text(
                      '供应商\n份额',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < share.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: palette[i % palette.length],
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                share[i].key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                            Text(
                              '${(share[i].value * 100 / total).toStringAsFixed(0)}%',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            '由采购单 supplier 字段按金额聚合。',
            style: TextStyle(
              fontSize: 11,
              color: tokens.textMuted,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonthlyAmountChart(
      List<String> sortedMonths, Map<String, double> monthlyAmountData) {
    final tokens = context.tokens;
    final colors = context.colors;
    if (sortedMonths.isEmpty) {
      return const Center(child: Text('暂无数据'));
    }

    final maxValue = monthlyAmountData.values.isEmpty
        ? 1
        : monthlyAmountData.values.reduce((a, b) => a > b ? a : b);
    final maxY = maxValue * 1.2;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool enableScroll = sortedMonths.length > 6;
        // 动态计算宽度：如果启用滚动，每个数据点分配一定宽度（例如60），且总宽度不小于容器宽度
        // 额外增加 40 宽度防止最后一个月被遮挡
        // 动态计算宽度：增加每个点的宽度和额外缓冲，防止右侧标签被遮挡
        final double chartWidth = enableScroll
            ? (sortedMonths.length * 70.0 + 60.0)
                .clamp(constraints.maxWidth, double.infinity)
            : constraints.maxWidth;

        // 计算刻度间隔
        final double interval = maxY / 4 == 0 ? 1.0 : maxY / 4;

        // 定义左侧标题配置（用于保持一致性）
        SideTitles leftTitlesConfig() => SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: interval,
              getTitlesWidget: (value, meta) {
                if (value == 0) {
                  return Text('¥0',
                      style: TextStyle(fontSize: 10, color: tokens.textMuted));
                }
                return Text('¥${value.toInt()}',
                    style: TextStyle(fontSize: 10, color: tokens.textMuted));
              },
            );

        // 定义底部标题配置
        SideTitles bottomTitlesConfig({bool showLabels = true}) => SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: 1,
              getTitlesWidget: (value, meta) {
                if (!showLabels) return const Text('');
                if (value % 1 != 0) return const Text('');
                final index = value.toInt();
                if (index >= 0 && index < sortedMonths.length) {
                  final month = sortedMonths[index];
                  if (!enableScroll &&
                      sortedMonths.length > 8 &&
                      index % 2 != 0 &&
                      index != sortedMonths.length - 1) {
                    return const Text('');
                  }
                  return Text(month.substring(5),
                      style: TextStyle(fontSize: 10, color: tokens.textMuted));
                }
                return const Text('');
              },
            );

        // 主图表配置
        LineChartData mainChartData(bool showLeftTitles) => LineChartData(
              lineTouchData: LineTouchData(
                enabled: true,
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (spot) => tokens.cardBackground,
                  getTooltipItems: (touchedSpots) {
                    return touchedSpots.map((spot) {
                      final index = spot.x.toInt();
                      if (index >= 0 && index < sortedMonths.length) {
                        final month = sortedMonths[index];
                        final amount = monthlyAmountData[month] ?? 0;
                        return LineTooltipItem(
                          '$month\n¥${amount.toStringAsFixed(2)}',
                          TextStyle(
                              color: colors.onSurface,
                              fontWeight: FontWeight.bold),
                        );
                      }
                      return const LineTooltipItem('', TextStyle());
                    }).toList();
                  },
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                ),
              ),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: interval, // 显式设置水平网格间隔
                getDrawingHorizontalLine: (value) =>
                    FlLine(color: tokens.divider, strokeWidth: 1),
              ),
              titlesData: FlTitlesData(
                bottomTitles: AxisTitles(
                    sideTitles: bottomTitlesConfig(showLabels: true)),
                leftTitles: AxisTitles(
                    sideTitles: showLeftTitles
                        ? leftTitlesConfig()
                        : const SideTitles(showTitles: false)),
                topTitles: const AxisTitles(
                    sideTitles: SideTitles(
                        showTitles: false, reservedSize: 20)), // 增加顶部预留空间防止数值遮挡
                rightTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30, // 增加右侧预留空间，防止最后一个标签被裁剪
                    getTitlesWidget: (value, meta) => const Text(''),
                  ),
                ),
              ),
              borderData: FlBorderData(
                  show: true,
                  border: Border.all(color: tokens.border, width: 1)),
              minX: 0,
              maxX: sortedMonths.length - 1,
              minY: 0,
              maxY: maxY,
              lineBarsData: [
                LineChartBarData(
                  spots: sortedMonths.asMap().entries.map((entry) {
                    final amount = monthlyAmountData[entry.value] ?? 0;
                    return FlSpot(entry.key.toDouble(), amount);
                  }).toList(),
                  isCurved: true,
                  color: tokens.primaryAccent,
                  barWidth: 3,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) =>
                        FlDotCirclePainter(
                      radius: 3,
                      color: tokens.primaryAccent,
                      strokeWidth: 2,
                      strokeColor: tokens.cardBackground,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        tokens.primaryAccent.withValues(alpha: 0.3),
                        tokens.primaryAccent.withValues(alpha: 0.1),
                      ],
                    ),
                  ),
                ),
              ],
            );

        if (enableScroll) {
          final ScrollController scrollController = ScrollController();
          return Row(
            children: [
              // 固定左侧Y轴
              SizedBox(
                width: 40, // 与 leftTitles reservedSize 一致
                child: LineChart(
                  LineChartData(
                    lineTouchData: const LineTouchData(enabled: false),
                    gridData: const FlGridData(show: false),
                    titlesData: FlTitlesData(
                      bottomTitles: AxisTitles(
                          sideTitles:
                              bottomTitlesConfig(showLabels: false)), // 占位保持对齐
                      leftTitles: AxisTitles(sideTitles: leftTitlesConfig()),
                      topTitles: const AxisTitles(
                          sideTitles: SideTitles(
                              showTitles: false, reservedSize: 20)), // 保持对齐
                      rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                    ),
                    borderData: FlBorderData(show: false),
                    minX: 0,
                    maxX: 0, // 不重要
                    minY: 0,
                    maxY: maxY,
                    lineBarsData: [], // 空数据
                  ),
                ),
              ),
              // 可滚动区域
              Expanded(
                child: Scrollbar(
                  controller: scrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: scrollController,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: chartWidth,
                      child: LineChart(mainChartData(false)), // 不显示左侧标题
                    ),
                  ),
                ),
              ),
            ],
          );
        } else {
          return LineChart(mainChartData(true));
        }
      },
    );
  }

  Widget _buildTopMaterialsCard(
      List<MapEntry<String, num>> topMaterials, String title, String prefix,
      {String? badge}) {
    final tokens = context.tokens;
    final colors = context.colors;
    final double totalValue =
        topMaterials.fold(0.0, (sum, item) => sum + item.value);

    final bool isAmountRanking = (badge ?? title).contains('金额');
    final Color barColor =
        isAmountRanking ? tokens.primaryAccent : tokens.warning;

    return SoftStatsSectionCard(
      title: title,
      badge: badge,
      child: topMaterials.isEmpty
          ? Center(
              child: Text('暂无数据', style: TextStyle(color: tokens.textMuted)))
          : ListView.builder(
              itemCount: topMaterials.length,
              itemBuilder: (context, index) {
                final material = topMaterials[index];
                final percentage =
                    totalValue == 0 ? 0.0 : (material.value / totalValue) * 100;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      SoftStatsRankBadge(index: index),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              material.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: (percentage / 100).clamp(0.0, 1.0),
                                minHeight: 6,
                                backgroundColor: tokens.mutedBackground,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(barColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$prefix${prefix == '¥' ? material.value.toStringAsFixed(2) : material.value}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            '${percentage.toStringAsFixed(1)}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: tokens.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
