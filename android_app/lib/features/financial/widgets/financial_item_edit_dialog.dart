import '../../../theme/app_theme.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/financial_item.dart';
import '../../../widgets/modern_date_picker.dart';
import '../helpers/financial_payment_method_helper.dart';
import 'finance_amount_fields.dart';
import 'finance_ui_style.dart';
import 'payment_method_chips_field.dart';
import 'readonly_patient_identity_bar.dart';

/// 财务项目编辑底部表单（UI 壳；保存仍由调用方 onSave 处理）
class FinancialItemEditDialog extends StatefulWidget {
  final FinancialItem item;
  final Function(FinancialItem) onSave;
  final String? patientName;
  final String? patientSubtitle;

  const FinancialItemEditDialog({
    super.key,
    required this.item,
    required this.onSave,
    this.patientName,
    this.patientSubtitle,
  });

  static Future<T?> show<T>({
    required BuildContext context,
    required FinancialItem item,
    required Function(FinancialItem) onSave,
    String? patientName,
    String? patientSubtitle,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (context) => FinancialItemEditDialog(
            item: item,
            onSave: onSave,
            patientName: patientName,
            patientSubtitle: patientSubtitle,
          ),
    );
  }

  @override
  State<FinancialItemEditDialog> createState() =>
      FinancialItemEditDialogState();
}

class FinancialItemEditDialogState extends State<FinancialItemEditDialog> {
  final _formKey = GlobalKey<FormState>();
  final _itemNameController = TextEditingController();
  final _itemPriceController = TextEditingController();
  final _collectedAmountController = TextEditingController();
  final _processingFeeController = TextEditingController();
  final _chargeDateController = TextEditingController();
  String? _paymentMethod;

