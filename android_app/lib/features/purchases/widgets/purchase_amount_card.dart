import 'package:flutter/material.dart';
import '../../../models/purchase_record.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../services/purchase_amount_formatter.dart';
import 'purchase_ui_style.dart';

/// 采购汇总卡片（详情）
class PurchaseAmountCard extends StatelessWidget {
  final PurchaseRecord record;
  final int itemCount;

  const PurchaseAmountCard({
    super.key,
    required this.record,
    required this.itemCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: PurchaseUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: PurchaseUiStyle.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.bar_chart_rounded,
                  size: 16,
                  color: PurchaseUiStyle.accent,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                '采购汇总',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _stat(
                  '总金额',
                  PurchaseAmountFormatter.formatCurrency(record.totalAmount),
                  PurchaseUiStyle.totalGreenBg,
                  PurchaseUiStyle.totalGreenBorder,
                  PurchaseUiStyle.accentDark,
                  isAmount: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _stat(
                  '总数量',
                  record.totalQuantity.toString(),
                  PurchaseUiStyle.qtyBlueBg,
                  PurchaseUiStyle.qtyBlueBorder,
                  PurchaseUiStyle.qtyBlue,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _stat(
                  '项目数',
                  itemCount.toString(),
                  PurchaseUiStyle.priceOrangeBg,
                  PurchaseUiStyle.priceOrangeBorder,
                  PurchaseUiStyle.priceOrange,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(
    String title,
    String value,
    Color bg,
    Color border,
    Color color, {
    bool isAmount = false,
  }) {
    final style = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w800,
      color: color,
    );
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
          if (isAmount)
            SingleLineAmountText(
              text: value,
              style: style,
              textAlign: TextAlign.center,
              alignment: Alignment.center,
            )
          else
            Text(value, style: style, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
