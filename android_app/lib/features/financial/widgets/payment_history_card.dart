import 'package:flutter/material.dart';
import '../../../widgets/app_card.dart';
import '../../../models/financial_item.dart';
import 'finance_ui_style.dart';

/// 收费记录历史卡片组件
class PaymentHistoryCard extends StatelessWidget {
  final List<FinancialItem> items;
  final bool isLoading;
  final VoidCallback onAddItem;
  final Widget Function(FinancialItem item) itemBuilder;

  const PaymentHistoryCard({
    super.key,
    required this.items,
    this.isLoading = false,
    required this.onAddItem,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: '收费记录 ',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF111827),
                          ),
                        ),
                        TextSpan(
                          text: '(${items.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.grey[400],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Material(
                  color: FinanceUiStyle.accent,
                  borderRadius: BorderRadius.circular(10),
                  elevation: 0,
                  child: InkWell(
                    onTap: onAddItem,
                    borderRadius: BorderRadius.circular(10),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add, size: 16, color: Colors.white),
                          SizedBox(width: 2),
                          Text(
                            '添加',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.receipt_long, size: 48, color: Colors.grey),
                    SizedBox(height: 16),
                    Text('暂无收费记录', style: TextStyle(color: Colors.grey)),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                children: items.map((item) => itemBuilder(item)).toList(),
              ),
            ),
        ],
      ),
    );
  }
}