  final _itemPriceFocusNode = FocusNode();
  final _collectedAmountFocusNode = FocusNode();
  final _processingFeeFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _initializeControllers();
  }

  @override
  void dispose() {
    _itemNameController.dispose();
    _itemPriceController.dispose();
    _collectedAmountController.dispose();
    _processingFeeController.dispose();
    _chargeDateController.dispose();
    _itemPriceFocusNode.dispose();
    _collectedAmountFocusNode.dispose();
    _processingFeeFocusNode.dispose();
    super.dispose();
  }

  String _fmt(double v) => (v % 1 == 0) ? v.toInt().toString() : v.toString();

  void _initializeControllers() {
    _itemNameController.text = widget.item.itemName;
    _itemPriceController.text = _fmt(widget.item.itemPrice);
    _collectedAmountController.text = _fmt(widget.item.totalPrice);
    _processingFeeController.text = _fmt(widget.item.processingFee);
    _chargeDateController.text = DateFormat(
      'yyyy-MM-dd',
    ).format(widget.item.chargeDate);
    _paymentMethod = FinancialPaymentMethodHelper.uiValue(
      widget.item.paymentMethod,
    );
    _setupFocusNodeAndController(
      _itemPriceFocusNode,
      _itemPriceController,
      '0',
    );
    _setupFocusNodeAndController(
      _collectedAmountFocusNode,
      _collectedAmountController,
      '0',
    );
    _setupFocusNodeAndController(
      _processingFeeFocusNode,
      _processingFeeController,
      '0',
    );
  }

  void _save() {
    if (!allowWriteEntry(context)) return;
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }
    final updatedItem = widget.item.copyWith(
      itemName: _itemNameController.text,
      paymentMethod: FinancialPaymentMethodHelper.toStorageValue(
        _paymentMethod,
      ),
      itemPrice: double.tryParse(_itemPriceController.text) ?? 0.0,
      processingFee: double.tryParse(_processingFeeController.text) ?? 0.0,
      quantity: 1,
      totalPrice: double.tryParse(_collectedAmountController.text) ?? 0.0,
      chargeDate: DateFormat('yyyy-MM-dd').parse(_chargeDateController.text),
      updatedAt: DateTime.now(),
    );
    widget.onSave(updatedItem);
  }

  Future<void> _pickDate() async {
    final date = await showPickerSheet<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return ModernDatePickerDialog(
          accentColor: FinanceUiStyle.accent,
          initialDate:
              DateTime.tryParse(_chargeDateController.text) ??
              widget.item.chargeDate,
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          title: '选择收费日期',
        );
      },
    );
    if (date != null && mounted) {
      setState(() {
        _chargeDateController.text = DateFormat('yyyy-MM-dd').format(date);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final patientName =
        (widget.patientName ?? '').trim().isEmpty
            ? '当前患者'
            : widget.patientName!.trim();
    return Theme(
      data: FinanceUiStyle.theme(Theme.of(context)),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.92,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: FinanceUiStyle.accentSoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: FinanceUiStyle.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '编辑收费项目',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Color(0xFF9CA3AF)),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFF3F5F9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ReadonlyPatientIdentityBar(
                          patientName: patientName,
                          subtitle: widget.patientSubtitle ?? '挂在当前财务记录下',
                        ),
                        const SizedBox(height: 12),
                        _labeledField(
                          label: '项目名称',
                          child: TextFormField(
                            controller: _itemNameController,
                            decoration: _fieldDecoration(hintText: '综合收费'),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return '请输入收费项目名称';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                        FinanceAmountFields(
                          receivableController: _itemPriceController,
                          collectedController: _collectedAmountController,
                          processingController: _processingFeeController,
                          receivableFocusNode: _itemPriceFocusNode,
                          collectedFocusNode: _collectedAmountFocusNode,
                          processingFocusNode: _processingFeeFocusNode,
                          onChanged: () => setState(() {}),
                          receivableValidator: _amountValidator('请输入应收费金额'),
                          collectedValidator: _amountValidator('请输入已收费金额'),
                          processingValidator: _amountValidator('请输入加工费'),
                        ),
                        const SizedBox(height: 12),
                        PaymentMethodChipsField(
                          value: _paymentMethod,
                          onChanged: (value) {
                            setState(() {
                              _paymentMethod = value;
                            });
                          },
                        ),
                        const SizedBox(height: 12),
                        _labeledField(
                          label: '收费日期',
                          icon: Icons.calendar_today_outlined,
                          child: InkWell(
                            onTap: _pickDate,
                            borderRadius: BorderRadius.circular(12),
                            child: InputDecorator(
                              decoration: _fieldDecoration(
                                suffixIcon: const Icon(
                                  Icons.calendar_today,
                                  size: 18,
                                  color: FinanceUiStyle.accent,
                                ),
                              ),
                              child: Text(
                                _chargeDateController.text,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 96,
                        height: 46,
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: FinanceUiStyle.cancelSurface,
                            foregroundColor: AppTheme.secondaryText,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            '取消',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: ElevatedButton(
                            onPressed: _save,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: FinanceUiStyle.accent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              '保存',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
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
      ),
    );
  }

  String? Function(String?) _amountValidator(String emptyMsg) {
    return (value) {
      if (value == null || value.isEmpty) return emptyMsg;
      if (double.tryParse(value) == null) return '请输入有效金额';
      return null;
    };
  }

  Widget _labeledField({
    required String label,
    required Widget child,
    IconData? icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: Colors.grey[500]),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Colors.grey[500],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }

  InputDecoration _fieldDecoration({String? hintText, Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hintText,
      filled: true,
      fillColor: FinanceUiStyle.fieldBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: FinanceUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: FinanceUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: FinanceUiStyle.accent, width: 1.5),
      ),
    );
  }

  void _setupFocusNodeAndController(
    FocusNode focusNode,
    TextEditingController controller,
    String defaultValue,
  ) {
    focusNode.addListener(() {
      if (focusNode.hasFocus) {
        if (controller.text == defaultValue) {
          controller.clear();
        }
      } else {
        if (controller.text.isEmpty) {
          controller.text = defaultValue;
        }
        setState(() {});
      }
    });
  }
}
