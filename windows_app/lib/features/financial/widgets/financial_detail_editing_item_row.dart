import 'package:flutter/material.dart';
import '../../../theme/theme_context_extensions.dart';
import 'financial_detail_table_layout.dart';
import 'financial_item_editor.dart';

/// 财务详情页的编辑行外观；字段与整单编辑、单项表单共用。
class FinancialDetailEditingItemRow extends StatelessWidget {
  const FinancialDetailEditingItemRow(
      {super.key,
      required this.chargeDateController,
      required this.itemNameController,
      required this.paymentMethod,
      required this.itemPriceController,
      required this.processingFeeController,
      required this.totalPriceController,
      required this.chargeDate,
      required this.onDateChanged,
      required this.onPaymentMethodChanged,
      required this.onSave,
      required this.onCancel});
  final TextEditingController chargeDateController;
  final TextEditingController itemNameController;
  final String? paymentMethod;
  final TextEditingController itemPriceController;
  final TextEditingController processingFeeController;
  final TextEditingController totalPriceController;
  final DateTime chargeDate;
  final ValueChanged<DateTime> onDateChanged;
  final ValueChanged<String?> onPaymentMethodChanged;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
        height: FinancialDetailTableLayout.rowHeight,
        child: Container(
          decoration: BoxDecoration(
              color: tokens.primaryAccent.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(4),
              border:
                  Border.all(color: tokens.primaryAccent.withValues(alpha: .2)),
              boxShadow: [
                BoxShadow(
                    color: tokens.primaryAccent.withValues(alpha: .2),
                    blurRadius: 4,
                    offset: const Offset(0, 1))
              ]),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: FinancialItemEditor(
              layout: FinancialItemEditorLayout.table,
              chargeDateController: chargeDateController,
              itemNameController: itemNameController,
              itemPriceController: itemPriceController,
              totalPriceController: totalPriceController,
              processingFeeController: processingFeeController,
              chargeDate: chargeDate,
              onDateChanged: onDateChanged,
              paymentMethod: paymentMethod,
              onPaymentMethodChanged: onPaymentMethodChanged,
              onSave: onSave,
              onCancel: onCancel),
        ));
  }
}
