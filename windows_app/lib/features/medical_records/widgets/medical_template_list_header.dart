import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../helpers/medical_template_category_style_helper.dart';

/// 病历模板列表工具栏
/// 显示图标、标题、统计、添加按钮
class MedicalTemplateListHeader extends StatelessWidget {
  final String category;
  final String title;
  final int count;
  /// 旧版列表内的添加按钮；页面顶部已有主按钮时传 null 隐藏。
  final VoidCallback? onAdd;

  const MedicalTemplateListHeader({
    Key? key,
    required this.category,
    required this.title,
    required this.count,
    this.onAdd,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            MedicalTemplateCategoryStyleHelper.getCategoryColor(category)
                .withValues(alpha: 0.1),
            MedicalTemplateCategoryStyleHelper.getCategoryColor(category)
                .withValues(alpha: 0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: MedicalTemplateCategoryStyleHelper.getCategoryColor(category)
              .withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          // 图标和标题
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color:
                  MedicalTemplateCategoryStyleHelper.getCategoryColor(category)
                      .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              MedicalTemplateCategoryStyleHelper.getCategoryIcon(category),
              color:
                  MedicalTemplateCategoryStyleHelper.getCategoryColor(category),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color:
                        MedicalTemplateCategoryStyleHelper.getCategoryColorDark(
                            category),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '共 $count 个疾病类型',
                  style: TextStyle(
                    fontSize: 12,
                    color: MedicalTemplateCategoryStyleHelper
                        .getCategoryColorMedium(category),
                  ),
                ),
              ],
            ),
          ),
          // 添加按钮 - 紧凑版（仅在提供 onAdd 时显示）
          if (onAdd != null)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  MedicalTemplateCategoryStyleHelper.getCategoryColor(category),
                  MedicalTemplateCategoryStyleHelper.getCategoryColorMedium(
                      category),
                ],
              ),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: MedicalTemplateCategoryStyleHelper.getCategoryColor(
                          category)
                      .withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: ElevatedButton.icon(
              onPressed: onAdd,
              icon: Icon(Icons.add_rounded, color: tokens.cardBackground, size: 20),
              label: Text(
                '添加类型',
                style: TextStyle(
                  color: tokens.cardBackground,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
