import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 费用汇总三列（对齐 dialogs_proto/finance_view）。
class FinancialDetailStatsSection extends StatelessWidget {
  final double totalReceivable;
  final double totalPaid;
  final double totalOutstanding;

  const FinancialDetailStatsSection({
    super.key,
    required this.totalReceivable,
    required this.totalPaid,
    required this.totalOutstanding,
  });

  String _fmt(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.payments_rounded,
      iconColor: tokens.success,
      title: '费用汇总',
      child: Row(
        children: [
          Expanded(
            child: _cell(
              context,
              label: '应收费',
              value: '¥${_fmt(totalReceivable)}',
              valueColor: tokens.primaryAccent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _cell(
              context,
              label: '已收费',
              value: '¥${_fmt(totalPaid)}',
              valueColor: tokens.success,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _cell(
              context,
              label: '欠费金额',
              value: '¥${_fmt(totalOutstanding)}',
              valueColor: totalOutstanding > 0
                  ? tokens.error
                  : context.colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(
    BuildContext context, {
    required String label,
    required String value,
    required Color valueColor,
  }) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}
