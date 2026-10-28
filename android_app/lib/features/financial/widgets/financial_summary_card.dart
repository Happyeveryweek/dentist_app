import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../widgets/app_card.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../../../models/financial_item.dart';
import 'finance_ui_style.dart';

/// 财务统计卡片组件
class FinancialSummaryCard extends StatelessWidget {
  final List<FinancialItem> items;

  const FinancialSummaryCard({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final totalReceivable = items.fold<double>(
      0.0,
      (sum, item) => sum + item.itemPrice,
    );
    final totalCollected = items.fold<double>(
      0.0,
      (sum, item) => sum + item.totalPrice,
    );
    final totalOutstanding = totalReceivable - totalCollected;

    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: FinanceUiStyle.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.bar_chart_rounded,
                    size: 16,
                    color: FinanceUiStyle.accent,
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  '财务统计',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _statTile(
                    '应收',
                    totalReceivable,
                    FinanceUiStyle.dueGreenBg,
                    FinanceUiStyle.dueGreenBorder,
                    FinanceUiStyle.dueGreen,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _statTile(
                    '已收',
                    totalCollected,
                    FinanceUiStyle.paidOrangeBg,
                    FinanceUiStyle.paidOrangeBorder,
                    FinanceUiStyle.paidOrange,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _statTile(
                    '欠费',
                    totalOutstanding,
                    totalOutstanding > 0
                        ? FinanceUiStyle.debtRedBg
                        : const Color(0xFFF8FAFC),
                    totalOutstanding > 0
                        ? FinanceUiStyle.debtRedBorder
                        : const Color(0xFFE2E8F0),
                    totalOutstanding > 0
                        ? FinanceUiStyle.debtRed
                        : Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statTile(
    String title,
    double amount,
    Color bg,
    Color border,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 1.5),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 5),
          SingleLineAmountText(
            text: '¥${NumberFormat('#,##0').format(amount)}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: color,
            ),
            textAlign: TextAlign.center,
            alignment: Alignment.center,
          ),
        ],
      ),
    );
  }
}
