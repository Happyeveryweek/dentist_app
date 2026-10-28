import 'finance_ui_style.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/financial_record.dart';
import '../../../models/financial_item.dart';
import '../../../providers/financial_provider.dart';
import '../../../utils/datetime_formatter.dart';
import '../helpers/financial_payment_method_helper.dart';
import '../../../widgets/modern_date_range_picker.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../../../widgets/stats_mobile_chrome.dart';
import 'compact_stat_card.dart';
import 'payment_status_chart.dart';

/// 财务统计图表对话框 - 移动端版本
class FinancialStatisticsDialog extends StatefulWidget {
  final List<FinancialRecord> financialRecords;
  final Map<int, List<FinancialItem>> recordItemsMap;
  final FinancialProvider financialProvider;
  final DateTime? initialStartDate;
  final DateTime? initialEndDate;
  final bool isLoading;
  final int loadedRecordCount;
  final int? totalRecordCount;
  final String? errorMessage;

  const FinancialStatisticsDialog({
    super.key,
    required this.financialRecords,
    required this.recordItemsMap,
    required this.financialProvider,
    this.initialStartDate,
    this.initialEndDate,
    this.isLoading = false,
    this.loadedRecordCount = 0,
    this.totalRecordCount,
    this.errorMessage,
  });

  @override
  State<FinancialStatisticsDialog> createState() =>
      _FinancialStatisticsDialogState();
}

