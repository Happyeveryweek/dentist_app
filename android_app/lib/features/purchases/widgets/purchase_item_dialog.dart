import 'package:flutter/material.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:provider/provider.dart';
import '../../../models/purchase_item.dart';
import '../../../providers/material_provider.dart';
import '../../../widgets/toast_manager.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../utils/app_logger.dart';
import '../services/purchase_amount_formatter.dart';
import 'purchase_ui_style.dart';
import 'purchase_material_picker.dart';

class PurchaseItemDialog extends StatefulWidget {
  final PurchaseItem? item;
  final bool isEditing;
  final int? purchaseRecordId;

  /// 身份条说明：新建内存 / 详情立即写库（仅展示，不改写入路径）
  final bool persistImmediately;

  const PurchaseItemDialog({
    super.key,
    this.item,
    this.isEditing = false,
    this.purchaseRecordId,
    this.persistImmediately = false,
  });

  static Future<PurchaseItem?> show(
    BuildContext context, {
    PurchaseItem? item,
    bool isEditing = false,
    int? purchaseRecordId,
    bool persistImmediately = false,
  }) {
    return showModalBottomSheet<PurchaseItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (context) => PurchaseItemDialog(
            item: item,
            isEditing: isEditing,
            purchaseRecordId: purchaseRecordId,
            persistImmediately: persistImmediately,
          ),
    );
  }

  @override
  State<PurchaseItemDialog> createState() => _PurchaseItemDialogState();
}

class _PurchaseItemDialogState extends State<PurchaseItemDialog> {
  final _formKey = GlobalKey<FormState>();
  final _materialNameController = TextEditingController();
  final _quantityController = TextEditingController();
  final _unitPriceController = TextEditingController();
  final _unitController = TextEditingController();
  final _unitPriceFocusNode = FocusNode();
  final _quantityFocusNode = FocusNode();

  static const List<String> _chipUnits = [
    '个',
    '件',
    '盒',
    '包',
    '瓶',
    '支',
    '副',
    '套',
  ];

  int? _selectedMaterialId;
  bool _isLoadingMaterials = false;

  @override
  void initState() {
    super.initState();
    _initializeControllers();
    _loadMaterials();
    _setupFocusNodeAndController(
      _unitPriceFocusNode,
      _unitPriceController,
      '0',
    );
    _setupFocusNodeAndController(_quantityFocusNode, _quantityController, '1');
    _quantityController.addListener(_onAmountChanged);
    _unitPriceController.addListener(_onAmountChanged);
  }

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  void _initializeControllers() {
    final existingItem = widget.isEditing ? widget.item : null;
    if (existingItem != null) {
      final item = existingItem;
      _materialNameController.text = item.materialName;
      _quantityController.text = item.quantity.toString();
      _unitPriceController.text = item.unitPrice.toString();
      _unitController.text = item.unit ?? '个';
      _selectedMaterialId = item.materialId;
    } else {
      _quantityController.text = '1';
      _unitPriceController.text = '0';
      _unitController.text = '个';
    }
  }

