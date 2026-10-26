import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/purchase_record.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../../../widgets/list_card_icon_action.dart';
import '../services/purchase_amount_formatter.dart';
import '../services/purchase_list_title.dart';

/// \u91c7\u8d2d\u8bb0\u5f55\u8f6f\u5361\u7247 \u00b7 \u91d1\u989d chip + \u4f9b\u5e94\u5546\u00b7\u533b\u751f\u00b7\u4ef6\u6570\u4e00\u884c + \u6587\u5b57\u64cd\u4f5c
class PurchaseRecordCard extends StatelessWidget {
  final PurchaseRecord record;
  final int? projectCount;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const PurchaseRecordCard({
    super.key,
    required this.record,
    required this.projectCount,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final supplier =
        (record.supplier != null && record.supplier!.trim().isNotEmpty)
            ? record.supplier!.trim()
            : '\u672a\u586b\u4f9b\u5e94\u5546';
    final doctor =
        (record.doctor != null && record.doctor!.trim().isNotEmpty)
            ? record.doctor!.trim()
            : '\u672a\u586b\u533b\u751f';
    final kinds = projectCount;

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8ECF2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0E142850),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            purchaseListTitle(record.purchaseDate),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: Color(0xFF111827),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '\u91c7\u8d2d\u65e5\u671f ${DateFormat('yyyy-MM-dd').format(record.purchaseDate)}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF9CA3AF),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F8EF),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: SingleLineAmountText(
                        text: PurchaseAmountFormatter.formatCurrency(
                          record.totalAmount,
                        ),
                        style: const TextStyle(
                          color: Color(0xFF15803D),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                        alignment: Alignment.center,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF6B7280),
                      height: 1.45,
                    ),
                    children: [
                      TextSpan(
                        text: supplier,
                        style: const TextStyle(
                          color: Color(0xFF374151),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const TextSpan(
                        text: '  \u00b7  ',
                        style: TextStyle(color: Color(0xFFD1D5DB)),
                      ),
                      TextSpan(text: doctor),
                      const TextSpan(
                        text: '  \u00b7  ',
                        style: TextStyle(color: Color(0xFFD1D5DB)),
                      ),
                      const TextSpan(text: '\u5171 '),
                      TextSpan(
                        text: '${record.totalQuantity}',
                        style: const TextStyle(
                          color: Color(0xFF374151),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const TextSpan(text: ' \u4ef6'),
                      if (kinds != null) ...[
                        const TextSpan(text: ' / '),
                        TextSpan(
                          text: '$kinds',
                          style: const TextStyle(
                            color: Color(0xFF374151),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const TextSpan(text: ' \u79cd'),
                      ],
                    ],
                  ),
                ),
                if (record.notes?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F8EF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '\u5907\u6ce8\uff1a${record.notes}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF15803D),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.only(top: 8),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFF0F2F6))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '\u521b\u5efa ${DateFormat('yyyy-MM-dd HH:mm').format(record.createdAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF9CA3AF),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      ListCardActionGroup(onView: onTap, onDelete: onDelete),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
