import 'package:flutter/material.dart';
import '../helpers/financial_payment_method_helper.dart';
import 'finance_ui_style.dart';

/// 四段收费方式芯片：未选 / 微信 / 支付宝 / 现金
class PaymentMethodChipsField extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool showLabel;

  const PaymentMethodChipsField({
    super.key,
    required this.value,
    required this.onChanged,
    this.showLabel = true,
  });

  static const List<({String value, String label})> _options = [
    (value: FinancialPaymentMethodHelper.nonePaymentMethod, label: '未选'),
    (value: 'wechat', label: '微信'),
    (value: 'alipay', label: '支付宝'),
    (value: 'cash', label: '现金'),
  ];

  @override
  Widget build(BuildContext context) {
    final selected = FinancialPaymentMethodHelper.uiValue(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLabel) ...[
          Row(
            children: [
              Icon(Icons.credit_card, size: 14, color: Colors.grey[500]),
              const SizedBox(width: 5),
              Text(
                '收费方式',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.grey[500],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F5F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              for (final option in _options)
                Expanded(
                  child: GestureDetector(
                    onTap: () => onChanged(option.value),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color:
                            selected == option.value
                                ? Colors.white
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow:
                            selected == option.value
                                ? [
                                  BoxShadow(
                                    color: FinanceUiStyle.accent.withValues(
                                      alpha: 0.18,
                                    ),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                                : null,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        option.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color:
                              selected == option.value
                                  ? FinanceUiStyle.accent
                                  : Colors.grey[600],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
