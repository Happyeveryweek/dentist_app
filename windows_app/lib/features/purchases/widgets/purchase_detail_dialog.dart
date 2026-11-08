import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/purchase_record.dart';
import '../../../models/purchase_item.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 采购记录详情对话框（对齐 purchase_dialog_proto/view）。
class PurchaseDetailDialog extends StatefulWidget {
  final PurchaseRecord record;
  final List<PurchaseItem> purchaseItems;
  final VoidCallback? onEdit;
  final void Function(PurchaseRecord record, List<PurchaseItem> items)?
      onExport;

  const PurchaseDetailDialog({
    Key? key,
    required this.record,
    required this.purchaseItems,
    this.onEdit,
    this.onExport,
  }) : super(key: key);

  @override
  State<PurchaseDetailDialog> createState() => _PurchaseDetailDialogState();

  static Future<void> show({
    required BuildContext context,
    required PurchaseRecord record,
    required List<PurchaseItem> purchaseItems,
    VoidCallback? onEdit,
    void Function(PurchaseRecord record, List<PurchaseItem> items)? onExport,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PurchaseDetailDialog(
        record: record,
        purchaseItems: purchaseItems,
        onEdit: onEdit,
        onExport: onExport,
      ),
    );
  }
}

class _PurchaseDetailDialogState extends State<PurchaseDetailDialog> {
  final ScrollController _itemsScrollController = ScrollController();

  @override
  void dispose() {
    _itemsScrollController.dispose();
    super.dispose();
  }

  int get _totalQty =>
      widget.purchaseItems.fold<int>(0, (s, i) => s + i.quantity);

  double get _totalAmount =>
      widget.purchaseItems.fold<double>(0, (s, i) => s + i.totalPrice);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final record = widget.record;
    final items = widget.purchaseItems;
    final idLabel = record.id != null ? '#${record.id}' : '';

    return ThemedDialogShell(
      width: 700,
      header: ThemedDialogHeader(
        icon: Icons.visibility_outlined,
        title: '采购记录详情',
        subtitle: '身份卡 + 汇总统计 + 明细表',
        actions: [
          if (widget.onExport != null)
            IconButton(
              tooltip: '导出图片',
              onPressed: widget.onExport == null
                  ? null
                  : () => widget.onExport?.call(record, items),
              icon: Icon(Icons.image_outlined, color: context.colors.onPrimary),
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _identityCard(context, record, idLabel),
            const SizedBox(height: 12),
            ThemedDialogSection(
              icon: Icons.payments_outlined,
              iconColor: tokens.success,
              title: '采购汇总',
              child: Row(
                children: [
                  Expanded(
                    child: _statCell(
                      context,
                      icon: Icons.inventory_2_outlined,
                      iconBg: tokens.success,
                      label: '总采购数量',
                      value: '$_totalQty',
                      valueColor: tokens.success,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statCell(
                      context,
                      icon: Icons.attach_money_rounded,
                      iconBg: tokens.primaryAccent,
                      label: '总采购金额',
                      value: '¥${_totalAmount.toStringAsFixed(2)}',
                      valueColor: tokens.primaryAccent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statCell(
                      context,
                      icon: Icons.list_alt_outlined,
                      iconBg: tokens.warning,
                      label: '采购项目数',
                      value: '${items.length}',
                      valueColor: context.colors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ThemedDialogSection(
                icon: Icons.receipt_long_outlined,
                iconColor: tokens.secondaryAccent,
                title: '采购项目明细',
                hint: '${items.length} 项',
                expandChild: true,
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          '暂无采购项目',
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.textMuted,
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          _tableHeader(context),
                          Expanded(
                            child: Scrollbar(
                              controller: _itemsScrollController,
                              thumbVisibility: true,
                              child: ListView.builder(
                                controller: _itemsScrollController,
                                itemCount: items.length,
                                itemBuilder: (context, index) =>
                                    _tableRow(context, items[index]),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
      footer: ThemedDialogFooter(
        cancelLabel: '关闭',
        primaryLabel: '编辑',
        primaryEnabled: widget.onEdit != null,
        onPrimary: widget.onEdit,
      ),
    );
  }

  Widget _identityCard(
      BuildContext context, PurchaseRecord record, String idLabel) {
    final tokens = context.tokens;
    final dateStr = DateFormat('yyyy-MM-dd').format(record.purchaseDate);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.10),
            tokens.secondaryAccent.withValues(alpha: 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.18),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
            ),
            child: const Icon(Icons.shopping_cart_outlined,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '采购记录${idLabel.isEmpty ? '' : ' $idLabel'}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _chip(context, dateStr),
                    Text(
                      '供应商 ${record.supplier?.isNotEmpty == true ? record.supplier! : '—'}',
                      style: TextStyle(fontSize: 11.5, color: tokens.textMuted),
                    ),
                    Text(
                      '医生 ${record.doctor?.isNotEmpty == true ? record.doctor! : '—'}',
                      style: TextStyle(fontSize: 11.5, color: tokens.textMuted),
                    ),
                    if (record.notes != null && record.notes!.trim().isNotEmpty)
                      _chip(context, record.notes!.trim(), muted: true),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String text, {bool muted = false}) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: muted
            ? tokens.mutedBackground
            : tokens.primaryAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: muted ? tokens.textMuted : tokens.primaryAccent,
        ),
      ),
    );
  }

  Widget _statCell(
    BuildContext context, {
    required IconData icon,
    required Color iconBg,
    required String label,
    required String value,
    required Color valueColor,
  }) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14, color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tableHeader(BuildContext context) {
    final tokens = context.tokens;
    TextStyle style() => TextStyle(
          fontWeight: FontWeight.w600,
          color: tokens.textMuted,
          fontSize: 11,
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.mutedBackground.withValues(alpha: 0.55),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      ),
      child: Row(
        children: [
          Expanded(flex: 7, child: Text('材料名称', style: style())),
          Expanded(
              flex: 3,
              child: Text('数量', style: style(), textAlign: TextAlign.center)),
          Expanded(
              flex: 4,
              child: Text('单价', style: style(), textAlign: TextAlign.center)),
          Expanded(
              flex: 3,
              child: Text('单位', style: style(), textAlign: TextAlign.center)),
          Expanded(
              flex: 4,
              child: Text('总价', style: style(), textAlign: TextAlign.center)),
        ],
      ),
    );
  }

  Widget _tableRow(BuildContext context, PurchaseItem item) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: tokens.divider, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 7,
            child: Text(
              item.materialName,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text('${item.quantity}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            flex: 4,
            child: Text('¥${item.unitPrice.toStringAsFixed(2)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            flex: 3,
            child: Text(item.unit ?? '',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            flex: 4,
            child: Text(
              '¥${item.totalPrice.toStringAsFixed(2)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tokens.primaryAccent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
