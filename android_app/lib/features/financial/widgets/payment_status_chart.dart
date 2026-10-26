import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../widgets/single_line_amount_text.dart';
import '../../../widgets/stats_mobile_chrome.dart';

/// 收费状态分布：环形占比 + 图例
class PaymentStatusChart extends StatelessWidget {
  final double totalCollected;
  final double totalOutstanding;
  final bool obscure;

  const PaymentStatusChart({
    super.key,
    required this.totalCollected,
    required this.totalOutstanding,
    this.obscure = false,
  });

  @override
  Widget build(BuildContext context) {
    final totalAmount = totalCollected + totalOutstanding;

    if (totalAmount <= 0) {
      return const StatsSectionCard(
        child: SizedBox(
          height: 120,
          child: Center(
            child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
          ),
        ),
      );
    }

    final collectedRate = totalCollected / totalAmount;
    final fmt = NumberFormat('#,##0');

    return StatsSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatsCardHeader(title: '收费状态分布'),
          Row(
            children: [
              StatsDonutChart(
                slices: [
                  StatsDonutSlice(
                    value: totalCollected,
                    color: const Color(0xFF22C55E),
                  ),
                  StatsDonutSlice(
                    value: totalOutstanding,
                    color: const Color(0xFFEF4444),
                  ),
                ],
                centerTop: '已收',
                centerBottom: '${(collectedRate * 100).toStringAsFixed(1)}%',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    _legendRow(
                      color: const Color(0xFF22C55E),
                      label: '已收费',
                      amount: totalCollected,
                      amountColor: const Color(0xFF16A34A),
                      fmt: fmt,
                    ),
                    const SizedBox(height: 8),
                    _legendRow(
                      color: const Color(0xFFEF4444),
                      label: '欠费',
                      amount: totalOutstanding,
                      amountColor: const Color(0xFFDC2626),
                      fmt: fmt,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legendRow({
    required Color color,
    required String label,
    required double amount,
    required Color amountColor,
    required NumberFormat fmt,
  }) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF374151)),
        ),
        const Spacer(),
        SingleLineAmountText(
          text: obscure ? '••••' : '¥${fmt.format(amount)}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: amountColor,
          ),
          alignment: Alignment.centerRight,
        ),
      ],
    );
  }
}