class _FinancialStatisticsDialogState extends State<FinancialStatisticsDialog>
    with SingleTickerProviderStateMixin {
  late DateTime _startDate;
  late DateTime _endDate;

  TabController? _tabController;
  bool _hideAmounts = true;

  List<FinancialItem> _getItemsForRecord(FinancialRecord record) {
    final id = record.id;
    if (id == null) return [];
    return widget.recordItemsMap[id] ?? [];
  }

  // 预设时间范围
  final List<Map<String, dynamic>> _presets = [
    {'label': '本月', 'key': 'this_month'},
    {'label': '上月', 'key': 'last_month'},
    {'label': '近90天', 'key': '90d'},
    {'label': '今年', 'key': 'this_year'},
    {'label': '全部', 'key': 'all'},
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _setInitialDateRange();
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  void _setInitialDateRange() {
    final initialStart = widget.initialStartDate;
    final initialEnd = widget.initialEndDate;
    if (initialStart != null && initialEnd != null) {
      _startDate = initialStart;
      _endDate = initialEnd;
      return;
    }
    final now = DateTimeFormatter.nowLocal();
    _startDate = _getEarliestFinancialDate();
    _endDate = DateTime(now.year, now.month, now.day);
  }

  /// 获取最早的财务记录日期（基于收费日期，与统计逻辑一致）
  DateTime _getEarliestFinancialDate() {
    if (widget.financialRecords.isEmpty) {
      final now = DateTimeFormatter.nowLocal();
      return DateTime(now.year, now.month - 11, 1);
    }

    DateTime earliest = DateTime(9999);

    // 遍历所有财务项目，找到最早的收费日期
    for (final record in widget.financialRecords) {
      final items = _getItemsForRecord(record);
      if (items.isNotEmpty) {
        for (final item in items) {
          final date = DateTime(
            item.chargeDate.year,
            item.chargeDate.month,
            item.chargeDate.day,
          );
          if (date.isBefore(earliest)) {
            earliest = date;
          }
        }
      }
    }

    // 如果没有找到任何项目，使用记录创建时间作为后备
    if (earliest.year == 9999) {
      for (final record in widget.financialRecords) {
        final date = DateTime(
          record.createdAt.year,
          record.createdAt.month,
          record.createdAt.day,
        );
        if (date.isBefore(earliest)) {
          earliest = date;
        }
      }
    }

    return earliest;
  }

  /// 应用预设时间范围
  void _applyPreset(String preset) {
    final now = DateTimeFormatter.nowLocal();
    DateTime start;
    DateTime end = DateTime(now.year, now.month, now.day);

    switch (preset) {
      case 'this_month':
        start = DateTime(now.year, now.month, 1);
        break;
      case 'last_month':
        final lastMonth = DateTime(now.year, now.month - 1);
        start = DateTime(lastMonth.year, lastMonth.month, 1);
        end = DateTime(lastMonth.year, lastMonth.month + 1, 0);
        break;

      case '90d':
        start = now.subtract(const Duration(days: 89));
        break;
      case 'this_year':
        start = DateTime(now.year, 1, 1);
        break;
      case 'all':
        start = _getEarliestFinancialDate();
        end = DateTimeFormatter.nowLocal();
        break;
      default:
        start = DateTime(now.year, now.month - 2, 1);
    }

    setState(() {
      _startDate = start;
      _endDate = end;
    });
  }

  /// 检查预设是否激活
  bool _isPresetActive(String preset) {
    final now = DateTimeFormatter.nowLocal();
    final s = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final e = DateTime(_endDate.year, _endDate.month, _endDate.day);

    switch (preset) {
      case 'this_month':
        final ps = DateTime(now.year, now.month, 1);
        final pe = DateTime(now.year, now.month, now.day);
        return s.isAtSameMomentAs(ps) && e.isAtSameMomentAs(pe);
      case 'last_month':
        final lastMonth = DateTime(now.year, now.month - 1);
        final ps = DateTime(lastMonth.year, lastMonth.month, 1);
        final pe = DateTime(lastMonth.year, lastMonth.month + 1, 0);
        return s.isAtSameMomentAs(ps) && e.isAtSameMomentAs(pe);

      case '90d':
        final ps = now.subtract(const Duration(days: 89));
        final psNormalized = DateTime(ps.year, ps.month, ps.day);
        final pe = DateTime(now.year, now.month, now.day);
        return s.isAtSameMomentAs(psNormalized) && e.isAtSameMomentAs(pe);
      case 'this_year':
        final ps = DateTime(now.year, 1, 1);
        final pe = DateTime(now.year, now.month, now.day);
        return s.isAtSameMomentAs(ps) && e.isAtSameMomentAs(pe);
      case 'all':
        final ps = _getEarliestFinancialDate();
        final pe = DateTime(now.year, now.month, now.day);
        return s.isAtSameMomentAs(ps) && e.isAtSameMomentAs(pe);
      default:
        return false;
    }
  }

  /// 判断记录是否在时间范围内
  bool _isWithinRange(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    final s = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final e = DateTime(_endDate.year, _endDate.month, _endDate.day);
    return (d.isAtSameMomentAs(s) || d.isAfter(s)) &&
        (d.isAtSameMomentAs(e) || d.isBefore(e));
  }

  /// 获取过滤后的记录
  List<FinancialRecord> _getFilteredRecords() {
    return widget.financialRecords
        .where((record) => _isWithinRange(record.createdAt))
        .toList();
  }

  /// 获取过滤后的财务项目（按收费日期过滤，与Windows端逻辑一致）
  List<FinancialItem> _getFilteredItems() {
    final List<FinancialItem> allItems = [];

    // 获取所有财务项目
    for (final record in widget.financialRecords) {
      allItems.addAll(_getItemsForRecord(record));
    }

    // 按收费日期过滤（与Windows端一致）
    return allItems.where((item) {
      return _isWithinRange(item.chargeDate);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StatsMobileTheme.bg,
      appBar: StatsGradientAppBar(
        title: '财务统计图表',
        gradient: StatsMobileTheme.financeGradient,
        accent: StatsMobileTheme.financeAccent,
        tabController: _tabController,
        actions: [
          StatsGlassIconButton(
            icon:
                _hideAmounts
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
            tooltip: _hideAmounts ? '显示金额' : '隐藏金额',
            onTap: () => setState(() => _hideAmounts = !_hideAmounts),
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
          if (widget.isLoading || widget.errorMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: StatsProgressiveLoadCard(
                accent: StatsMobileTheme.financeAccent,
                loaded: widget.loadedRecordCount,
                total: widget.totalRecordCount,
                errorMessage: widget.errorMessage,
              ),
            ),
          _buildDateRangeSelector(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOverviewTab(),
                _buildTrendTab(),
                _buildRankingTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 构建时间范围选择器
  Widget _buildDateRangeSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: StatsDateFilterCard(
        rangeText:
            '${DateFormat('yyyy-MM-dd').format(_startDate)} 至 ${DateFormat('yyyy-MM-dd').format(_endDate)}',
        accent: StatsMobileTheme.financeAccent,
        soft: StatsMobileTheme.financeAccentSoft,
        presets: _presets,
        isActive: _isPresetActive,
        onPreset: _applyPreset,
        onCustom: _showCustomDatePicker,
      ),
    );
  }

  /// 显示自定义日期选择器 - 使用新的美观组件
  Future<void> _showCustomDatePicker() async {
    await showPickerSheet(
      context: context,
      builder:
          (context) => ModernDateRangePicker(
            accentColor: FinanceUiStyle.accent,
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

  /// 构建概览标签页
  Widget _buildOverviewTab() {
    final filteredItems = _getFilteredItems();

    final totalItems = filteredItems.length;
    final totalCollected = filteredItems.fold<double>(
      0.0,
      (sum, item) => sum + item.totalPrice,
    );
    final totalOutstanding = _calculateTotalDebtByPatient();
    final totalProcessingFee = filteredItems.fold<double>(
      0.0,
      (sum, item) => sum + item.processingFee,
    );
    final uniquePatients = _calculateTotalPatients();
    final paymentMethodTotals = _calculatePaymentMethodTotals();
    final receivable = totalCollected + totalOutstanding;
    final collectedPct =
        receivable > 0 ? totalCollected / receivable * 100 : 0.0;
    final outstandingPct =
        receivable > 0 ? totalOutstanding / receivable * 100 : 0.0;
    final money = NumberFormat('#,##0');

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsHeroMetricCard(
            label: '已收费',
            value: '¥${money.format(totalCollected)}',
            subtitle: '占总应收 ${collectedPct.toStringAsFixed(1)}%',
            accent: const Color(0xFF16A34A),
            icon: Icons.payments_outlined,
            obscure: _hideAmounts,
          ),
          Row(
            children: [
              Expanded(
                child: CompactStatCard(
                  title: '患者数',
                  value: uniquePatients.toString(),
                  icon: Icons.people_outline,
                  color: FinanceUiStyle.accent,
                  prefix: '',
                  unit: '人',
                  obscure: _hideAmounts,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CompactStatCard(
                  title: '记录数',
                  value: totalItems.toString(),
                  icon: Icons.receipt_long_outlined,
                  color: FinanceUiStyle.accent,
                  prefix: '',
                  unit: '条收费项',
                  obscure: _hideAmounts,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: CompactStatCard(
                  title: '欠费',
                  value: money.format(totalOutstanding),
                  icon: Icons.warning_amber_rounded,
                  color: const Color(0xFFDC2626),
                  prefix: '¥',
                  unit: '${outstandingPct.toStringAsFixed(1)}%',
                  obscure: _hideAmounts,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CompactStatCard(
                  title: '加工费',
                  value: money.format(totalProcessingFee),
                  icon: Icons.build_outlined,
                  color: const Color(0xFF0D9488),
                  prefix: '¥',
                  unit: '累计',
                  obscure: _hideAmounts,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildPaymentMethodSummaryCard(paymentMethodTotals),
          const SizedBox(height: 10),
          PaymentStatusChart(
            totalCollected: totalCollected,
            totalOutstanding: totalOutstanding,
            obscure: _hideAmounts,
          ),
        ],
      ),
    );
  }

  /// 构建趋势标签页
  Widget _buildTrendTab() {
    final filteredRecords = _getFilteredRecords();
    final monthlyData = _calculateMonthlyData(filteredRecords);
    final monthlyProcessingData = _calculateMonthlyProcessingFee();
    final months = monthlyData.keys.toList()..sort();
    String? peakMonth;
    double peakValue = -1;
    for (final m in months) {
      final v = monthlyData[m]?['collected'] ?? 0.0;
      if (v > peakValue) {
        peakValue = v;
        peakMonth = m;
      }
    }
    final peakLabel =
        peakMonth == null
            ? null
            : '峰值 ${int.tryParse(peakMonth.split('-').last) ?? peakMonth}月';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
      child: Column(
        children: [
          StatsSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatsCardHeader(
                  title: '月度收费趋势',
                  trailing: peakLabel,
                  trailingColor: const Color(0xFF9B6200),
                ),
                _buildLineChartCard(
                  months: months,
                  values: [
                    for (final m in months) monthlyData[m]?['collected'] ?? 0.0,
                  ],
                  color: StatsMobileTheme.financeAccent,
                  fillTop: FinanceUiStyle.accent,
                ),
              ],
            ),
          ),
          StatsSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StatsCardHeader(title: '加工费月趋势'),
                _buildLineChartCard(
                  months: months,
                  values: [
                    for (final m in months) monthlyProcessingData[m] ?? 0.0,
                  ],
                  color: const Color(0xFF14B8A6),
                  fillTop: const Color(0xFF14B8A6),
                  height: 120,
                ),
              ],
            ),
          ),
          _buildMonthlyDetailCard(monthlyData, monthlyProcessingData),
        ],
      ),
    );
  }

  Widget _buildLineChartCard({
    required List<String> months,
    required List<double> values,
    required Color color,
    required Color fillTop,
    double height = 168,
  }) {
    if (months.isEmpty) {
      return const SizedBox(
        height: 120,
        child: Center(
          child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
        ),
      );
    }
    final maxV = values.fold<double>(0, (m, v) => v > m ? v : m);
    final spots = <FlSpot>[
      for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i]),
    ];
    final labelIndexes = <int>{0, months.length - 1};
    if (months.length > 2) {
      labelIndexes.add(months.length ~/ 3);
      labelIndexes.add((months.length * 2) ~/ 3);
    }

    return Container(
      height: height,
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8FAFF), Colors.white],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEEF1F6)),
      ),
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: maxV <= 0 ? 1 : maxV * 1.15,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final i = value.round();
                  if (!labelIndexes.contains(i) ||
                      i < 0 ||
                      i >= months.length) {
                    return const SizedBox.shrink();
                  }
                  final parts = months[i].split('-');
                  final label =
                      parts.length == 2
                          ? '${parts[0].substring(2)}-${parts[1]}'
                          : months[i];
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            handleBuiltInTouches: true,
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => const Color(0xFF1F2937),
              getTooltipItems: (touched) {
                return touched.map((t) {
                  final i = t.x.round();
                  final month = (i >= 0 && i < months.length) ? months[i] : '';
                  final mon =
                      month.contains('-')
                          ? '${int.tryParse(month.split('-').last) ?? ''}'
                          : month;
                  final amount = NumberFormat('#,##0').format(t.y);
                  return LineTooltipItem(
                    _hideAmounts ? '$mon月 · ••••' : '$mon月 · ¥$amount',
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  );
                }).toList();
              },
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              color: color,
              barWidth: 2.5,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                checkToShowDot: (spot, bar) => spot.y == maxV && maxV > 0,
                getDotPainter:
                    (spot, percent, bar, index) => FlDotCirclePainter(
                      radius: 4.5,
                      color: Colors.white,
                      strokeWidth: 2.5,
                      strokeColor: color,
                    ),
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    fillTop.withValues(alpha: 0.28),
                    fillTop.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthlyDetailCard(
    Map<String, Map<String, double>> monthlyData,
    Map<String, double> processingData,
  ) {
    final months = monthlyData.keys.toList()..sort();
    final recent = months.reversed.take(4).toList();
    final maxCollected = recent.fold<double>(0, (m, k) {
      final v = monthlyData[k]?['collected'] ?? 0.0;
      return v > m ? v : m;
    });
    final maxProc = recent.fold<double>(0, (m, k) {
      final v = processingData[k] ?? 0.0;
      return v > m ? v : m;
    });
    final money = NumberFormat('#,##0');

    return StatsSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsCardHeader(
            title: '月度明细',
            trailing: recent.isEmpty ? null : '近 ${recent.length} 月',
            trailingColor: StatsMobileTheme.financeAccent,
          ),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: Text('暂无数据')),
            )
          else
            ...recent.map((month) {
              final collected = monthlyData[month]?['collected'] ?? 0.0;
              final proc = processingData[month] ?? 0.0;
              final monNum = month.split('-').last;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 42,
                      child: Text(
                        '${int.tryParse(monNum) ?? monNum}月',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4B5563),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value:
                                  maxCollected <= 0
                                      ? 0
                                      : (collected / maxCollected).clamp(
                                        0.0,
                                        1.0,
                                      ),
                              minHeight: 5,
                              backgroundColor: const Color(0xFFE5EAF2),
                              valueColor: const AlwaysStoppedAnimation(
                                FinanceUiStyle.accent,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value:
                                  maxProc <= 0
                                      ? 0
                                      : (proc / maxProc).clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: const Color(0xFFE5EAF2),
                              valueColor: const AlwaysStoppedAnimation(
                                Color(0xFF14B8A6),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 72,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          _hideAmounts ? '••••' : '¥${money.format(collected)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              '蓝条 = 收费 · 青条 = 加工费',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: Color(0xFF9CA3AF)),
            ),
          ),
        ],
      ),
    );
  }

  /// 计算月度数据（与Windows端逻辑完全一致）
  Map<String, Map<String, double>> _calculateMonthlyData(
    List<FinancialRecord> records,
  ) {
    final Map<String, Map<String, double>> monthlyData = {};
    final filteredItems = _getFilteredItems();

    // 生成时间范围内的所有月份
    DateTime currentMonth = DateTime(_startDate.year, _startDate.month, 1);
    final endMonth = DateTime(_endDate.year, _endDate.month, 1);

    while (currentMonth.isBefore(endMonth) ||
        currentMonth.isAtSameMomentAs(endMonth)) {
      final monthKey = DateFormat('yyyy-MM').format(currentMonth);
      monthlyData[monthKey] = {
        'receivable': 0.0,
        'collected': 0.0,
        'outstanding': 0.0,
        'records': 0.0,
      };
      currentMonth = DateTime(currentMonth.year, currentMonth.month + 1, 1);
    }

    // 填充实际数据（按收费日期分组，与Windows端一致）
    for (final item in filteredItems) {
      final monthKey = DateFormat('yyyy-MM').format(item.chargeDate);
      final data = monthlyData[monthKey];
      if (data != null) {
        data['receivable'] = (data['receivable'] ?? 0) + item.itemPrice;
        data['collected'] = (data['collected'] ?? 0) + item.totalPrice;
        data['outstanding'] =
            (data['outstanding'] ?? 0) + (item.itemPrice - item.totalPrice);
        data['records'] = (data['records'] ?? 0) + 1;
      }
    }

    return monthlyData;
  }

  /// 计算月度加工费数据（与Windows端逻辑一致）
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
      if (monthlyData.containsKey(monthKey)) {
        monthlyData[monthKey] =
            (monthlyData[monthKey] ?? 0) + item.processingFee;
      }
    }

    return monthlyData;
  }

  Map<String, double> _calculatePaymentMethodTotals() {
    final totals = <String, double>{
      FinancialPaymentMethodHelper.displayName('wechat'): 0.0,
      FinancialPaymentMethodHelper.displayName('alipay'): 0.0,
      FinancialPaymentMethodHelper.displayName('cash'): 0.0,
    };

    for (final item in _getFilteredItems()) {
      final methodName = FinancialPaymentMethodHelper.displayName(
        item.paymentMethod,
      );
      if (methodName.isEmpty) {
        continue;
      }
      totals[methodName] = (totals[methodName] ?? 0.0) + item.totalPrice;
    }

    return totals;
  }

  /// 构建排行标签页
  Widget _buildRankingTab() {
    final topPatientsByOutstanding = _calculateTopPatientsByOutstanding();
    final topPatientsByAmount = _calculateTopPatientsByAmount();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
      child: Column(
        children: [
          _buildTopPatientsOutstandingCard(
            topPatientsByOutstanding,
            '患者欠费排行 (前20名)',
          ),
          const SizedBox(height: 10),
          _buildTopPatientsCard(topPatientsByAmount, '患者收费排行 (按金额)'),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodSummaryCard(
    Map<String, double> paymentMethodTotals,
  ) {
    final entries = [
      (
        'wechat',
        FinancialPaymentMethodHelper.displayName('wechat'),
        const Color(0xFF22C55E),
        const Color(0xFFE8F8EF),
        Icons.chat_bubble_rounded,
      ),
      (
        'cash',
        FinancialPaymentMethodHelper.displayName('cash'),
        const Color(0xFFEAB308),
        const Color(0xFFFFF8E6),
        Icons.payments_rounded,
      ),
      (
        'alipay',
        FinancialPaymentMethodHelper.displayName('alipay'),
        const Color(0xFF3B82F6),
        const Color(0xFFE8F1FF),
        Icons.account_balance_wallet_rounded,
      ),
    ];
    final total = paymentMethodTotals.values.fold<double>(0, (s, v) => s + v);
    final money = NumberFormat('#,##0');

    return StatsSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatsCardHeader(title: '收费方式统计'),
          ...entries.map((e) {
            final amount = paymentMethodTotals[e.$2] ?? 0.0;
            final ratio = total > 0 ? amount / total : 0.0;
            final iconPath = FinancialPaymentMethodHelper.iconAssetPathOrNull(
              e.$1,
            );
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: e.$4,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child:
                        iconPath != null
                            ? Image.asset(
                              iconPath,
                              width: 18,
                              height: 18,
                              errorBuilder:
                                  (_, __, ___) =>
                                      Icon(e.$5, size: 16, color: e.$3),
                            )
                            : Icon(e.$5, size: 16, color: e.$3),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Text(
                              e.$2,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF374151),
                              ),
                            ),
                            const Spacer(),
                            SingleLineAmountText(
                              text:
                                  _hideAmounts
                                      ? '••••'
                                      : '¥${money.format(amount)}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF111827),
                              ),
                              alignment: Alignment.centerRight,
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: ratio.clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: const Color(0xFFEEF1F6),
                            valueColor: AlwaysStoppedAnimation<Color>(e.$3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  /// 按患者维度计算总欠费（按截止日期计算累计欠费）
  double _calculateTotalDebtByPatient() {
    final Map<int, double> receivableByPatient = {};
    final Map<int, double> receivedByPatient = {};

    // 获取所有财务项目
    final List<FinancialItem> allItems = [];
    for (final record in widget.financialRecords) {
      allItems.addAll(_getItemsForRecord(record));
    }

    // 按截止日期过滤：只计算结束日期之前的所有财务项目
    final endDate = DateTime(_endDate.year, _endDate.month, _endDate.day);
    final itemsBeforeEndDate =
        allItems.where((item) {
          final itemDate = DateTime(
            item.chargeDate.year,
            item.chargeDate.month,
            item.chargeDate.day,
          );
          return itemDate.isBefore(endDate) ||
              itemDate.isAtSameMomentAs(endDate);
        }).toList();

    // 按患者分组计算应收和实收
    for (final item in itemsBeforeEndDate) {
      // 找到对应的财务记录获取患者ID
      final record = widget.financialRecords.firstWhere(
        (r) => r.id == item.financialRecordId,
        orElse:
            () => FinancialRecord(
              id: 0,
              patientId: 0,
              totalQuantity: 0,
              createdAt: DateTimeFormatter.nowLocal(),
              updatedAt: DateTimeFormatter.nowLocal(),
            ),
      );
      final pid = record.patientId;
      receivableByPatient[pid] =
          (receivableByPatient[pid] ?? 0) + item.itemPrice;
      receivedByPatient[pid] = (receivedByPatient[pid] ?? 0) + item.totalPrice;
    }

    // 计算每个患者的欠费，只累加正数欠费
    double totalDebt = 0.0;
    for (final entry in receivableByPatient.entries) {
      final pid = entry.key;
      final receivable = entry.value;
      final received = receivedByPatient[pid] ?? 0.0;
      final debt = receivable - received;
      if (debt > 0) {
        totalDebt += debt;
      }
    }

    return totalDebt;
  }

  /// 计算患者欠费排行（按截止日期计算累计欠费）
  List<MapEntry<String, double>> _calculateTopPatientsByOutstanding() {
    final Map<int, double> receivableByPatient = {};
    final Map<int, double> receivedByPatient = {};

    // 获取所有财务项目
    final List<FinancialItem> allItems = [];
    for (final record in widget.financialRecords) {
      allItems.addAll(_getItemsForRecord(record));
    }

    // 按截止日期过滤：只计算结束日期之前的所有财务项目
    final endDate = DateTime(_endDate.year, _endDate.month, _endDate.day);
    final itemsBeforeEndDate =
        allItems.where((item) {
          final itemDate = DateTime(
            item.chargeDate.year,
            item.chargeDate.month,
            item.chargeDate.day,
          );
          return itemDate.isBefore(endDate) ||
              itemDate.isAtSameMomentAs(endDate);
        }).toList();

    // 按患者分组计算应收和实收
    for (final item in itemsBeforeEndDate) {
      final record = widget.financialRecords.firstWhere(
        (r) => r.id == item.financialRecordId,
        orElse:
            () => FinancialRecord(
              id: 0,
              patientId: 0,
              totalQuantity: 0,
              createdAt: DateTimeFormatter.nowLocal(),
              updatedAt: DateTimeFormatter.nowLocal(),
            ),
      );
      final pid = record.patientId;
      receivableByPatient[pid] =
          (receivableByPatient[pid] ?? 0) + item.itemPrice;
      receivedByPatient[pid] = (receivedByPatient[pid] ?? 0) + item.totalPrice;
    }

    // 计算欠费金额（只包含有欠费的患者）
    final Map<String, double> patientDebts = {};
    for (final entry in receivableByPatient.entries) {
      final pid = entry.key;
      final receivable = entry.value;
      final received = receivedByPatient[pid] ?? 0.0;
      final debt = receivable - received;
      if (debt > 0) {
        // 找到患者姓名
        String patientName = '未知患者';
        for (final record in widget.financialRecords) {
          if (record.patientId == pid) {
            patientName = record.patientName ?? '未知患者';
            break;
          }
        }
        patientDebts[patientName] = debt;
      }
    }

    final sortedDebtors =
        patientDebts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    return sortedDebtors.take(30).toList();
  }

  /// 计算患者排行（按金额，与Windows端逻辑完全一致）
  List<MapEntry<String, double>> _calculateTopPatientsByAmount() {
    final Map<String, double> patientTotals = {};
    final filteredItems = _getFilteredItems();

    // 按患者分组计算总收费金额（与Windows端逻辑一致）
    for (final item in filteredItems) {
      final record = widget.financialRecords.firstWhere(
        (r) => r.id == item.financialRecordId,
        orElse:
            () => FinancialRecord(
              id: 0,
              patientId: 0,
              totalQuantity: 0,
              createdAt: DateTimeFormatter.nowLocal(),
              updatedAt: DateTimeFormatter.nowLocal(),
            ),
      );

      // 找到患者姓名
      final name = record.patientName;
      String patientName = name != null && name.isNotEmpty ? name : '未知患者';

      patientTotals[patientName] =
          (patientTotals[patientName] ?? 0) + item.totalPrice;
    }

    final sortedPatients =
        patientTotals.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

    return sortedPatients.take(20).toList();
  }

  /// 构建患者欠费排行卡片
  Widget _buildTopPatientsOutstandingCard(
    List<MapEntry<String, double>> topPatients,
    String title,
  ) {
    return StatsSectionCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsCardHeader(title: title, trailingColor: const Color(0xFFDC2626)),
          if (topPatients.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('暂无欠费患者', style: TextStyle(color: Colors.grey)),
              ),
            )
          else
            ...List.generate(topPatients.length, (index) {
              final patient = topPatients[index];
              final rank = index + 1;
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          index == topPatients.length - 1
                              ? Colors.transparent
                              : const Color(0xFFF0F2F6),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    StatsRankBadge(rank: rank),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        patient.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SingleLineAmountText(
                      text:
                          _hideAmounts
                              ? '••••'
                              : '¥${NumberFormat('#,##0').format(patient.value)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFDC2626),
                      ),
                      alignment: Alignment.centerRight,
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  /// 构建患者排行卡片
  Widget _buildTopPatientsCard(
    List<MapEntry<String, double>> topPatients,
    String title,
  ) {
    return StatsSectionCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsCardHeader(title: title),
          if (topPatients.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
              ),
            )
          else
            ...List.generate(topPatients.length, (index) {
              final patient = topPatients[index];
              final rank = index + 1;
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          index == topPatients.length - 1
                              ? Colors.transparent
                              : const Color(0xFFF0F2F6),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    StatsRankBadge(rank: rank),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        patient.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SingleLineAmountText(
                      text:
                          _hideAmounts
                              ? '••••'
                              : '¥${NumberFormat('#,##0').format(patient.value)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                      alignment: Alignment.centerRight,
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  /// 计算总患者数（与Windows端逻辑一致）
  int _calculateTotalPatients() {
    final filteredItems = _getFilteredItems();
    final Set<int> patientIds = {};

    for (final item in filteredItems) {
      final record = widget.financialRecords.firstWhere(
        (r) => r.id == item.financialRecordId,
        orElse:
            () => FinancialRecord(
              id: 0,
              patientId: 0,
              totalQuantity: 0,
              createdAt: DateTimeFormatter.nowLocal(),
              updatedAt: DateTimeFormatter.nowLocal(),
            ),
      );
      patientIds.add(record.patientId);
    }

    return patientIds.length;
  }
}
