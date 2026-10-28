import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/material.dart';
import '../../../providers/material_provider.dart';
import '../../../widgets/single_line_amount_text.dart';
import 'material_ui_style.dart';
import '../../../widgets/toast_manager.dart';
import '../services/material_catalog.dart';
import 'material_sheet_header.dart';
import 'material_type_filter_menu.dart';

class MaterialFormPage extends StatefulWidget {
  const MaterialFormPage({super.key, this.material});

  final DentalMaterial? material;

  @override
  State<MaterialFormPage> createState() => _MaterialFormPageState();
}

class _MaterialFormPageState extends State<MaterialFormPage>
    with ReplicaFormMixin<MaterialFormPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _codeController;
  late final TextEditingController _quantityController;
  late final TextEditingController _priceController;
  late final TextEditingController _supplierController;
  late final TextEditingController _descriptionController;
  late String _selectedType;
  late String _selectedUnit;
  late final List<String> _typeItems;
  late final List<String> _unitItems;
  bool _saving = false;

  bool get _isEditing => widget.material != null;

  @override
  void initState() {
    super.initState();
    final original = widget.material;
    initializeReplicaEdit(
      displayedRows: {
        if (original != null && original.id != null)
          'materials:${original.id}': original.toMap(),
      },
    );
    final material = widget.material;
    _nameController = TextEditingController(text: material?.materialName ?? '');
    _codeController = TextEditingController(
      text: material?.materialCode ?? 'M001',
    );
    _quantityController = TextEditingController(
      text: material?.stockQuantity.toString() ?? '1',
    );
    _priceController = TextEditingController(
      text: material?.defaultPrice.toString() ?? '0.0',
    );
    _supplierController = TextEditingController(text: material?.supplier ?? '');
    _descriptionController = TextEditingController(
      text: fixMaybeDecoded(material?.description),
    );
    _selectedType = material?.materialType ?? '其他';
    _selectedUnit = material == null ? '个' : material.unit ?? '';
    _typeItems = [
      for (final type in materialTypeOptions)
        if (type != '全部') type,
    ];
    if (!_typeItems.contains(_selectedType)) {
      _typeItems.add(_selectedType);
    }
    _unitItems = List<String>.from(materialUnitOptions);
    if (_selectedUnit.isNotEmpty && !_unitItems.contains(_selectedUnit)) {
      _unitItems.add(_selectedUnit);
    }
    _quantityController.addListener(_refreshValue);
    _priceController.addListener(_refreshValue);
    if (material == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadNextCode();
      });
    }
  }

  Future<void> _loadNextCode() async {
    if (!mounted) return;
    try {
      final next = await context.read<MaterialProvider>().getNextMaterialCode();
      if (!mounted || _codeController.text != 'M001') return;
      _codeController.text = next;
    } catch (_) {
      if (!mounted || _codeController.text.trim().isNotEmpty) return;
      _codeController.text = 'M001';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _quantityController.dispose();
    _priceController.dispose();
    _supplierController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickValue({
    required String title,
    required String current,
    required List<String> items,
    required ValueChanged<String> onSelected,
  }) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        final height = MediaQuery.sizeOf(context).height * 0.7;
        return SafeArea(
          child: SizedBox(
            height: height > 520 ? 520 : height,
            child: MaterialTypeFilterMenu(
              title: title,
              value: current,
              items: items,
              onSelected: (value) => Navigator.of(context).pop(value),
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    onSelected(selected);
  }

  Future<void> _submit() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    if (_saving) return;
    if (!isMaterialNameValid(_nameController.text)) {
      SuccessToastManager.showError(context, message: '请输入材料名称');
      return;
    }

    setState(() => _saving = true);
    try {
      var code = _codeController.text;
      if (!_isEditing && code.trim().isEmpty) {
        try {
          code = await context.read<MaterialProvider>().getNextMaterialCode();
        } catch (_) {
          code = 'M001';
        }
      }
      if (!mounted) return;

      final draft = buildMaterialDraft(
        existing: widget.material,
        name: _nameController.text,
        code: code,
        type: _selectedType,
        unit: _selectedUnit,
        priceText: _priceController.text,
        quantityText: _quantityController.text,
        supplier: _supplierController.text,
        description: _descriptionController.text,
      );
      final provider = context.read<MaterialProvider>();
      final success =
          _isEditing
              ? await provider.updateMaterial(draft) > 0
              : isSavedMaterialId(await provider.addMaterial(draft));
      if (!mounted) return;
      if (success) {
        Navigator.of(context).pop(true);
        return;
      }
      SuccessToastManager.showError(context, message: '操作失败');
    } catch (error) {
      if (!mounted) return;
      SuccessToastManager.showError(context, message: '操作失败: $error');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _refreshValue() {
    if (mounted) setState(() {});
  }

  Future<void> _selectType() => _pickValue(
    title: '材料类型',
    current: _selectedType,
    items: _typeItems,
    onSelected: (value) => setState(() => _selectedType = value),
  );

  Future<void> _selectUnit() => _pickValue(
    title: '单位',
    current: _selectedUnit,
    items: _unitItems,
    onSelected: (value) => setState(() => _selectedUnit = value),
  );

  @override
  Widget build(BuildContext context) {
    final total =
        parseStockQuantity(_quantityController.text) *
        parseDefaultPrice(_priceController.text);
    return Scaffold(
      backgroundColor: MaterialUiStyle.pageBg,
      appBar: AppBar(
        title: Text(
          _isEditing ? '编辑材料' : '添加材料',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        backgroundColor: Colors.white,
        foregroundColor: MaterialUiStyle.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          tooltip: '返回',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          MaterialSectionCard(
            title: '基本信息',
            icon: Icons.inventory_2_outlined,
            hint: _isEditing ? widget.material?.materialCode : '材料资料',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _field(
                  controller: _nameController,
                  label: '材料名称',
                  hint: '请输入材料名称',
                  icon: Icons.inventory_2_outlined,
                  requiredField: true,
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final code = _field(
                      controller: _codeController,
                      label: '材料编码',
                      hint: '例如: M001',
                      icon: Icons.qr_code,
                    );
                    final type = MaterialChoiceTile(
                      icon: Icons.category_outlined,
                      label: '材料类型',
                      value: _selectedType,
                      onTap: _saving ? null : _selectType,
                    );
                    if (MediaQuery.textScalerOf(context).scale(13) > 20) {
                      return Column(
                        children: [code, const SizedBox(height: 10), type],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: code),
                        const SizedBox(width: 9),
                        Expanded(flex: 7, child: type),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          MaterialSectionCard(
            title: '数量与价格',
            icon: Icons.bar_chart,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _numberField(
                        controller: _quantityController,
                        label: '数量',
                        color: MaterialUiStyle.quantity,
                        background: MaterialUiStyle.quantityBg,
                        border: MaterialUiStyle.quantityBorder,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: _numberField(
                        controller: _priceController,
                        label: '默认价格',
                        color: MaterialUiStyle.price,
                        background: MaterialUiStyle.priceBg,
                        border: MaterialUiStyle.priceBorder,
                        price: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                MaterialFieldLabel(
                  label: _selectedUnit.isEmpty ? '单位 · 未设置' : '单位',
                  icon: Icons.straighten,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final unit in _visibleUnits)
                      ChoiceChip(
                        label: Text(unit),
                        selected: _selectedUnit == unit,
                        onSelected:
                            _saving
                                ? null
                                : (_) => setState(() => _selectedUnit = unit),
                        showCheckmark: false,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          color:
                              _selectedUnit == unit
                                  ? MaterialUiStyle.accentDeep
                                  : MaterialUiStyle.secondary,
                        ),
                        selectedColor: MaterialUiStyle.accentSoft,
                        backgroundColor: MaterialUiStyle.pageBg,
                        side: BorderSide(
                          color:
                              _selectedUnit == unit
                                  ? MaterialUiStyle.accentBorder
                                  : MaterialUiStyle.pageBg,
                        ),
                        shape: const StadiumBorder(),
                        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                      ),
                    ActionChip(
                      label: const Text('更多', style: TextStyle(fontSize: 11)),
                      avatar: const Icon(Icons.expand_more, size: 15),
                      onPressed: _saving ? null : _selectUnit,
                      backgroundColor: MaterialUiStyle.pageBg,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      side: BorderSide.none,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: MaterialUiStyle.priceBg,
                    border: Border.all(color: MaterialUiStyle.priceBorder),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '参考价值（数量 × 默认价格）',
                          style: TextStyle(
                            fontSize: 11,
                            color: MaterialUiStyle.accentDeep,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        fit: FlexFit.tight,
                        child: SingleLineAmountText(
                          text: MaterialUiStyle.currency(
                            total.isFinite ? total : 0,
                          ),
                          alignment: Alignment.centerRight,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: MaterialUiStyle.accentDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          MaterialSectionCard(
            title: '补充说明',
            icon: Icons.notes,
            hint: '选填',
            child: Column(
              children: [
                _field(
                  controller: _supplierController,
                  label: '供应商',
                  hint: '请输入供应商名称',
                  icon: Icons.business_outlined,
                ),
                const SizedBox(height: 10),
                _field(
                  controller: _descriptionController,
                  label: '描述',
                  hint: '请输入材料描述信息',
                  icon: Icons.description_outlined,
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            8,
            14,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 91,
                child: OutlinedButton(
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: MaterialUiStyle.secondary,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: MaterialUiStyle.border),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: _saving ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: MaterialUiStyle.accent,
                    foregroundColor: Colors.white,
                    side: BorderSide.none,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child:
                      _saving
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                          : Text(
                            _isEditing ? '保存修改' : '添加材料',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<String> get _visibleUnits {
    const common = ['个', '件', '盒', '包', '瓶', '支'];
    if (_selectedUnit.isEmpty || common.contains(_selectedUnit)) return common;
    return [...common.take(5), _selectedUnit];
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool requiredField = false,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MaterialFieldLabel(
          label: label,
          icon: icon,
          requiredField: requiredField,
        ),
        TextField(
          controller: controller,
          enabled: !_saving,
          maxLines: maxLines,
          style: const TextStyle(fontSize: 14, color: MaterialUiStyle.text),
          decoration: MaterialUiStyle.inputDecoration(hint: hint),
        ),
      ],
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String label,
    required Color color,
    required Color background,
    required Color border,
    bool price = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(height: 5),
          TextField(
            controller: controller,
            enabled: !_saving,
            keyboardType: TextInputType.numberWithOptions(decimal: price),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: color,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(vertical: 2),
              prefixText: price ? '¥ ' : null,
              prefixStyle: TextStyle(fontSize: 14, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

bool isSavedMaterialId(int id) =>
    id > 0 || (id < 0 && boundReplicaSession != null);
