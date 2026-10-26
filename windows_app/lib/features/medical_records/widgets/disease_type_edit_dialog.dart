import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/medical_record_template.dart';
import '../../../providers/medical_record_provider.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../../../utils/log_manager.dart';

/// 疾病类型编辑对话框（对齐 medical_record_dialog_proto）。
class DiseaseTypeEditDialog extends StatefulWidget {
  final String? category;
  final String? parentName;
  final MedicalRecordTemplate? template;
  final Function(MedicalRecordTemplate)? onSaved;

  const DiseaseTypeEditDialog({
    Key? key,
    this.category,
    this.parentName,
    this.template,
    this.onSaved,
  }) : super(key: key);

  @override
  State<DiseaseTypeEditDialog> createState() => _DiseaseTypeEditDialogState();
}

class _DiseaseTypeEditDialogState extends State<DiseaseTypeEditDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();

  String? _selectedCategory;
  String? _selectedParentName;
  bool _isLoading = false;
  List<String> _availableParentTypes = [];
  bool _isMainType = true;

  bool get _isEditing => widget.template != null;
  bool get _canChangeStructure => !_isEditing;

  static const _categories = [
    (
      MedicalRecordTemplateCategory.dentalDisease,
      '牙科疾病',
    ),
    (
      MedicalRecordTemplateCategory.systemicDisease,
      '全身疾病',
    ),
    (
      MedicalRecordTemplateCategory.allergy,
      '过敏类型',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _initializeForm();
    _loadAvailableParentTypes();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _initializeForm() {
    final template = widget.template;
    if (template != null) {
      _nameController.text = template.name;
      _descriptionController.text = template.description;
      _selectedCategory = template.category;
      _selectedParentName = template.parentName;
      _isMainType = template.isMainType;
    } else {
      _selectedCategory = widget.category;
      _selectedParentName = widget.parentName;
      _isMainType = widget.parentName == null;
    }
  }

  Future<void> _loadAvailableParentTypes() async {
    final selectedCategory = _selectedCategory;
    if (selectedCategory == null) return;

    try {
      final provider =
          Provider.of<MedicalRecordProvider>(context, listen: false);
      final templates = await provider.getTemplatesByCategory(selectedCategory,
          forceRefresh: true);

      setState(() {
        _availableParentTypes =
            templates.where((t) => t.isMainType).map((t) => t.name).toList();
      });
    } catch (e) {
      LogManager.e('DiseaseTypeEditDialog', '加载父类型失败', error: e);
    }
  }

  String _categoryDisplayName(String? category) {
    if (category == null || category.isEmpty) return '选择类别';
    return MedicalRecordTemplateCategory.getCategoryName(category);
  }

  @override
  Widget build(BuildContext context) {
    final badge = _isEditing ? '编辑' : (_isMainType ? '新建' : '子类型');
    return ThemedDialogShell(
      width: 580,
      header: ThemedDialogHeader(
        icon: _isEditing ? Icons.edit_rounded : Icons.add_rounded,
        title: _isEditing ? '编辑疾病类型' : '添加疾病类型',
        subtitle: '${_categoryDisplayName(_selectedCategory)} · 分区卡片全新布局',
        badge: badge,
        onClose: _isLoading ? null : () => Navigator.of(context).pop(),
        closeEnabled: !_isLoading,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            children: [
              _buildCategorySection(),
              const SizedBox(height: 12),
              _buildHierarchySection(),
              const SizedBox(height: 12),
              _buildBasicInfoSection(),
            ],
          ),
        ),
      ),
      footer: ThemedDialogFooter(
        cancelEnabled: !_isLoading,
        onCancel: () => Navigator.of(context).pop(),
        primaryLabel: _isEditing ? '保存' : '添加',
        primaryEnabled: !_isLoading,
        onPrimary: _isLoading ? null : _saveTemplate,
      ),
    );
  }

  Widget _buildCategorySection() {
    return ThemedDialogSection(
      icon: Icons.medical_services_outlined,
      title: '所属类别',
      hint: '三选一',
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: _categories.map((entry) {
          final value = entry.$1;
          final label = entry.$2;
          final selected = _selectedCategory == value;
          return ThemedDialogPill(
            label: label,
            selected: selected,
            onTap: !_canChangeStructure
                ? null
                : () {
                    setState(() {
                      _selectedCategory = value;
                      _selectedParentName = null;
                      _availableParentTypes.clear();
                    });
                    _loadAvailableParentTypes();
                  },
          );
        }).toList(),
      ),
    );
  }

  Widget _buildHierarchySection() {
    return ThemedDialogSection(
      icon: Icons.check_rounded,
      iconColor: context.tokens.success,
      title: '层级',
      hint: '主类型可含多个子类型',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: ThemedDialogSelectCard(
                  title: '主类型',
                  description: '顶级分类，用于归类管理',
                  selected: _isMainType,
                  onTap: !_canChangeStructure
                      ? null
                      : () {
                          setState(() {
                            _isMainType = true;
                            _selectedParentName = null;
                          });
                        },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ThemedDialogSelectCard(
                  title: '子类型',
                  description: '从属某一主类型的明细项',
                  selected: !_isMainType,
                  onTap: !_canChangeStructure
                      ? null
                      : () {
                          setState(() {
                            _isMainType = false;
                          });
                        },
                ),
              ),
            ],
          ),
          if (!_isMainType) ...[
            const SizedBox(height: 10),
            ThemedDialogLabeledField(
              label: '父类型',
              requiredField: true,
              child: CompactDropdownFormField<String>(
                value: _selectedParentName,
                hint: Text(
                  '请选择父类型',
                  style: TextStyle(
                    fontSize: 13,
                    color: context.tokens.textMuted,
                  ),
                ),
                menuMaxHeight: 220,
                decoration: ThemedDialogLabeledField.decoration(
                  context,
                  hint: '请选择父类型',
                ),
                items: _availableParentTypes.map((parentType) {
                  return CompactDropdownItem<String>(
                    value: parentType,
                    child: Text(
                      parentType,
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  setState(() {
                    _selectedParentName = value;
                  });
                },
              ),
            ),
            if (_availableParentTypes.isEmpty && _selectedCategory != null)
              const ThemedDialogTip('该类别下暂无主类型，请先创建主类型。'),
          ],
        ],
      ),
    );
  }

  Widget _buildBasicInfoSection() {
    return ThemedDialogSection(
      icon: Icons.description_outlined,
      iconColor: context.tokens.secondaryAccent,
      title: '基本信息',
      child: Column(
        children: [
          ThemedDialogLabeledField(
            label: '名称',
            requiredField: true,
            child: TextFormField(
              controller: _nameController,
              style: TextStyle(fontSize: 13, color: context.colors.onSurface),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入名称';
                }
                if (value.trim().length < 2) {
                  return '名称至少需要2个字符';
                }
                return null;
              },
              decoration: ThemedDialogLabeledField.decoration(
                context,
                hint: '请输入疾病类型名称',
              ),
            ),
          ),
          const SizedBox(height: 10),
          ThemedDialogLabeledField(
            label: '描述',
            child: TextFormField(
              controller: _descriptionController,
              maxLines: 3,
              style: TextStyle(fontSize: 13, color: context.colors.onSurface),
              decoration: ThemedDialogLabeledField.decoration(
                context,
                hint: '可选 · 详细说明用途或临床表现…',
              ),
            ),
          ),
          ThemedDialogTip(
            _isMainType ? '主类型用于分类管理，可以包含多个子类型。' : '子类型属于某个主类型，用于更详细的分类。',
          ),
        ],
      ),
    );
  }

  Future<void> _saveTemplate() async {
    if (_formKey.currentState?.validate() != true) {
      return;
    }

    final selectedCategory = _selectedCategory;
    final selectedParentName = _selectedParentName;
    if (selectedCategory == null) {
      AppToastManager.showError(
        context,
        message: '请选择类别',
        duration: const Duration(seconds: 3),
      );
      return;
    }

    if (!_isMainType &&
        (selectedParentName == null || selectedParentName.isEmpty)) {
      AppToastManager.showError(
        context,
        message: '子类型必须选择父类型',
        duration: const Duration(seconds: 3),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final provider =
          Provider.of<MedicalRecordProvider>(context, listen: false);

      final template = MedicalRecordTemplate(
        id: widget.template?.id,
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        category: selectedCategory,
        parentName: _isMainType ? null : selectedParentName,
      );

      if (widget.template == null) {
        final templateId = await provider.createTemplate(template);
        final savedTemplate = template.copyWith(id: templateId);

        if (!mounted) return;
        AppToastManager.showSuccess(
          context,
          message: '疾病类型添加成功',
          duration: const Duration(seconds: 2),
        );

        widget.onSaved?.call(savedTemplate);

        if (mounted) {
          Navigator.of(context).pop(savedTemplate);
        }
      } else {
        final success = await provider.updateTemplate(template);
        if (success) {
          if (!mounted) return;
          AppToastManager.showSuccess(
            context,
            message: '疾病类型更新成功',
            duration: const Duration(seconds: 2),
          );

          widget.onSaved?.call(template);

          if (mounted) {
            Navigator.of(context).pop(template);
          }
        } else {
          throw Exception('更新失败');
        }
      }
    } catch (e) {
      if (!mounted) return;
      AppToastManager.showError(
        context,
        message: '保存失败: $e',
        duration: const Duration(seconds: 4),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }
}
