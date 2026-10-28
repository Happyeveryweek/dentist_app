import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'finance_ui_style.dart';

/// 欠费自动提示行（只展示，不入库）= 应收费 − 已收费
class OutstandingDebtHint extends StatelessWidget {
  final double receivable;
  final double collected;

  const OutstandingDebtHint({
    super.key,
    required this.receivable,
    required this.collected,
  });

  @override
  Widget build(BuildContext context) {
    final debt = receivable - collected;
    final isOk = debt <= 0;
    final amount = NumberFormat('#,##0.##').format(debt);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: isOk ? FinanceUiStyle.dueGreenBg : FinanceUiStyle.debtRedBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color:
              isOk
                  ? FinanceUiStyle.dueGreenBorder
                  : FinanceUiStyle.debtRedBorder,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '欠费（自动）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isOk ? FinanceUiStyle.dueGreen : FinanceUiStyle.debtRed,
            ),
          ),
          Text(
            '¥$amount',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: isOk ? FinanceUiStyle.dueGreen : FinanceUiStyle.debtRed,
            ),
          ),
        ],
      ),
    );
  }
}
