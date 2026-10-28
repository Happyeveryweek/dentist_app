import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/financial_item.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../helpers/financial_payment_method_helper.dart';
import 'finance_outlined_icon_button.dart';
import 'finance_ui_style.dart';

/// 收费项目卡片组件
class FinancialItemCard extends StatelessWidget {
  final FinancialItem item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const FinancialItemCard({
    super.key,
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final payLabel = FinancialPaymentMethodHelper.displayName(
      item.paymentMethod,
    );
    final hasPay = payLabel.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEEF0F4), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_today, size: 14, color: Colors.grey[600]),
              const SizedBox(width: 4),
              Text(
                DateFormat('MM-dd').format(item.chargeDate),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.grey[600],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.itemName,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color:
                      hasPay
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  hasPay ? payLabel : '未选方式',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color:
                        hasPay
                            ? const Color(0xFF15803D)
                            : const Color(0xFF94A3B8),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              FinanceOutlinedIconButton.edit(onPressed: onEdit),
              const SizedBox(width: 4),
              FinanceOutlinedIconButton.delete(onPressed: onDelete),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _amountCell(
                  '应收费',
                  item.itemPrice * item.quantity,
                  FinanceUiStyle.accent,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _amountCell(
                  '已收费',
                  item.totalPrice,
                  Colors.orange.shade600,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _amountCell(
                  '加工费',
                  item.processingFee,
                  Colors.green.shade600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _amountCell(String label, double amount, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFFEEF0F4)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Colors.grey[400],
            ),
          ),
          const SizedBox(height: 2),
          SingleLineAmountText(
            text: '¥${NumberFormat('#,##0').format(amount)}',
            style: TextStyle(
              fontSize: 13,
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
