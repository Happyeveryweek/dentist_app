import 'package:flutter/material.dart';
import '../../../widgets/desktop_tooltip.dart';
import '../helpers/financial_payment_method_helper.dart';

/// 收费记录中的只读方式图标，各列表共用；名称通过悬停和语义标签提供。
class FinancialPaymentMethodIcon extends StatelessWidget {
  const FinancialPaymentMethodIcon({super.key, required this.paymentMethod});
  final String? paymentMethod;

  @override
  Widget build(BuildContext context) {
    final path =
        FinancialPaymentMethodHelper.iconAssetPathOrNull(paymentMethod);
    if (path == null) return const SizedBox.shrink();
    return DesktopTooltip(
      message: FinancialPaymentMethodHelper.displayNameOrDefault(paymentMethod),
      child: SizedBox(
        width: 20,
        height: 20,
        child:
            Image.asset(path, fit: BoxFit.contain, alignment: Alignment.center),
      ),
    );
  }
}
