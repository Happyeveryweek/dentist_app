import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 采购项目列表区域（对齐 purchase_dialog_proto）。
class PurchaseFormItemListSection extends StatelessWidget {
  final List<Map<String, dynamic>> purchaseItems;
  final bool isLoading;
  final List<TextEditingController> materialNameControllers;
  final List<TextEditingController> quantityControllers;
  final List<TextEditingController> unitPriceControllers;
  final List<TextEditingController> unitControllers;
  final Function(int) onAddItem;
  final Function(int) onRemoveItem;
  final Function(int, String) onMaterialNameChanged;
  final Function(int, int) onQuantityChanged;
  final Function(int, String) onUnitChanged;
  final Function(int, double) onUnitPriceChanged;
  final Function(int) onMaterialSelect;

  const PurchaseFormItemListSection({
    super.key,
    required this.purchaseItems,
    this.isLoading = false,
    required this.materialNameControllers,
    required this.quantityControllers,
    required this.unitPriceControllers,
    required this.unitControllers,
    required this.onAddItem,
    required this.onRemoveItem,
    required this.onMaterialNameChanged,
    required this.onQuantityChanged,
    required this.onUnitChanged,
    required this.onUnitPriceChanged,
    required this.onMaterialSelect,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.inventory_2_outlined,
      iconColor: tokens.success,
      title: '采购项目',
      hint: isLoading
          ? null
          : (purchaseItems.isEmpty ? null : '${purchaseItems.length} 项'),
      expandChild: true,
      trailing: TextButton.icon(
        onPressed: isLoading ? null : () => onAddItem(0),
        icon: Icon(Icons.add_rounded, size: 16, color: tokens.primaryAccent),
        label: Text(
          '添加项目',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tokens.primaryAccent,
          ),
        ),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 28),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: tokens.primaryAccent.withValues(alpha: 0.35),
            ),
          ),
          backgroundColor: tokens.primaryAccent.withValues(alpha: 0.08),
        ),
      ),
      child: isLoading
          ? _loadingState(context)
          : purchaseItems.isEmpty
              ? _emptyState(context)
              : Column(
                  children: [
                    _headerRow(context),
                    Expanded(
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: purchaseItems.length,
                        itemBuilder: (context, index) =>
                            _itemRow(context, index, purchaseItems[index]),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _loadingState(BuildContext context) {
    final tokens = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: tokens.primaryAccent,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '正在加载采购项目…',
              style: TextStyle(fontSize: 13.5, color: tokens.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final tokens = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: tokens.primaryAccent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                Icons.inventory_2_outlined,
                size: 36,
                color: tokens.primaryAccent.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '暂无采购项目',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.colors.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '点击「添加项目」开始录入材料明细',
              style: TextStyle(fontSize: 11.5, color: tokens.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerRow(BuildContext context) {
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
          const SizedBox(width: 6),
          SizedBox(
            width: 36,
            child: Text('选择', style: style(), textAlign: TextAlign.center),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: Text('数量', style: style(), textAlign: TextAlign.center),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: Text('单位', style: style(), textAlign: TextAlign.center),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 4,
            child: Text('单价', style: style(), textAlign: TextAlign.center),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 4,
            child: Text('总价', style: style(), textAlign: TextAlign.center),
          ),
          const SizedBox(width: 6),
          const SizedBox(width: 32),
        ],
      ),
    );
  }

  Widget _cellField({
    required BuildContext context,
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    TextAlign align = TextAlign.start,
    TextInputType? keyboardType,
  }) {
    final tokens = context.tokens;
    // 外层 Container 画框；TextField 全套 InputBorder.none，
    // 覆盖 Theme.inputDecorationTheme，避免 Outline 风格描边或叠双框。
    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: tokens.inputBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tokens.border, width: 1),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12, color: tokens.textMuted),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          filled: false,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        ),
        style: const TextStyle(fontSize: 13, height: 1.2),
        textAlign: align,
        keyboardType: keyboardType,
        onChanged: onChanged,
      ),
    );
  }

  Widget _itemRow(BuildContext context, int index, Map<String, dynamic> item) {
    final tokens = context.tokens;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: tokens.divider, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 7,
            child: _cellField(
              context: context,
              controller: materialNameControllers[index],
              hint: '材料名称',
              onChanged: (v) => onMaterialNameChanged(index, v),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 36,
            child: Center(
              child: InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: () => onMaterialSelect(index),
                borderRadius: BorderRadius.circular(7),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(Icons.search_rounded,
                      size: 15, color: tokens.primaryAccent),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: _cellField(
              context: context,
              controller: quantityControllers[index],
              hint: '数量',
              align: TextAlign.center,
              keyboardType: TextInputType.number,
              onChanged: (v) => onQuantityChanged(index, int.tryParse(v) ?? 1),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: _cellField(
              context: context,
              controller: unitControllers[index],
              hint: '单位',
              align: TextAlign.center,
              onChanged: (v) => onUnitChanged(index, v),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 4,
            child: _cellField(
              context: context,
              controller: unitPriceControllers[index],
              hint: '单价',
              align: TextAlign.center,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) =>
                  onUnitPriceChanged(index, double.tryParse(v) ?? 0.0),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 4,
            child: Text(
              '¥${(item['totalPrice'] as num).toStringAsFixed(2)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.primaryAccent,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: () => onRemoveItem(index),
            borderRadius: BorderRadius.circular(7),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: tokens.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(Icons.delete_outline_rounded,
                  size: 15, color: tokens.error),
            ),
          ),
        ],
      ),
    );
  }
}
