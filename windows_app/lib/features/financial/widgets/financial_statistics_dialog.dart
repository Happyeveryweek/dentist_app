import '../../../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'package:dentist_app_windows/widgets/stats/soft_stats_chrome.dart';
import 'dart:ui' as ui; // 导入 dart:ui
import '../../../models/financial_record.dart';
import '../../../models/financial_item.dart';
import '../../../models/patient.dart';
import '../../../screens/financial_detail_screen.dart';
import '../../../widgets/reusable_date_range_picker.dart';
import '../helpers/financial_payment_method_helper.dart';
import '../helpers/patient_charge_rank.dart';
import '../services/financial_statistics_service.dart';

class FinancialStatsDialog extends StatefulWidget {
  final List<FinancialRecord> financialRecords;
  final List<FinancialItem> financialItems;
  final List<Patient> patients;
  final String? searchQuery;
  final DateTime? initialStartDate;
  final DateTime? initialEndDate;
  final String? chargeItemQuery;
  final Future<FinancialStatisticsData> Function()? onRefresh;

  const FinancialStatsDialog({
    Key? key,
    required this.financialRecords,
    required this.financialItems,
    required this.patients,
    this.searchQuery,
    this.initialStartDate,
    this.initialEndDate,
    this.chargeItemQuery,
    this.onRefresh,
  }) : super(key: key);

  @override
  FinancialStatsDialogState createState() => FinancialStatsDialogState();
}

class FinancialStatsDialogState extends State<FinancialStatsDialog> {
  late List<FinancialRecord> _financialRecords;
  late List<FinancialItem> _financialItems;
  late List<Patient> _patients;
  DateTime _startDate = DateTime.now().subtract(const Duration(days: 365));
  DateTime _endDate = DateTime.now();
  String _activePreset = '6m';
  bool _isRefreshing = false;
  bool _showFinancialAmounts = false;
  bool _financialDetailChanged = false;

  // 获取最早的收费日期（用于“全部”时间范围）
  DateTime _getEarliestFinancialDate() {
    if (_financialItems.isEmpty) {
      // 无数据时回退到近12个月的开始
      final now = DateTime.now();
      return DateTime(now.year, now.month - 11, 1);
    }
    DateTime earliest = DateTime(9999);
    for (final item in _financialItems) {
      final d = DateTime(
          item.chargeDate.year, item.chargeDate.month, item.chargeDate.day);
      if (d.isBefore(earliest)) earliest = d;
    }
    return earliest;
  }

