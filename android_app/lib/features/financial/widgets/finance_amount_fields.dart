import 'package:flutter/material.dart';
import '../helpers/amount_input_formatter.dart';
import 'finance_ui_style.dart';
import 'outstanding_debt_hint.dart';

/// 应收费 / 已收费 双格 + 加工费 + 欠费自动提示
class FinanceAmountFields extends StatelessWidget {
  final TextEditingController receivableController;
  final TextEditingController collectedController;
  final TextEditingController processingController;
  final FocusNode receivableFocusNode;
  final FocusNode collectedFocusNode;
  final FocusNode processingFocusNode;
  final String? Function(String?)? receivableValidator;
  final String? Function(String?)? collectedValidator;
  final String? Function(String?)? processingValidator;
  final VoidCallback? onChanged;

  const FinanceAmountFields({
    super.key,
    required this.receivableController,
    required this.collectedController,
    required this.processingController,
    required this.receivableFocusNode,
    required this.collectedFocusNode,
    required this.processingFocusNode,
    this.receivableValidator,
    this.collectedValidator,
    this.processingValidator,
    this.onChanged,
  });

  double _parse(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _AmountBox(
                label: '应收费',
                controller: receivableController,
                focusNode: receivableFocusNode,
                validator: receivableValidator,
                onChanged: onChanged,
                background: FinanceUiStyle.dueGreenBg,
                borderColor: FinanceUiStyle.dueGreenBorder,
                labelColor: FinanceUiStyle.dueGreen,
                valueColor: FinanceUiStyle.dueGreen,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _AmountBox(
                label: '已收费',
                controller: collectedController,
                focusNode: collectedFocusNode,
                validator: collectedValidator,
                onChanged: onChanged,
                background: FinanceUiStyle.paidOrangeBg,
                borderColor: FinanceUiStyle.paidOrangeBorder,
                labelColor: FinanceUiStyle.paidOrange,
                valueColor: FinanceUiStyle.paidOrange,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _AmountBox(
          label: '加工费',
          controller: processingController,
          focusNode: processingFocusNode,
          validator: processingValidator,
          onChanged: onChanged,
          background: const Color(0xFFF8FAFC),
          borderColor: const Color(0xFFE2E8F0),
          labelColor: Colors.grey[600]!,
          valueColor: const Color(0xFF111827),
        ),
        OutstandingDebtHint(
          receivable: _parse(receivableController),
          collected: _parse(collectedController),
        ),
      ],
    );
  }
}

class _AmountBox extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? Function(String?)? validator;
  final VoidCallback? onChanged;
  final Color background;
  final Color borderColor;
  final Color labelColor;
  final Color valueColor;

  const _AmountBox({
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.validator,
    required this.onChanged,
    required this.background,
    required this.borderColor,
    required this.labelColor,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 8, 11, 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: labelColor,
            ),
          ),
          TextFormField(
            controller: controller,
            focusNode: focusNode,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [amountInputFormatter],
            validator: validator,
            onChanged: (_) => onChanged?.call(),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: valueColor,
              letterSpacing: -0.3,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              prefixText: '¥ ',
              prefixStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.grey[500],
              ),
              contentPadding: EdgeInsets.zero,
              errorStyle: const TextStyle(fontSize: 10, height: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}
