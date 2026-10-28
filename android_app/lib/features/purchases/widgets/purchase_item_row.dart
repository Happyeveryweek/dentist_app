import 'package:flutter/material.dart';
import '../../../models/purchase_item.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../services/purchase_amount_formatter.dart';
import 'purchase_outlined_icon_button.dart';
import 'purchase_ui_style.dart';

/// 单个采购项目卡片（详情/编辑列表）
class PurchaseItemRow extends StatelessWidget {
  final PurchaseItem item;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const PurchaseItemRow({
    super.key,
    required this.item,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  item.materialName,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                    height: 1.3,
                  ),
                ),
              ),
              if (onEdit != null || onDelete != null) ...[
                const SizedBox(width: 4),
                if (onEdit != null)
                  PurchaseOutlinedIconButton.edit(onPressed: onEdit),
                if (onEdit != null && onDelete != null)
                  const SizedBox(width: 4),
                if (onDelete != null)
                  PurchaseOutlinedIconButton.delete(onPressed: onDelete),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _cell(
                  '数量',
                  item.quantity.toString(),
                  PurchaseUiStyle.qtyBlue,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _cell(
                  '单价',
                  PurchaseAmountFormatter.formatCurrency(item.unitPrice),
                  PurchaseUiStyle.priceOrange,
                  isAmount: true,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _cell(
                  '单位',
                  (item.unit == null || item.unit!.isEmpty) ? '-' : item.unit!,
                  PurchaseUiStyle.unitPurple,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _cell(
                  '总价',
                  PurchaseAmountFormatter.formatCurrency(item.totalPrice),
                  PurchaseUiStyle.totalGreen,
                  isAmount: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(
    String label,
    String value,
    Color color, {
    bool isAmount = false,
    double fontSize = 13,
  }) {
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      color: color,
    );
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
          if (isAmount)
            SingleLineAmountText(
              text: value,
              style: textStyle,
              textAlign: TextAlign.center,
              alignment: Alignment.center,
            )
          else
            Text(value, style: textStyle, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
