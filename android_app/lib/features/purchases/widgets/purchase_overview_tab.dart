import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/purchase_record.dart';
import '../../../models/purchase_item.dart';
import '../../../widgets/stats_mobile_chrome.dart';
import '../services/purchase_amount_formatter.dart';

/// 采购统计概览 Tab
class PurchaseOverviewTab extends StatelessWidget {
  final List<PurchaseRecord> filteredRecords;
  final List<PurchaseItem> filteredItems;
  final VoidCallback? onOpenRanking;

  const PurchaseOverviewTab({
    super.key,
    required this.filteredRecords,
    required this.filteredItems,
    this.onOpenRanking,
  });

  @override
  Widget build(BuildContext context) {
    final totalRecords = filteredRecords.length;
    final totalAmount = filteredRecords.fold<double>(
      0.0,
      (sum, record) => sum + record.totalAmount,
    );
    final totalQuantity = filteredRecords.fold<int>(
      0,
      (sum, record) => sum + record.totalQuantity,
    );
    final uniqueMaterials =
        filteredItems.map((item) => item.materialName).toSet().length;
    final supplierTotals = <String, double>{};
    for (final record in filteredRecords) {
      final name =
          (record.supplier == null || record.supplier!.isEmpty)
              ? '未填写供应商'
              : record.supplier!;
      supplierTotals[name] = (supplierTotals[name] ?? 0) + record.totalAmount;
    }
    final uniqueSuppliers = supplierTotals.length;
    final averageAmount = totalRecords > 0 ? totalAmount / totalRecords : 0.0;
    final averageUnit = totalQuantity > 0 ? totalAmount / totalQuantity : 0.0;
    final fmt = NumberFormat('#,##0.##');

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsHeroMetricCard(
            label: '总采购额',
            value: PurchaseAmountFormatter.formatCurrency(totalAmount),
            subtitle:
                '$totalRecords 笔记录 · 均单 ${PurchaseAmountFormatter.formatCurrency(averageAmount)}',
            accent: const Color(0xFF0D9488),
            icon: Icons.payments_outlined,
          ),
          Row(
            children: [
              Expanded(
                child: StatsSoftKpiCard(
                  label: '记录数',
                  value: '$totalRecords',
                  unit: '笔采购单',
                  accent: const Color(0xFF2563EB),
                  icon: Icons.receipt_long_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatsSoftKpiCard(
                  label: '材料种类',
                  value: '$uniqueMaterials',
                  unit: '种',
                  accent: const Color(0xFF7C3AED),
                  icon: Icons.inventory_2_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: StatsSoftKpiCard(
                  label: '供应商数',
                  value: '$uniqueSuppliers',
                  unit: '家',
                  accent: const Color(0xFF16A34A),
                  icon: Icons.business_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatsSoftKpiCard(
                  label: '总采购量',
                  value: NumberFormat('#,##0').format(totalQuantity),
                  unit: '件',
                  accent: const Color(0xFFEA580C),
                  icon: Icons.bar_chart_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: StatsSoftKpiCard(
                  label: '平均金额',
                  value: '¥${fmt.format(averageAmount.round())}',
                  unit: '每单',
                  accent: const Color(0xFF4F46E5),
                  icon: Icons.trending_up_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatsSoftKpiCard(
                  label: '平均单价',
                  value:
                      '¥${fmt.format(double.parse(averageUnit.toStringAsFixed(1)))}',
                  unit: '按数量估算',
                  accent: const Color(0xFF0891B2),
                  icon: Icons.sell_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          StatsSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StatsCardHeader(title: '采购概况分析'),
                const StatsAnalysisRow(
                  icon: Icons.show_chart_rounded,
                  iconBg: StatsMobileTheme.purchaseAccentSoft,
                  iconColor: StatsMobileTheme.purchaseAccent,
                  title: '平均单价分析',
                  subtitle: '总采购额 ÷ 总采购量',
                ),
                const SizedBox(height: 8),
                StatsAnalysisRow(
                  icon: Icons.storefront_outlined,
                  iconBg: const Color(0xFFE8F1FF),
                  iconColor: const Color(0xFF2563EB),
                  title: '供应商份额',
                  subtitle: '按金额占比 · 可下钻排行',
                  onTap: onOpenRanking,
                ),
                const SizedBox(height: 8),
                StatsAnalysisRow(
                  icon: Icons.inventory_2_outlined,
                  iconBg: const Color(0xFFFFF4DF),
                  iconColor: const Color(0xFF9B6200),
                  title: '材料结构',
                  subtitle: '种类 $uniqueMaterials · 见排行 Tab',
                  onTap: onOpenRanking,
                ),
              ],
            ),
          ),
          _buildSupplierShareCard(supplierTotals, totalAmount),
        ],
      ),
    );
  }

  Widget _buildSupplierShareCard(
    Map<String, double> supplierTotals,
    double totalAmount,
  ) {
    if (totalAmount <= 0 || supplierTotals.isEmpty) {
      return const StatsSectionCard(
        child: SizedBox(
          height: 100,
          child: Center(
            child: Text('暂无供应商数据', style: TextStyle(color: Colors.grey)),
          ),
        ),
      );
    }

    final sorted =
        supplierTotals.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    const palette = [
      Color(0xFF16A34A),
      Color(0xFF3B82F6),
      Color(0xFFF59E0B),
      Color(0xFF8B5CF6),
      Color(0xFFEF4444),
    ];
    final top = sorted.take(2).toList();
    final othersAmount = sorted.skip(2).fold<double>(0, (s, e) => s + e.value);
    final slices = <StatsDonutSlice>[];
    final legend = <Map<String, dynamic>>[];
    for (var i = 0; i < top.length; i++) {
      slices.add(StatsDonutSlice(value: top[i].value, color: palette[i]));
      legend.add({
        'name': top[i].key,
        'pct': top[i].value / totalAmount * 100,
        'color': palette[i],
      });
    }
    if (othersAmount > 0 || sorted.length > 2) {
      final amt =
          othersAmount > 0
              ? othersAmount
              : (sorted.length > 2 ? sorted[2].value : 0.0);
      if (amt > 0) {
        slices.add(StatsDonutSlice(value: amt, color: palette[2]));
        legend.add({
          'name': sorted.length > 3 ? '其他' : sorted[2].key,
          'pct': amt / totalAmount * 100,
          'color': palette[2],
        });
      }
    }

    return StatsSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsCardHeader(
            title: '供应商金额占比',
            trailing: '排行 ›',
            trailingColor: StatsMobileTheme.purchaseAccent,
            onTrailingTap: onOpenRanking,
          ),
          Row(
            children: [
              StatsDonutChart(
                slices: slices,
                centerTop: '${supplierTotals.length} 家',
                centerBottom: '供应商',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children:
                      legend.map((item) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: item['color'] as Color,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item['name'] as String,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF374151),
                                  ),
                                ),
                              ),
                              Text(
                                '${(item['pct'] as double).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
