import '../../../services/data_sync/replica_form_mixin.dart';
import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/medical_template.dart';
import '../../../services/medical_template_service.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 医疗模板编辑对话框（对齐 template_dialog_proto：左编辑右预览）。
class MedicalTemplateEditDialog extends StatefulWidget {
  final String templateType;
  final MedicalTemplate? template;
  final Function(MedicalTemplate)? onSaved;

  const MedicalTemplateEditDialog({
    Key? key,
    required this.templateType,
    this.template,
    this.onSaved,
  }) : super(key: key);

  @override
  State<MedicalTemplateEditDialog> createState() =>
      _MedicalTemplateEditDialogState();
}

class _MedicalTemplateEditDialogState extends State<MedicalTemplateEditDialog>
    with ReplicaFormMixin<MedicalTemplateEditDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();

  bool _isLoading = false;

  bool get _isEditing => widget.template != null;
  bool get _isTreatment => widget.templateType == MedicalTemplateType.treatment;

  @override
  void initState() {
    super.initState();
    initializeReplicaEdit();
    _initializeForm();
    _titleController.addListener(_onChanged);
    _contentController.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _titleController.removeListener(_onChanged);
    _contentController.removeListener(_onChanged);
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _initializeForm() {
    final template = widget.template;
    if (template != null) {
      _titleController.text = template.title;
      _contentController.text = template.content;
    }
  }

  List<String> get _previewLines {
    return _contentController.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final typeName = MedicalTemplateType.getTypeName(widget.templateType);
    return ThemedDialogShell(
      width: 720,
      header: ThemedDialogHeader(
        icon: _isEditing ? Icons.edit_rounded : Icons.add_rounded,
        title: _isEditing ? '编辑模板' : '添加模板',
        subtitle: '$typeName · 左编辑右预览',
        badge: _isEditing ? '编辑' : '新建',
        onClose: _isLoading ? null : () => Navigator.of(context).pop(),
        closeEnabled: !_isLoading,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            children: [
              _buildTypeBanner(),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 560;
                  if (!wide) {
                    return Column(
                      children: [
                        _buildEditorSection(),
                        const SizedBox(height: 12),
                        _buildPreviewPanel(),
                      ],
                    );
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 115, child: _buildEditorSection()),
                        const SizedBox(width: 12),
                        Expanded(flex: 85, child: _buildPreviewPanel()),
                      ],
                    ),
                  );
                },
              ),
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

  Widget _buildTypeBanner() {
    final tokens = context.tokens;
    final accent = _isTreatment ? tokens.success : tokens.primaryAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  accent,
                  Color.lerp(accent, tokens.secondaryAccent, 0.35) ?? accent,
                ],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              _isTreatment
                  ? Icons.healing_rounded
                  : Icons.sticky_note_2_outlined,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  MedicalTemplateType.getTypeName(widget.templateType),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _isTreatment ? '用于快速填入治疗计划，建议按步骤编写' : '用于快速填入注意事项，建议分条列出要点',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorSection() {
    return ThemedDialogSection(
      icon: Icons.description_outlined,
      title: '编辑区',
      hint: '标题 + 正文',
      child: Column(
        children: [
          ThemedDialogLabeledField(
            label: '模板标题',
            requiredField: true,
            child: TextFormField(
              controller: _titleController,
              style: TextStyle(fontSize: 13, color: context.colors.onSurface),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入模板标题';
                }
                if (value.trim().length < 2) {
                  return '标题至少需要2个字符';
                }
                return null;
              },
              decoration: ThemedDialogLabeledField.decoration(
                context,
                hint: '请输入模板标题',
              ),
            ),
          ),
          const SizedBox(height: 10),
          ThemedDialogLabeledField(
            label: '模板内容',
            requiredField: true,
            child: TextFormField(
              controller: _contentController,
              maxLines: 10,
              minLines: 8,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: context.colors.onSurface,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入模板内容';
                }
                if (value.trim().length < 5) {
                  return '内容至少需要5个字符';
                }
                return null;
              },
              decoration: ThemedDialogLabeledField.decoration(
                context,
                hint: '请输入模板内容，每行一个步骤或要点',
              ),
            ),
          ),
          ThemedDialogTip(
            _isTreatment
                ? '治疗方案模板用于快速填入治疗计划，建议按步骤编写（每行一步）。'
                : '医嘱模板用于快速填入注意事项，建议分条列出要点（每行一条）。',
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewPanel() {
    final tokens = context.tokens;
    final lines = _previewLines;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: tokens.mutedBackground.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.format_list_numbered_rounded,
                  size: 14, color: tokens.primaryAccent),
              const SizedBox(width: 6),
              Text(
                '步骤预览',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.primaryAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (lines.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 12),
              child: Center(
                child: Text(
                  '输入内容后，这里按行拆成编号步骤',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: tokens.textMuted),
                ),
              ),
            )
          else
            ...List.generate(lines.length, (index) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        lines[index],
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: context.colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _saveTemplate() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    if (_formKey.currentState?.validate() != true) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final template = MedicalTemplate(
        id: widget.template?.id ??
            MedicalTemplateService.generateTemplateId(widget.templateType),
        title: _titleController.text.trim(),
        content: _contentController.text.trim(),
        type: widget.templateType,
        createdAt: widget.template?.createdAt,
        sortOrder: widget.template?.sortOrder ?? 999,
      );

      if (widget.template == null) {
        await MedicalTemplateService.addTemplate(template);
        if (!mounted) return;
        AppToastManager.showSuccess(
          context,
          message: '模板添加成功',
          duration: const Duration(seconds: 2),
        );
      } else {
        await MedicalTemplateService.updateTemplate(template);
        if (!mounted) return;
        AppToastManager.showSuccess(
          context,
          message: '模板更新成功',
          duration: const Duration(seconds: 2),
        );
      }

      widget.onSaved?.call(template);

      if (mounted) {
        Navigator.of(context).pop(template);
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
