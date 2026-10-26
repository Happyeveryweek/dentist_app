import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/medical_record_template.dart';
import '../helpers/medical_template_category_style_helper.dart';
import 'medical_template_sub_type_tile.dart';
import '../../../widgets/data_list/data_list.dart';

/// 病历模板类型卡片
/// 显示主类型及其子类型
class MedicalTemplateTypeCard extends StatefulWidget {
  final MedicalRecordTemplate mainType;
  final List<MedicalRecordTemplate> children;
  final String category;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onAddSubType;
  final Function(MedicalRecordTemplate) onSubTypeEdit;
  final Function(MedicalRecordTemplate) onSubTypeDelete;

  const MedicalTemplateTypeCard({
    Key? key,
    required this.mainType,
    required this.children,
    required this.category,
    required this.onEdit,
    required this.onDelete,
    required this.onAddSubType,
    required this.onSubTypeEdit,
    required this.onSubTypeDelete,
  }) : super(key: key);

  @override
  State<MedicalTemplateTypeCard> createState() =>
      _MedicalTemplateTypeCardState();
}

class _MedicalTemplateTypeCardState extends State<MedicalTemplateTypeCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final categoryColor = MedicalTemplateCategoryStyleHelper.getCategoryColor(
      widget.category,
    );
    final description = widget.mainType.description;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DataListRow(
          onTap: () => setState(() => _isExpanded = !_isExpanded),
          cells: [
            AvatarNameCell(
              name: widget.mainType.name,
              color: categoryColor,
              square: true,
            ),
            CellText(description.isNotEmpty ? description : '—', muted: true),
            SoftChip(
              label: '${widget.children.length} 项',
              color: categoryColor,
            ),
          ],
          actions: DataListActions(
            leading: [
              GhostIconButton(
                icon: _isExpanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                tooltip: _isExpanded ? '收起子类型' : '展开子类型',
                onPressed: () => setState(() => _isExpanded = !_isExpanded),
              ),
            ],
            onEdit: widget.onEdit,
            onDelete: widget.onDelete,
          ),
        ),
        if (_isExpanded)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(32, 8, 16, 8),
            decoration: BoxDecoration(
              color: tokens.mutedBackground,
              border: Border(bottom: BorderSide(color: tokens.divider)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...widget.children.map(
                  (child) => MedicalTemplateSubTypeTile(
                    subType: child,
                    category: widget.category,
                    onEdit: () => widget.onSubTypeEdit(child),
                    onDelete: () => widget.onSubTypeDelete(child),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.onAddSubType,
                    icon: Icon(Icons.add_rounded,
                        size: 16, color: tokens.primaryAccent),
                    label: Text(
                      '添加子类型',
                      style: TextStyle(color: tokens.primaryAccent),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