  Future<void> _loadMaterials() async {
    if (_isLoadingMaterials) {
      return;
    }

    setState(() {
      _isLoadingMaterials = true;
    });

    try {
      final materialProvider = Provider.of<MaterialProvider>(
        context,
        listen: false,
      );
      final ready = await materialProvider.ensureReady();
      if (!ready) {
        AppLogger.info('材料库仍在初始化，跳过本次预加载');
        return;
      }
      await materialProvider.getAllMaterials();
    } catch (e) {
      AppLogger.info('加载材料库失败: $e');
      if (mounted) {
        SuccessToastManager.showError(context, message: '加载材料库失败: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingMaterials = false;
        });
      }
    }
  }

  Future<void> _showMaterialSearchDialog() async {
    final materialProvider = Provider.of<MaterialProvider>(
      context,
      listen: false,
    );
    final ready = await materialProvider.ensureReady();
    if (!ready) {
      if (mounted) {
        SuccessToastManager.showInfo(context, message: '材料库正在初始化，请稍后重试');
      }
      return;
    }

    if (!mounted) {
      return;
    }

    final result = await PurchaseMaterialPicker.show(
      context,
      selectedMaterialId: _selectedMaterialId,
    );

    if (!mounted) {
      return;
    }

    if (result != null) {
      setState(() {
        _materialNameController.text = result.materialName;
        _unitController.text = result.unit ?? '个';
        _unitPriceController.text = PurchaseAmountFormatter.formatInput(
          result.defaultPrice,
        );
        _selectedMaterialId = result.id;
      });
    }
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
      }
    });
  }

  InputDecoration _fieldDecoration({required String hintText, Widget? suffix}) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        color: Color(0xFF9CA3AF),
        fontWeight: FontWeight.w600,
        fontSize: 14.5,
      ),
      filled: true,
      fillColor: PurchaseUiStyle.fieldBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: PurchaseUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: PurchaseUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PurchaseUiStyle.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
      ),
      suffixIcon: suffix,
    );
  }

  Widget _label(String text, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Colors.grey[500],
            ),
          ),
          if (required)
            const Text(
              ' *',
              style: TextStyle(
                color: Color(0xFFDC2626),
                fontWeight: FontWeight.w800,
                fontSize: 11.5,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final unit = _unitController.text.trim();
    final chipSelected = _chipUnits.contains(unit) ? unit : null;

    return Padding(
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
                      color: PurchaseUiStyle.accentSoft,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      widget.isEditing ? Icons.edit_outlined : Icons.add,
                      size: 16,
                      color: PurchaseUiStyle.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.isEditing ? '编辑采购项目' : '添加采购项目',
                      style: const TextStyle(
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
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildContextBar(),
                      const SizedBox(height: 12),
                      _label('材料名称', required: true),
                      TextFormField(
                        controller: _materialNameController,
                        decoration: _fieldDecoration(
                          hintText: '输入或从材料库选择',
                          suffix: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Material(
                              color: PurchaseUiStyle.accentSoft,
                              borderRadius: BorderRadius.circular(9),
                              child: InkWell(
                                onTap:
                                    _isLoadingMaterials
                                        ? null
                                        : _showMaterialSearchDialog,
                                borderRadius: BorderRadius.circular(9),
                                child: const SizedBox(
                                  width: 30,
                                  height: 30,
                                  child: Icon(
                                    Icons.search,
                                    size: 16,
                                    color: PurchaseUiStyle.accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return '请输入材料名称';
                          }
                          return null;
                        },
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _amountBox(
                              label: '数量 *',
                              color: PurchaseUiStyle.qtyBlue,
                              bg: PurchaseUiStyle.qtyBlueBg,
                              border: PurchaseUiStyle.qtyBlueBorder,
                              child: TextFormField(
                                controller: _quantityController,
                                focusNode: _quantityFocusNode,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: PurchaseUiStyle.qtyBlue,
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                validator: (value) {
                                  final quantity = int.tryParse(value ?? '');
                                  if (quantity == null || quantity <= 0) {
                                    return '数量必须大于0';
                                  }
                                  return null;
                                },
                                textInputAction: TextInputAction.next,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _amountBox(
                              label: '单价 *',
                              color: PurchaseUiStyle.priceOrange,
                              bg: PurchaseUiStyle.priceOrangeBg,
                              border: PurchaseUiStyle.priceOrangeBorder,
                              child: TextFormField(
                                controller: _unitPriceController,
                                focusNode: _unitPriceFocusNode,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: PurchaseUiStyle.priceOrange,
                                ),
                                decoration: const InputDecoration(
                                  prefixText: '¥ ',
                                  prefixStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                validator: (value) {
                                  final price = double.tryParse(value ?? '');
                                  if (price == null || price < 0) {
                                    return '单价不能为负数';
                                  }
                                  return null;
                                },
                                textInputAction: TextInputAction.next,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: PurchaseUiStyle.totalGreenBg,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: PurchaseUiStyle.totalGreenBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '总价 (数量 × 单价，自动)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: PurchaseUiStyle.accentDeep,
                                ),
                              ),
                            ),
                            Text(
                              '¥ ${_calculateTotalPrice()}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: PurchaseUiStyle.accentDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _label('单位'),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final u in _chipUnits)
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _unitController.text = u;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      chipSelected == u
                                          ? PurchaseUiStyle.accentSoft
                                          : const Color(0xFFF3F5F9),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color:
                                        chipSelected == u
                                            ? PurchaseUiStyle.totalGreenBorder
                                            : Colors.transparent,
                                    width: 1.5,
                                  ),
                                ),
                                child: Text(
                                  u,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        chipSelected == u
                                            ? PurchaseUiStyle.accentDeep
                                            : const Color(0xFF6B7280),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _unitController,
                        decoration: _fieldDecoration(
                          hintText: '也可手填：版 / 桶 / 米 ...',
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return '请输入单位';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: PurchaseUiStyle.tealCancel,
                        foregroundColor: Colors.white,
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
                        onPressed: _savePurchaseItem,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PurchaseUiStyle.accent,
                          foregroundColor: Colors.white,
                          elevation: 4,
                          shadowColor: PurchaseUiStyle.accent.withValues(
                            alpha: 0.35,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          widget.isEditing ? '更新' : '添加',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContextBar() {
    final persist = widget.persistImmediately;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE8ECF2), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: PurchaseUiStyle.accentGradient,
            ),
            child: const Icon(
              Icons.shopping_cart_outlined,
              color: Colors.white,
              size: 16,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '挂在当前采购单',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 1),
                Text(
                  persist ? '详情内立即写入' : '新建时先入内存；详情内立即写入',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              '上下文',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF94A3B8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _amountBox({
    required String label,
    required Color color,
    required Color bg,
    required Color border,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }

  String _calculateTotalPrice() {
    try {
      final quantity = int.tryParse(_quantityController.text) ?? 0;
      final unitPrice = double.tryParse(_unitPriceController.text) ?? 0.0;
      final totalPrice = quantity * unitPrice;
      return PurchaseAmountFormatter.format(totalPrice);
    } catch (e) {
      return '0';
    }
  }

  void _savePurchaseItem() {
    if (!allowWriteEntry(context)) return;
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    final materialName = _materialNameController.text.trim();
    final quantity = int.parse(_quantityController.text);
    final unitPrice = double.parse(_unitPriceController.text);
    final unit = _unitController.text.trim();
    final totalPrice = quantity * unitPrice;

    final purchaseRecordId =
        widget.purchaseRecordId ?? widget.item?.purchaseRecordId ?? 0;

    if (widget.isEditing && purchaseRecordId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('错误：缺少采购记录ID'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final purchaseItem = PurchaseItem(
      id: widget.item?.id,
      purchaseRecordId: purchaseRecordId,
      materialId: _selectedMaterialId,
      materialName: materialName,
      quantity: quantity,
      unitPrice: unitPrice,
      totalPrice: totalPrice,
      unit: unit,
      createdAt: widget.item?.createdAt ?? DateTimeFormatter.nowLocal(),
      updatedAt: DateTimeFormatter.nowLocal(),
    );

    Navigator.of(context).pop(purchaseItem);
  }

  @override
  void dispose() {
    _quantityController.removeListener(_onAmountChanged);
    _unitPriceController.removeListener(_onAmountChanged);
    _materialNameController.dispose();
    _quantityController.dispose();
    _unitPriceController.dispose();
    _unitController.dispose();
    _unitPriceFocusNode.dispose();
    _quantityFocusNode.dispose();
    super.dispose();
  }
}
