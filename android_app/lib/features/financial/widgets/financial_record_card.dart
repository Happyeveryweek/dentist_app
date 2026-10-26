import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/financial_record.dart';
import '../../../models/financial_item.dart';
import '../../../widgets/single_line_amount_text.dart';
import '../../../widgets/list_card_icon_action.dart';

/// \u8d22\u52a1\u8bb0\u5f55\u8f6f\u5361\u7247 \u00b7 \u72b6\u6001 chip + \u4e3b\u91d1\u989d + \u4e09\u5217\u5e94\u6536/\u5df2\u6536/\u6b20\u8d39 + \u6587\u5b57\u64cd\u4f5c
class FinancialRecordCard extends StatelessWidget {
  final FinancialRecord record;
  final List<FinancialItem> items;
  final double totalReceivable;
  final double totalCollected;
  final double totalOutstanding;
  final Function() onTap;
  final Function() onViewDetails;
  final Function() onDelete;

  const FinancialRecordCard({
    super.key,
    required this.record,
    required this.items,
    required this.totalReceivable,
    required this.totalCollected,
    required this.totalOutstanding,
    required this.onTap,
    required this.onViewDetails,
    required this.onDelete,
  });

  static final _amt = NumberFormat('#,##0.##');

  @override
  Widget build(BuildContext context) {
    final patientName =
        record.patientName?.trim().isNotEmpty == true
            ? record.patientName!
            : '\u672a\u77e5\u60a3\u8005';
    final hasDebt = totalOutstanding > 0.009;
    final mainLabel = hasDebt ? '\u6b20\u8d39' : '\u5df2\u6536';
    final mainValue = hasDebt ? totalOutstanding : totalCollected;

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
                      child: Tooltip(
                        message: '\u75c5\u5386\u53f7: ${record.patientId}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              patientName,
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
                              '\u8d22\u52a1\u8bb0\u5f55 \u00b7 ${items.length} \u4e2a\u9879\u76ee',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF9CA3AF),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _StatusChip(hasDebt: hasDebt),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      mainLabel,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF9CA3AF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: SingleLineAmountText(
                        text: '\u00a5${_amt.format(mainValue)}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color:
                              hasDebt
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF111827),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F8FB),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      _AmountCell(
                        label: '\u5e94\u6536\u8d39',
                        value: '\u00a5${_amt.format(totalReceivable)}',
                      ),
                      _AmountCell(
                        label: '\u5df2\u6536\u8d39',
                        value: '\u00a5${_amt.format(totalCollected)}',
                        valueColor: const Color(0xFF16A34A),
                        showDivider: true,
                      ),
                      _AmountCell(
                        label: '\u6b20\u8d39',
                        value: '\u00a5${_amt.format(totalOutstanding)}',
                        valueColor:
                            hasDebt
                                ? const Color(0xFFEA580C)
                                : const Color(0xFF64748B),
                        showDivider: true,
                      ),
                    ],
                  ),
                ),
                if (record.notes?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Text(
                    '\u5907\u6ce8\uff1a${record.notes}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF6B7280),
                      height: 1.35,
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
                      ListCardActionGroup(
                        onView: onViewDetails,
                        onDelete: onDelete,
                      ),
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

class _StatusChip extends StatelessWidget {
  final bool hasDebt;
  const _StatusChip({required this.hasDebt});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: hasDebt ? const Color(0xFFFFF4DF) : const Color(0xFFE8F8EF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        hasDebt ? '\u6709\u6b20\u8d39' : '\u5df2\u7ed3\u6e05',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: hasDebt ? const Color(0xFFB45309) : const Color(0xFF15803D),
        ),
      ),
    );
  }
}

class _AmountCell extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool showDivider;

  const _AmountCell({
    required this.label,
    required this.value,
    this.valueColor,
    this.showDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        decoration:
            showDivider
                ? const BoxDecoration(
                  border: Border(left: BorderSide(color: Color(0xFFE5E8EF))),
                )
                : null,
        child: Column(
          children: [
            SingleLineAmountText(
              text: value,
              textAlign: TextAlign.center,
              alignment: Alignment.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: valueColor ?? const Color(0xFF1F2937),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                color: Color(0xFF9CA3AF),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