  @override
  void initState() {
    super.initState();
    _financialRecords = List<FinancialRecord>.from(widget.financialRecords);
    _financialItems = List<FinancialItem>.from(widget.financialItems);
    _patients = List<Patient>.from(widget.patients);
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
      _startDate = _getEarliestFinancialDate();
      _endDate = DateTime.now();
      _activePreset = 'all'; // 默认是全部
    }
  }

  Future<void> _showCustomDateRangePicker() async {
    final picked = await ReusableDateRangePicker.show(
      context,
      start: _startDate,
      end: _endDate,
      title: '选择日期范围',
    );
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

  List<FinancialItem> _getFilteredItems() {
    return _financialItems.where((item) {
      return _isWithinRange(item.chargeDate);
    }).toList();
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
      end = DateTime(now.year, now.month, now.day);
    } else if (preset == '30d') {
      // 30天：严格的最近30天（包括今天），起始日期是30天前
      start = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 30));
    } else if (preset == '90d') {
      start = now.subtract(const Duration(days: 90));
    } else if (preset == '12m') {
      start = DateTime(now.year, now.month - 11, 1);
      end = DateTime(now.year, now.month, now.day);
    } else if (preset == 'this_year') {
      start = DateTime(now.year, 1, 1);
      end = DateTime(now.year, now.month, now.day);
    } else if (preset == 'last_year') {
      start = DateTime(now.year - 1, 1, 1);
      end = DateTime(now.year - 1, 12, 31);
    } else {
      // 'all'
      start = _getEarliestFinancialDate();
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

  Map<String, double> _calculateMonthlyProcessingFee() {
    final Map<String, double> monthlyData = {};
    final filteredItems = _getFilteredItems();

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
    for (final item in filteredItems) {
      final monthKey = DateFormat('yyyy-MM').format(item.chargeDate);
      monthlyData[monthKey] = (monthlyData[monthKey] ?? 0) + item.processingFee;
    }

    return monthlyData;
  }

  Map<String, double> _calculateMonthlyRevenue() {
    final Map<String, double> monthlyData = {};
    final filteredItems = _getFilteredItems();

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
    for (final item in filteredItems) {
      final monthKey = DateFormat('yyyy-MM').format(item.chargeDate);
      monthlyData[monthKey] = (monthlyData[monthKey] ?? 0) + item.totalPrice;
    }

    return monthlyData;
  }

  Map<String, double> _calculatePaymentMethodTotals() {
    final totals = <String, double>{
      '微信': 0.0,
      '支付宝': 0.0,
      '现金': 0.0,
    };

    for (final item in _getFilteredItems()) {
      final methodKey = _resolvePaymentMethodKey(item.paymentMethod);
      if (methodKey == null) continue;
      final methodName = _paymentMethodDisplayName(methodKey);
      totals[methodName] = (totals[methodName] ?? 0.0) + item.totalPrice;
    }

    return totals;
  }

  String? _resolvePaymentMethodKey(String? value) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    if (normalized.contains('wechat') || normalized.contains('微信')) {
      return 'wechat';
    }
    if (normalized.contains('alipay') || normalized.contains('支付宝')) {
      return 'alipay';
    }
    if (normalized.contains('cash') || normalized.contains('现金')) {
      return 'cash';
    }
    switch (normalized) {
      default:
        return null;
    }
  }

  String _paymentMethodDisplayName(String key) {
    switch (key) {
      case 'alipay':
        return '支付宝';
      case 'cash':
        return '现金';
      case 'wechat':
      default:
        return '微信';
    }
  }

  double _calculateTotalProcessingFee() {
    return _getFilteredItems().fold(0, (sum, item) => sum + item.processingFee);
  }

  int _calculateTotalItems() {
    return _getFilteredItems().length;
  }

  int _calculateTotalPatients() {
    final filteredItems = _getFilteredItems();
    final Set<int> patientIds = {};

    for (final item in filteredItems) {
      final record = _financialRecords.firstWhere(
        (r) => r.id == item.financialRecordId,
        orElse: () => FinancialRecord(
            id: 0,
            patientId: 0,
            totalQuantity: 0,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now()),
      );
      patientIds.add(record.patientId);
    }

    return patientIds.length;
  }

  double _calculateTotalReceived() {
    return _getFilteredItems().fold(0.0, (sum, item) => sum + item.totalPrice);
  }

  double _calculateTotalDebt() {
    final Map<int, double> receivableByPatient = {};
    final Map<int, double> receivedByPatient = {};

    // 按截止日期过滤：只计算结束日期之前的所有财务项目
    final endDate = DateTime(_endDate.year, _endDate.month, _endDate.day);
    final itemsBeforeEndDate = _financialItems.where((item) {
      final itemDate = DateTime(
          item.chargeDate.year, item.chargeDate.month, item.chargeDate.day);
      return itemDate.isBefore(endDate) || itemDate.isAtSameMomentAs(endDate);
    }).toList();

    // 按患者分组计算应收和实收
    for (final item in itemsBeforeEndDate) {
      final record = _financialRecords.firstWhere(
        (r) => r.id == item.financialRecordId,
        orElse: () => FinancialRecord(
            id: 0,
            patientId: 0,
            totalQuantity: 0,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now()),
      );
      final pid = record.patientId;
      receivableByPatient[pid] =
          (receivableByPatient[pid] ?? 0) + item.itemPrice;
      receivedByPatient[pid] = (receivedByPatient[pid] ?? 0) + item.totalPrice;
    }

    // 计算每个患者的欠费，只累加正数欠费
    double totalDebt = 0.0;
    receivableByPatient.forEach((pid, receivable) {
      final received = receivedByPatient[pid] ?? 0.0;
      final debt = receivable - received;
      if (debt > 0) {
        totalDebt += debt;
      }
    });

    return totalDebt;
  }

  List<PatientChargeRank> _calculateTopPatients() {
    return rankPatientsByReceived(
      items: _getFilteredItems(),
      records: _financialRecords,
      patients: _patients,
    );
  }

  double _calculatePatientPercentage(double patientTotal, double grandTotal) {
    if (grandTotal == 0) return 0.0;
    return (patientTotal / grandTotal) * 100;
  }

  List<PatientChargeRank> _calculateTopDebtors() {
    // 欠费按截止日期累计，不受起始日期限制。
    final endDate = DateTime(_endDate.year, _endDate.month, _endDate.day);
    final itemsBeforeEndDate = _financialItems.where((item) {
      final itemDate = DateTime(
          item.chargeDate.year, item.chargeDate.month, item.chargeDate.day);
      return itemDate.isBefore(endDate) || itemDate.isAtSameMomentAs(endDate);
    }).toList();
    return rankPatientsByDebt(
      items: itemsBeforeEndDate,
      records: _financialRecords,
      patients: _patients,
    );
  }

  Future<void> _openPatientFinancialDetail(Patient patient) async {
    final patientId = patient.id;
    if (patientId == null ||
        patientId == 0 ||
        (patientId < 0 && boundReplicaSession == null)) {
      return;
    }
    final changed = await showFinancialDetailDialog(
      context: context,
      patient: patient,
    );
    if (!mounted || changed != true) return;
    _financialDetailChanged = true;
    await _refreshData();
  }

  Widget _patientRankTile({
    required String rankKind,
    required PatientChargeRank rank,
    required Widget child,
  }) {
    return _PatientRankTile(
      rankKind: rankKind,
      rank: rank,
      onTap: () => _openPatientFinancialDetail(rank.patient),
      child: child,
    );
  }

  String _nameInitial(String name) {
    if (name.isEmpty) return '?';
    return name.substring(0, 1);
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    final totalPatients = _calculateTotalPatients();
    final totalItems = _calculateTotalItems();
    final totalReceived = _calculateTotalReceived();
    final paymentMethodTotals = _calculatePaymentMethodTotals();
    final totalDebt = _calculateTotalDebt();
    final totalProcessingFee = _calculateTotalProcessingFee();
    final monthlyRevenueData = _calculateMonthlyRevenue();
    final monthlyProcessingData = _calculateMonthlyProcessingFee();
    final topPatients = _calculateTopPatients();
    final topDebtors = _calculateTopDebtors();
    final searchQuery = widget.searchQuery;
    final chargeItemQuery = widget.chargeItemQuery;

    final sortedRevenueMonths = monthlyRevenueData.keys.toList()..sort();
    final sortedProcessingMonths = monthlyProcessingData.keys.toList()..sort();

    return Scaffold(
      backgroundColor: tokens.pageBackground,
      body: Column(
        children: [
          SoftStatsHeader(
            title: '收费图表统计',
            subtitle: 'Financial Statistics · 收费趋势与排行',
            actions: [
              SoftStatsIconBtn(
                icon: _showFinancialAmounts
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                tooltip: _showFinancialAmounts ? '隐藏金额' : '显示金额',
                accent: true,
                onTap: () {
                  setState(() {
                    _showFinancialAmounts = !_showFinancialAmounts;
                  });
                },
              ),
              SoftStatsIconBtn(
                icon: Icons.refresh,
                tooltip: '刷新',
                busy: _isRefreshing,
                onTap: _isRefreshing ? null : _refreshData,
              ),
              SoftStatsIconBtn(
                icon: Icons.close,
                tooltip: '关闭',
                onTap: () => Navigator.of(context).pop(_financialDetailChanged),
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
            onPickDate: () async {
              await _showCustomDateRangePicker();
            },
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((searchQuery != null && searchQuery.isNotEmpty) ||
                      (chargeItemQuery != null &&
                          chargeItemQuery.isNotEmpty)) ...[
                    SoftStatsInfoBanner(
                      text: '当前显示搜索结果的统计数据：${[
                        if (searchQuery != null && searchQuery.isNotEmpty)
                          '患者搜索"$searchQuery"',
                        if (chargeItemQuery != null &&
                            chargeItemQuery.isNotEmpty)
                          '收费项目"$chargeItemQuery"',
                      ].join('、')}',
                    ),
                    const SizedBox(height: 12),
                  ],
                  _buildSummaryCards(
                    totalPatients,
                    totalItems,
                    totalReceived,
                    totalDebt,
                    totalProcessingFee,
                    paymentMethodTotals,
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final totalW = constraints.maxWidth;
                        final totalH = constraints.maxHeight;
                        const gap = 12.0;
                        double rightW = (totalW / 3) < 480 ? 480 : (totalW / 3);
                        rightW += 40;
                        if (rightW > totalW - 320) {
                          rightW = totalW - 320;
                        }
                        final double leftW = totalW - rightW - gap;

                        // Explicit height so nested Column/Expanded never see Infinity.
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: leftW,
                              height: totalH,
                              child: Column(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: SoftStatsSectionCard(
                                      title: '月度收费趋势',
                                      badge: '金额',
                                      child: _buildMonthlyRevenueChart(
                                          sortedRevenueMonths,
                                          monthlyRevenueData),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Expanded(
                                    flex: 5,
                                    child: SoftStatsSectionCard(
                                      title: '加工费月趋势',
                                      badge: '加工费',
                                      child: _buildMonthlyProcessingChart(
                                          sortedProcessingMonths,
                                          monthlyProcessingData),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    height: 168,
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Expanded(
                                          child: SoftStatsSectionCard(
                                            title: '收费方式占比',
                                            badge: '已聚合',
                                            child: _buildPaymentMethodShare(
                                                paymentMethodTotals),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: SoftStatsSectionCard(
                                            title: '已收 vs 欠费',
                                            badge: '汇总比',
                                            child: _buildReceivedVsDebt(
                                              totalReceived,
                                              totalDebt,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: gap),
                            SizedBox(
                              width: rightW,
                              height: totalH,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                      child:
                                          _buildTopPatientsCard(topPatients)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                      child: _buildTopDebtorsCard(topDebtors)),
                                ],
                              ),
                            ),
                          ],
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
    );
  }

  Widget _buildMonthlyRevenueChart(
      List<String> sortedMonths, Map<String, double> monthlyData) {
    final tokens = context.tokens;
    final colors = context.colors;
    if (sortedMonths.isEmpty) {
      return const Center(child: Text('暂无数据'));
    }

    final maxValue = monthlyData.values.isEmpty
        ? 1
        : monthlyData.values.reduce((a, b) => a > b ? a : b);
    final maxY = maxValue * 1.2;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool enableScroll = sortedMonths.length > 12;
        // 动态计算宽度：增加每个点的宽度和额外缓冲，防止右侧标签被遮挡
        final double chartWidth = enableScroll
            ? (sortedMonths.length * 70.0 + 60.0)
                .clamp(constraints.maxWidth, double.infinity)
            : constraints.maxWidth;

        // 计算刻度间隔
        final double interval = maxY / 4 == 0 ? 1.0 : maxY / 4;

        // 定义左侧标题配置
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
                  // 如果启用滚动，显示所有标签；否则适度稀疏
                  // 始终显示最后一个标签
                  if (!enableScroll &&
                      sortedMonths.length > 8 &&
                      index % 2 != 0 &&
                      index != sortedMonths.length - 1) {
                    return const Text('');
                  }
                  return Text(month.substring(5),
                      style: const TextStyle(fontSize: 10));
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
                        final amount = monthlyData[month] ?? 0;
                        return LineTooltipItem(
                          '$month\n¥${amount.toStringAsFixed(0)}',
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
                        showTitles: false, reservedSize: 20)), // 增加顶部预留空间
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
                    final amount = monthlyData[entry.value] ?? 0;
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
                width: 40,
                child: LineChart(
                  LineChartData(
                    lineTouchData: const LineTouchData(enabled: false),
                    gridData: const FlGridData(show: false),
                    titlesData: FlTitlesData(
                      bottomTitles: AxisTitles(
                          sideTitles: bottomTitlesConfig(showLabels: false)),
                      leftTitles: AxisTitles(sideTitles: leftTitlesConfig()),
                      topTitles: const AxisTitles(
                          sideTitles:
                              SideTitles(showTitles: false, reservedSize: 20)),
                      rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                    ),
                    borderData: FlBorderData(show: false),
                    minX: 0,
                    maxX: 0,
                    minY: 0,
                    maxY: maxY,
                    lineBarsData: [],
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
                      child: LineChart(mainChartData(false)),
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

  Widget _buildMonthlyProcessingChart(
      List<String> sortedMonths, Map<String, double> monthlyData) {
    final tokens = context.tokens;
    final colors = context.colors;
    if (sortedMonths.isEmpty) {
      return const Center(child: Text('暂无数据'));
    }

    final maxValue = monthlyData.values.isEmpty
        ? 1
        : monthlyData.values.reduce((a, b) => a > b ? a : b);
    final maxY = maxValue * 1.2;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool enableScroll = sortedMonths.length > 12;
        final double chartWidth = enableScroll
            ? (sortedMonths.length * 70.0 + 60.0)
                .clamp(constraints.maxWidth, double.infinity)
            : constraints.maxWidth;

        // 计算刻度间隔
        final double interval = maxY / 4 == 0 ? 1.0 : maxY / 4;

        // 定义左侧标题配置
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
                  // 如果启用滚动，显示所有标签；否则适度稀疏
                  // 始终显示最后一个标签
                  if (!enableScroll &&
                      sortedMonths.length > 8 &&
                      index % 2 != 0 &&
                      index != sortedMonths.length - 1) {
                    return const Text('');
                  }
                  return Text(month.substring(5),
                      style: const TextStyle(fontSize: 10));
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
                        final amount = monthlyData[month] ?? 0;
                        return LineTooltipItem(
                          '$month\n¥${amount.toStringAsFixed(0)}',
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
                        showTitles: false, reservedSize: 20)), // 增加顶部预留空间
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
                    final amount = monthlyData[entry.value] ?? 0;
                    return FlSpot(entry.key.toDouble(), amount);
                  }).toList(),
                  isCurved: true,
                  color: tokens.chartPalette[1],
                  barWidth: 3,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) =>
                        FlDotCirclePainter(
                      radius: 3,
                      color: tokens.chartPalette[1],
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
                        tokens.chartPalette[1].withValues(alpha: 0.3),
                        tokens.chartPalette[1].withValues(alpha: 0.1),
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
                width: 40,
                child: LineChart(
                  LineChartData(
                    lineTouchData: const LineTouchData(enabled: false),
                    gridData: const FlGridData(show: false),
                    titlesData: FlTitlesData(
                      bottomTitles: AxisTitles(
                          sideTitles: bottomTitlesConfig(showLabels: false)),
                      leftTitles: AxisTitles(sideTitles: leftTitlesConfig()),
                      topTitles: const AxisTitles(
                          sideTitles:
                              SideTitles(showTitles: false, reservedSize: 20)),
                      rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                    ),
                    borderData: FlBorderData(show: false),
                    minX: 0,
                    maxX: 0,
                    minY: 0,
                    maxY: maxY,
                    lineBarsData: [],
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
                      child: LineChart(mainChartData(false)),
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

  Widget _buildSummaryCards(
    int totalPatients,
    int totalItems,
    double totalReceived,
    double totalDebt,
    double totalProcessingFee,
    Map<String, double> paymentMethodTotals,
  ) {
    final tokens = context.tokens;
    const h = SoftStatsKpiCard.kFixedHeight;
    return SizedBox(
      height: h,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Expanded(
          child: SoftStatsKpiCard(
            label: '总患者数',
            value: totalPatients.toString(),
            icon: Icons.people_alt_outlined,
            accent: tokens.primaryAccent,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SoftStatsKpiCard(
            label: '总记录数',
            value: totalItems.toString(),
            icon: Icons.insert_drive_file_outlined,
            accent: tokens.success,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SoftStatsKpiCard(
            label: '总收费',
            value: _showFinancialAmounts
                ? '¥${totalReceived.toStringAsFixed(0)}'
                : '****',
            icon: Icons.check_circle_outline,
            accent: tokens.warning,
            hint: _showFinancialAmounts ? '' : '已隐藏 · 点眼睛显示',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SoftStatsKpiCard(
            label: '总欠费',
            value: _showFinancialAmounts
                ? '¥${totalDebt.toStringAsFixed(0)}'
                : '****',
            icon: Icons.error_outline,
            accent: tokens.error,
            hint: _showFinancialAmounts ? '' : '隐私遮罩开启',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SoftStatsKpiCard(
            label: '总加工费',
            value: _showFinancialAmounts
                ? '¥${totalProcessingFee.toStringAsFixed(0)}'
                : '****',
            icon: Icons.build_outlined,
            accent: tokens.info,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: _buildPaymentMethodCard(paymentMethodTotals),
        ),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodCard(Map<String, double> paymentMethodTotals) {
    final tokens = context.tokens;
    return SizedBox(
      height: SoftStatsKpiCard.kFixedHeight,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.border),
          boxShadow: tokens.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.payment_rounded, size: 16, color: tokens.textMuted),
                const SizedBox(width: 6),
                Text(
                  '收费方式',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildPaymentMethodChip(
                      methodKey: 'cash',
                      label: '现金',
                      amount: paymentMethodTotals['现金'] ?? 0.0,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildPaymentMethodChip(
                      methodKey: 'alipay',
                      label: '支付宝',
                      amount: paymentMethodTotals['支付宝'] ?? 0.0,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildPaymentMethodChip(
                      methodKey: 'wechat',
                      label: '微信',
                      amount: paymentMethodTotals['微信'] ?? 0.0,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentMethodChip({
    required String methodKey,
    required double amount,
    String? label,
  }) {
    final tokens = context.tokens;
    final iconPath =
        FinancialPaymentMethodHelper.iconAssetPathOrNull(methodKey);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (iconPath != null && iconPath.isNotEmpty) ...[
                Image.asset(iconPath, width: 11, height: 11),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  label ?? methodKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 16,
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount <= 0
                    ? '—'
                    : (_showFinancialAmounts
                        ? '¥${amount.toStringAsFixed(0)}'
                        : '****'),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.colors.onSurface,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshData() async {
    final onRefresh = widget.onRefresh;
    if (onRefresh == null || _isRefreshing) return;

    setState(() {
      _isRefreshing = true;
    });

    try {
      final data = await onRefresh();
      if (!mounted) return;
      setState(() {
        _financialRecords = List<FinancialRecord>.from(data.financialRecords);
        _financialItems = List<FinancialItem>.from(data.financialItems);
        _patients = List<Patient>.from(data.patients);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  Widget _buildPaymentMethodShare(Map<String, double> paymentMethodTotals) {
    final tokens = context.tokens;
    final colors = context.colors;
    final entries = <MapEntry<String, double>>[
      MapEntry('现金', paymentMethodTotals['现金'] ?? 0),
      MapEntry('支付宝', paymentMethodTotals['支付宝'] ?? 0),
      MapEntry('微信', paymentMethodTotals['微信'] ?? 0),
    ];
    final total = entries.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) {
      return Center(
          child: Text('暂无数据', style: TextStyle(color: tokens.textMuted)));
    }
    final palette = [
      tokens.success,
      tokens.info,
      tokens.primaryAccent,
    ];
    final sections = <PieChartSectionData>[];
    for (var i = 0; i < entries.length; i++) {
      final v = entries[i].value;
      if (v <= 0) continue;
      sections.add(PieChartSectionData(
        color: palette[i % palette.length],
        value: v,
        title: '',
        radius: 28,
      ));
    }
    return Row(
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
                '方式\n占比',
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
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < entries.length; i++)
                if (entries[i].value > 0)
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
                            entries[i].key,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        Text(
                          _showFinancialAmounts
                              ? '¥${entries[i].value.toStringAsFixed(0)}'
                              : '****',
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
    );
  }

  Widget _buildReceivedVsDebt(double received, double debt) {
    final tokens = context.tokens;
    final sum = received + debt;
    final recvPct = sum <= 0 ? 0.0 : received * 100 / sum;
    final debtPct = sum <= 0 ? 0.0 : debt * 100 / sum;
    if (sum <= 0) {
      return Center(
          child: Text('暂无数据', style: TextStyle(color: tokens.textMuted)));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SoftStatsRatioBars(
          items: [
            SoftStatsRatioItem(
              label: '已收费',
              pct: recvPct,
              color: tokens.primaryAccent,
              trailing: _showFinancialAmounts
                  ? '${recvPct.toStringAsFixed(0)}%'
                  : '****',
            ),
            SoftStatsRatioItem(
              label: '欠费',
              pct: debtPct,
              color: tokens.error,
              trailing: _showFinancialAmounts
                  ? '${debtPct.toStringAsFixed(0)}%'
                  : '****',
            ),
          ],
        ),
        Text(
          '由「总收费 / 总欠费」直接派生；金额随隐私遮罩显示 ****。',
          style: TextStyle(
            fontSize: 11,
            color: tokens.textMuted,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  Widget _buildTopPatientsCard(List<PatientChargeRank> topPatients) {
    final tokens = context.tokens;
    final colors = context.colors;
    final grandTotal =
        topPatients.fold(0.0, (double sum, item) => sum + item.amount);
    return _buildListCard(
      '患者收费统计',
      Icons.person_search,
      topPatients.map((rank) {
        final percentage = _calculatePatientPercentage(rank.amount, grandTotal);
        final name = rank.patient.name;
        return _patientRankTile(
          rankKind: 'charge',
          rank: rank,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 12,
                      backgroundColor:
                          tokens.primaryAccent.withValues(alpha: 0.1),
                      child: Text(
                        _nameInitial(name),
                        style: TextStyle(
                            color: tokens.primaryAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 11),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurface),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '¥${rank.amount.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: tokens.primaryAccent,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${percentage.toStringAsFixed(1)}%',
                        style:
                            TextStyle(fontSize: 11, color: tokens.textMuted)),
                    Icon(Icons.chevron_right,
                        size: 16, color: tokens.textMuted),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: percentage / 100,
                  backgroundColor: tokens.divider,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(tokens.primaryAccent),
                ),
              ],
            ),
          ),
        );
      }).toList(),
      badge: '前 20 名',
    );
  }

  Widget _buildTopDebtorsCard(List<PatientChargeRank> topDebtors) {
    final tokens = context.tokens;
    final colors = context.colors;
    return _buildListCard(
      '患者欠费排行',
      Icons.money_off_csred_outlined,
      topDebtors.map((rank) {
        final name = rank.patient.name;
        return _patientRankTile(
          rankKind: 'debt',
          rank: rank,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: tokens.error.withValues(alpha: 0.1),
                  child: Icon(Icons.person, color: tokens.error, size: 14),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 96,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '¥${rank.amount.toStringAsFixed(0)}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: tokens.error,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: tokens.textMuted),
              ],
            ),
          ),
        );
      }).toList(),
      badge: '前 30 名',
    );
  }

  Widget _buildListCard(String title, IconData icon, List<Widget> children,
      {String? badge}) {
    final tokens = context.tokens;
    return SoftStatsSectionCard(
      title: title,
      badge: badge,
      child: children.isEmpty
          ? Center(
              child: Text('暂无数据', style: TextStyle(color: tokens.textMuted)))
          : ListView(children: children),
    );
  }
}

class _PatientRankTile extends StatefulWidget {
  const _PatientRankTile({
    required this.rankKind,
    required this.rank,
    required this.onTap,
    required this.child,
  });

  final String rankKind;
  final PatientChargeRank rank;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_PatientRankTile> createState() => _PatientRankTileState();
}

class _PatientRankTileState extends State<_PatientRankTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final patientId = widget.rank.patient.id;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        key: ValueKey('patient-${widget.rankKind}-rank-$patientId'),
        mouseCursor: SystemMouseCursors.click,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        onTap: widget.onTap,
        child: AnimatedContainer(
          key: ValueKey('patient-${widget.rankKind}-rank-bg-$patientId'),
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: _hovered
                ? context.tokens.listItemHoverBackground
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
