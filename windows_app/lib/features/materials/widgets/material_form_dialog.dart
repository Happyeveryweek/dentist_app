import '../../../services/data_sync/replica_form_mixin.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/material.dart' as material_models;
import '../../../providers/material_provider.dart';
import '../../../widgets/success_toast.dart';
import 'material_form_field.dart';
import 'material_dropdown_field.dart';
import 'material_unit_dropdown.dart';
import '../../../utils/log_manager.dart';

/// 材料表单对话框（添加 / 编辑），布局对齐 materials_dialog_proto。
class MaterialFormDialog extends StatefulWidget {
  final material_models.MaterialInfo? material;
  final List<String> materialTypes;
  final VoidCallback onSuccess;
  final String Function(String?) fixMaybeDecoded;

  const MaterialFormDialog({
    Key? key,
    this.material,
    required this.materialTypes,
    required this.onSuccess,
    required this.fixMaybeDecoded,
  }) : super(key: key);

  @override
  State<MaterialFormDialog> createState() => _MaterialFormDialogState();
}

class _MaterialFormDialogState extends State<MaterialFormDialog>
    with ReplicaFormMixin<MaterialFormDialog> {
  late TextEditingController _nameController;
  late TextEditingController _codeController;
  late TextEditingController _priceController;
  late TextEditingController _supplierController;
  late TextEditingController _descriptionController;
  late TextEditingController _quantityController;
  late TextEditingController _unitController;

  late String _selectedType;

  final List<String> _unitOptions = [
    '个',
    '瓶',
    '把',
    '盒',
    '包',
    '支',
    '片',
    '克',
    '毫升',
    '米',
    '厘米',
    '箱',
    '卷',
    '袋',
    '套',
    '件',
    '条',
    '块',
    '粒',
    '颗',
    '根',
    '张',
    '台',
    '架',
    '组',
    '对',
    '双',
    '副',
    '只',
    '枚',
    '筒',
    '罐',
    '桶'
  ];

  bool get isEditing => widget.material != null;

  @override
  void initState() {
    super.initState();
    final initialReplicaRow = widget.material;
    initializeReplicaEdit(displayedRows: {
      if (initialReplicaRow != null && initialReplicaRow.id != null)
        'materials:${initialReplicaRow.id}': initialReplicaRow.toMap(),
    });
    _nameController =
        TextEditingController(text: widget.material?.materialName ?? '');
    _priceController = TextEditingController(
        text: widget.material?.defaultPrice.toString() ?? '0.0');
    _supplierController =
        TextEditingController(text: widget.material?.supplier ?? '');
    _descriptionController = TextEditingController(
        text: widget.fixMaybeDecoded(widget.material?.description ?? ''));
    _quantityController = TextEditingController(
        text: widget.material?.stockQuantity.toString() ?? '1');

    _selectedType = widget.material?.materialType ?? '其他';
    final unit = isEditing ? widget.material?.unit ?? '' : '个';
    _unitController = TextEditingController(text: unit);

    if (isEditing) {
      _codeController =
          TextEditingController(text: widget.material?.materialCode ?? '');
    } else {
      _codeController = TextEditingController(text: 'M001');
      _initializeNextCode();
    }
  }

  Future<void> _initializeNextCode() async {
    try {
      final materialProvider =
          Provider.of<MaterialProvider>(context, listen: false);
      final nextCode = await materialProvider.getNextMaterialCode();
      if (!mounted) return;
      setState(() {
        _codeController.text = nextCode;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _codeController.text = 'M001';
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _priceController.dispose();
    _supplierController.dispose();
    _descriptionController.dispose();
    _quantityController.dispose();
    _unitController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('请输入材料名称'),
          backgroundColor: context.tokens.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final price = double.tryParse(_priceController.text) ?? 0.0;

      String? materialCode;
      if (isEditing) {
        materialCode = _codeController.text.trim().isEmpty
            ? null
            : _codeController.text.trim();
      } else {
        if (_codeController.text.trim().isEmpty) {
          final materialProvider =
              Provider.of<MaterialProvider>(context, listen: false);
          try {
            materialCode = await materialProvider.getNextMaterialCode();
          } catch (e) {
            LogManager.e('MaterialFormDialog', '自动生成材料编码失败', error: e);
            materialCode = 'M001';
          }
        } else {
          materialCode = _codeController.text.trim();
        }
      }

      final newMaterial = material_models.MaterialInfo(
        id: widget.material?.id,
        materialName: _nameController.text.trim(),
        materialCode: materialCode,
        materialType: _selectedType,
        specification: widget.material?.specification,
        unit: _unitController.text.trim().isEmpty
            ? null
            : _unitController.text.trim(),
        defaultPrice: price,
        stockQuantity: int.tryParse(_quantityController.text.trim()) ?? 0,
        minStock: widget.material?.minStock ?? 0,
        supplier: _supplierController.text.trim().isEmpty
            ? null
            : _supplierController.text.trim(),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        createdAt: widget.material?.createdAt,
      );

      if (!mounted) return;
      final materialProvider =
          Provider.of<MaterialProvider>(context, listen: false);
      bool success;

      if (isEditing) {
        success = await materialProvider.updateMaterial(newMaterial);
      } else {
        final newId = await materialProvider.addMaterial(newMaterial);
        success = newId > 0;
      }

      if (success) {
        if (!mounted) return;
        Navigator.of(context).pop(true);
        widget.onSuccess();
        AppToastManager.showSuccess(context,
            message: isEditing ? '材料更新成功' : '材料添加成功');
      } else {
        if (!mounted) return;
        AppToastManager.showError(context, message: '操作失败');
      }
    } catch (e) {
      if (!mounted) return;
      AppToastManager.showError(context, message: '操作失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
        child: SizedBox(
          width: 640,
          child: Material(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(),
                Flexible(child: _buildForm()),
                _buildFooter(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      decoration: BoxDecoration(gradient: context.tokens.primaryHeaderGradient),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.onPrimary.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isEditing ? Icons.edit_rounded : Icons.add_rounded,
              color: colors.onPrimary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEditing ? '编辑材料' : '添加材料',
                  style: TextStyle(
                    color: colors.onPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isEditing ? '修改已有材料 · 紧凑双列表单' : '新建库存材料 · 紫粉灰系统风格',
                  style: TextStyle(
                    color: colors.onPrimary.withValues(alpha: 0.88),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colors.onPrimary.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              isEditing ? '编辑' : '新建',
              style: TextStyle(
                color: colors.onPrimary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(false),
            icon: Icon(Icons.close_rounded, color: colors.onPrimary, size: 20),
            tooltip: '关闭',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildNote() {
    final tokens = context.tokens;
    final text = isEditing
        ? '编码已占用时保存会提示；数量用于入库参考，列表不强调库存水位。'
        : '必填仅「材料名称」。编码留空将自动生成下一号。';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.primaryAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: tokens.textMuted, height: 1.35),
      ),
    );
  }

  Widget _buildUnitField() {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.straighten_rounded,
                size: 15, color: tokens.primaryAccent),
            const SizedBox(width: 5),
            Text(
              '单位',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: context.colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        MaterialUnitDropdown(
          controller: _unitController,
          options: _unitOptions,
          onSelected: (value) {
            setState(() {
              _unitController.text = value;
            });
          },
        ),
      ],
    );
  }

  Widget _buildForm() {
    final types = widget.materialTypes.where((type) => type != '全部').toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildNote(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: MaterialFormField(
                  controller: _nameController,
                  label: '材料名称',
                  hint: '请输入材料名称',
                  icon: Icons.inventory_rounded,
                  isRequired: true,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: MaterialFormField(
                  controller: _codeController,
                  label: '材料编码',
                  hint: '例如: M001',
                  icon: Icons.qr_code_rounded,
                  labelHint: '可自动生成',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: MaterialDropdownField(
                  value: _selectedType,
                  label: '材料类型',
                  icon: Icons.category_rounded,
                  items: types,
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _selectedType = value);
                    }
                  },
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: MaterialFormField(
                  controller: _priceController,
                  label: '单价 (元)',
                  hint: '0.00',
                  icon: Icons.attach_money_rounded,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: MaterialFormField(
                  controller: _quantityController,
                  label: '数量',
                  hint: '例如: 1',
                  icon: Icons.numbers_rounded,
                  keyboardType: TextInputType.number,
                  labelHint: '自用默认 1',
                ),
              ),
              const SizedBox(width: 14),
              Expanded(child: _buildUnitField()),
            ],
          ),
          const SizedBox(height: 12),
          MaterialFormField(
            controller: _supplierController,
            label: '供应商',
            hint: '可选',
            icon: Icons.business_rounded,
          ),
          const SizedBox(height: 12),
          MaterialFormField(
            controller: _descriptionController,
            label: '描述',
            hint: '用途、规格、注意事项…',
            icon: Icons.description_rounded,
            maxLines: 3,
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.divider)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.cardBackground,
            tokens.mutedBackground.withValues(alpha: 0.55),
          ],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            key: const ValueKey('material-form-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: tokens.border),
              ),
              foregroundColor: context.colors.onSurface,
            ),
            child: const Text('取消',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            key: const ValueKey('material-form-submit'),
            onPressed: _handleSubmit,
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.primaryAccent,
              foregroundColor: tokens.cardBackground,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: Text(
              isEditing ? '保存修改' : '添加',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
