import 'package:flutter/material.dart';

import '../../../models/purchase_item.dart';
import '../../../models/purchase_record.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../../../widgets/stats_mobile_chrome.dart';
import '../services/purchase_amount_formatter.dart';
import '../services/purchase_statistics_calculator.dart';

/// 采购统计排行 Tab
class PurchaseRankingTab extends StatelessWidget {
  final List<PurchaseItem> filteredItems;
  final List<PurchaseRecord> filteredRecords;

  const PurchaseRankingTab({
    super.key,
    required this.filteredItems,
    required this.filteredRecords,
  });

  @override
  Widget build(BuildContext context) {
    final topMaterialsByAmount =
        PurchaseStatisticsCalculator.calculateTopMaterialsByAmount(
          filteredItems,
        );
    final topMaterialsByQuantity =
        PurchaseStatisticsCalculator.calculateTopMaterialsByQuantity(
          filteredItems,
        );
    final topSuppliers = PurchaseStatisticsCalculator.calculateTopSuppliers(
      filteredRecords,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
      child: Column(
        children: [
          _buildTopMaterialsCard(
            topMaterialsByAmount,
            '材料采购排行 · 按金额',
            '¥',
            StatsMobileTheme.purchaseAccent,
            showTopLabel: true,
          ),
          const SizedBox(height: 10),
          _buildTopMaterialsCard(
            topMaterialsByQuantity,
            '材料采购排行 · 按数量',
            '',
            const Color(0xFFEA580C),
          ),
          const SizedBox(height: 10),
          _buildTopSuppliersCard(topSuppliers, '供应商排行 · 按金额'),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '排行数据与现有计算器一致 · 仅视觉重做',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: Color(0xFF9CA3AF)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopMaterialsCard(
    List<MapEntry<String, num>> topMaterials,
    String title,
    String prefix,
    Color color, {
    bool showTopLabel = false,
  }) {
    final maxValue =
        topMaterials.isEmpty ? 0.0 : topMaterials.first.value.toDouble();

    return StatsSectionCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsCardHeader(
            title: title,
            trailing:
                showTopLabel && topMaterials.isNotEmpty
                    ? 'Top ${topMaterials.length.clamp(0, 5)}'
                    : null,
            trailingColor: color,
          ),
          if (topMaterials.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
              ),
            )
          else
            ...List.generate(topMaterials.length, (index) {
              final material = topMaterials[index];
              final rank = index + 1;
              final ratio =
                  maxValue == 0 ? 0.0 : material.value.toDouble() / maxValue;
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          index == topMaterials.length - 1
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            material.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: ratio.clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: const Color(0xFFEEF1F6),
                              valueColor: AlwaysStoppedAnimation<Color>(color),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SingleLineAmountText(
                      text:
                          prefix == '¥'
                              ? PurchaseAmountFormatter.formatCurrency(
                                material.value,
                              )
                              : '${material.value}',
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

  Widget _buildTopSuppliersCard(
    List<MapEntry<String, double>> topSuppliers,
    String title,
  ) {
    final recordCountBySupplier = <String, int>{};
    for (final record in filteredRecords) {
      final name =
          (record.supplier == null || record.supplier!.isEmpty)
              ? '未填写供应商'
              : record.supplier!;
      recordCountBySupplier[name] = (recordCountBySupplier[name] ?? 0) + 1;
    }

    return StatsSectionCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatsCardHeader(title: title),
          if (topSuppliers.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
              ),
            )
          else
            ...List.generate(topSuppliers.length, (index) {
              final supplier = topSuppliers[index];
              final rank = index + 1;
              final count = recordCountBySupplier[supplier.key] ?? 0;
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color:
                          index == topSuppliers.length - 1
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            supplier.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '$count 笔',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF9CA3AF),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SingleLineAmountText(
                      text: PurchaseAmountFormatter.formatCurrency(
                        supplier.value,
                      ),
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
}
