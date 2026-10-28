import 'package:flutter/material.dart';
import '../../../models/purchase_item.dart';
import 'purchase_error_state.dart';
import 'purchase_item_row.dart';
import 'purchase_ui_style.dart';

/// 采购项目明细卡片（详情）
class PurchaseItemsCard extends StatelessWidget {
  final List<PurchaseItem> purchaseItems;
  final bool isLoading;
  final bool hasError;
  final String errorMessage;
  final VoidCallback onRetry;
  final VoidCallback onAddItem;
  final void Function(PurchaseItem item)? onEditItem;
  final void Function(PurchaseItem item)? onDeleteItem;

  const PurchaseItemsCard({
    super.key,
    required this.purchaseItems,
    required this.isLoading,
    required this.hasError,
    required this.errorMessage,
    required this.onRetry,
    required this.onAddItem,
    this.onEditItem,
    this.onDeleteItem,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: PurchaseUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '采购项目 (${purchaseItems.length})',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Material(
                color: PurchaseUiStyle.accent,
                borderRadius: BorderRadius.circular(10),
                elevation: 2,
                shadowColor: PurchaseUiStyle.accent.withValues(alpha: 0.35),
                child: InkWell(
                  onTap: onAddItem,
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 16, color: Colors.white),
                        SizedBox(width: 2),
                        Text(
                          '添加',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (hasError)
            PurchaseErrorState(errorMessage: errorMessage, onRetry: onRetry)
          else if (purchaseItems.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB), width: 1.5),
              ),
              child: const Text(
                '暂无采购项目\n点击「添加」用底部表单填写',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF9CA3AF),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                ),
              ),
            )
          else
            Column(
              children: [
                for (final item in purchaseItems)
                  PurchaseItemRow(
                    item: item,
                    onEdit: onEditItem == null ? null : () => onEditItem!(item),
                    onDelete:
                        onDeleteItem == null ? null : () => onDeleteItem!(item),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
