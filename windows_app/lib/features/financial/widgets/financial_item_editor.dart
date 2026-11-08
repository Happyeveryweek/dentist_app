import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../../../widgets/desktop_picker.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../helpers/financial_payment_method_helper.dart';
import 'financial_detail_table_layout.dart';
import 'financial_item_text_field.dart';

enum FinancialItemEditorLayout { form, table }

/// 新增收费、整单编辑、详情内联的唯一收费项编辑器；页面拥有草稿和保存事务。
class FinancialItemEditor extends StatelessWidget {
  const FinancialItemEditor(
      {super.key,
      required this.layout,
      required this.chargeDateController,
      required this.itemNameController,
      required this.itemPriceController,
      required this.totalPriceController,
      required this.processingFeeController,
      required this.chargeDate,
      required this.onDateChanged,
      required this.paymentMethod,
      required this.onPaymentMethodChanged,
      this.onAmountChanged,
      this.onSave,
      this.onCancel});
  final FinancialItemEditorLayout layout;
  final TextEditingController chargeDateController;
  final TextEditingController itemNameController;
  final TextEditingController itemPriceController;
  final TextEditingController totalPriceController;
  final TextEditingController processingFeeController;
  final DateTime chargeDate;
  final ValueChanged<DateTime> onDateChanged;
  final String? paymentMethod;
  final ValueChanged<String?> onPaymentMethodChanged;
  final VoidCallback? onAmountChanged;
  final VoidCallback? onSave;
  final VoidCallback? onCancel;
  bool get _compact => layout == FinancialItemEditorLayout.table;

  Widget _frame(BuildContext context, String label, IconData icon, Widget child,
      {double horizontalPadding = 6}) {
    final tokens = context.tokens;
    if (!_compact) {
      return ThemedDialogLabeledField(label: label, icon: icon, child: child);
    }
    return Container(
        height: 32,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: tokens.border)),
        child: child);
  }

  Widget _text(BuildContext context, String label, IconData icon,
          TextEditingController controller, {bool numeric = false}) =>
      _frame(
          context,
          label,
          icon,
          FinancialItemTextField(
              controller: controller,
              compact: _compact,
              hint: numeric ? '0' : '收费项目',
              numeric: numeric,
              onChanged: numeric && onAmountChanged != null
                  ? (_) => onAmountChanged?.call()
                  : null));

  Future<void> _pickDate(BuildContext context) async {
    final date = await ModernDatePickerDialog.show(context,
        initialDate: chargeDate,
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 365)),
        title: '选择收费日期');
    if (date == null || !context.mounted) return;
    chargeDateController.text = DateFormat('yyyy-MM-dd').format(date);
    onDateChanged(date);
  }

  Widget _date(BuildContext context) => Builder(
      builder: (anchorContext) => _frame(
          context,
          '收费日期',
          Icons.calendar_today,
          InkWell(
              mouseCursor: SystemMouseCursors.click,
              onTap: () =>
                  DesktopPicker.at(anchorContext, () => _pickDate(context)),
              child: Padding(
                  padding: EdgeInsets.symmetric(
                      vertical: _compact ? 0 : 10,
                      horizontal: _compact ? 0 : 11),
                  child: Row(children: [
                    if (_compact) ...[
                      Icon(Icons.calendar_today,
                          size: 12, color: context.tokens.primaryAccent),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                        child: Text(chargeDateController.text,
                            style: TextStyle(
                                fontSize: _compact ? 12 : 14, height: 1.2),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis)),
                    if (!_compact)
                      Icon(Icons.expand_more,
                          size: 18, color: context.tokens.textMuted),
                  ])))));

  Widget _methodContent(BuildContext context, String method,
      {bool selected = false}) {
    final tokens = context.tokens;
    final none = method == FinancialPaymentMethodHelper.nonePaymentMethod;
    final icon = none
        ? Icon(Icons.do_not_disturb_alt,
            size: selected && _compact ? 16 : 14, color: tokens.textMuted)
        : SizedBox(
            width: selected && _compact ? 18 : 16,
            height: selected && _compact ? 18 : 16,
            child: Image.asset(
                FinancialPaymentMethodHelper.iconAssetPath(method),
                fit: BoxFit.contain));
    if (selected && _compact) return Center(child: icon);
    return Row(children: [
      icon,
      const SizedBox(width: 6),
      Expanded(
          child: Text(
              none
                  ? '无'
                  : FinancialPaymentMethodHelper.displayNameOrDefault(method),
              style: TextStyle(fontSize: _compact ? 12 : 14),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis))
    ]);
  }

  Widget _payment(BuildContext context) => _frame(
      context,
      '收费方式',
      Icons.payment_outlined,
      CompactDropdownFormField<String>(
          key: const Key('financial-payment-method-editor'),
          value: FinancialPaymentMethodHelper.uiValue(paymentMethod),
          centerSelectedItem: _compact,
          menuWidth: _compact ? 140 : null,
          menuMaxHeight: 160,
          borderRadius: 6,
          decoration: InputDecoration(
              border: InputBorder.none,
              focusedBorder: InputBorder.none,
              enabledBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              isDense: true,
              filled: false,
              contentPadding: _compact
                  ? const EdgeInsets.fromLTRB(2, 0, 2, 4)
                  : const EdgeInsets.symmetric(horizontal: 11, vertical: 10)),
          selectedItemBuilder: (context, method) =>
              _methodContent(context, method, selected: true),
          items: [
            for (final method in FinancialPaymentMethodHelper.dropdownMethods)
              CompactDropdownItem(
                  value: method, child: _methodContent(context, method))
          ],
          onChanged: onPaymentMethodChanged),
      horizontalPadding: 4);

  @override
  Widget build(BuildContext context) {
    final name = _text(
        context, '收费项目', Icons.medical_services_outlined, itemNameController);
    final receivable = _text(
        context, '应收费金额', Icons.description_outlined, itemPriceController,
        numeric: true);
    final collected = _text(
        context, '已收费金额', Icons.payment_outlined, totalPriceController,
        numeric: true);
    final fee = _text(
        context, '加工费', Icons.build_outlined, processingFeeController,
        numeric: true);
    if (_compact) {
      return FinancialDetailTableLayout.buildRow(children: [
        _date(context),
        name,
        _payment(context),
        receivable,
        collected,
        fee,
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              onPressed: onSave,
              tooltip: '保存',
              icon: Icon(Icons.check, color: context.tokens.success, size: 16),
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32)),
          IconButton(
              onPressed: onCancel,
              tooltip: '取消',
              icon:
                  Icon(Icons.close, color: context.tokens.textMuted, size: 16),
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32)),
        ]),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ThemedDialogSection(
          icon: Icons.receipt_long_rounded,
          iconColor: context.tokens.warning,
          title: '收费信息',
          child: Column(
              children: [_date(context), const SizedBox(height: 12), name])),
      const SizedBox(height: 12),
      ThemedDialogSection(
          icon: Icons.payments_rounded,
          iconColor: context.tokens.success,
          title: '金额信息',
          child: Column(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: receivable),
              const SizedBox(width: 12),
              Expanded(child: collected)
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: fee),
              const SizedBox(width: 12),
              Expanded(child: _payment(context))
            ]),
          ])),
    ]);
  }
}
