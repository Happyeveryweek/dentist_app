import '../../../widgets/desktop_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 采购记录表单的基本信息输入区域（对齐 materials / purchase_dialog_proto）。
class PurchaseFormBasicInfoSection extends StatelessWidget {
  final TextEditingController dateController;
  final TextEditingController supplierController;
  final TextEditingController doctorController;
  final TextEditingController notesController;
  final bool isEditing;
  final DateTime? initialDate;

  const PurchaseFormBasicInfoSection({
    super.key,
    required this.dateController,
    required this.supplierController,
    required this.doctorController,
    required this.notesController,
    required this.isEditing,
    this.initialDate,
  });

  InputDecoration _fieldDecoration(BuildContext context,
      {required String hint}) {
    final tokens = context.tokens;
    // TextField 自身不画框；外框由 _labeledField 的 Container 负责。
    // 全套 none 以覆盖 Theme.inputDecorationTheme。
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    );
  }

  Widget _labeledField({
    required BuildContext context,
    required String label,
    required IconData icon,
    required Widget field,
    bool requiredField = false,
  }) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: tokens.primaryAccent),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: context.colors.onSurface,
              ),
            ),
            if (requiredField) ...[
              const SizedBox(width: 3),
              Text(
                '*',
                style: TextStyle(
                  color: tokens.error,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        Container(
          decoration: BoxDecoration(
            color: tokens.inputBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tokens.border, width: 1),
          ),
          child: field,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ThemedDialogSection(
      icon: Icons.info_outline_rounded,
      title: '基本信息',
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _labeledField(
                  context: context,
                  label: '采购日期',
                  icon: Icons.calendar_today_outlined,
                  requiredField: true,
                  field: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Builder(
                        builder: (anchorContext) => TextField(
                              controller: dateController,
                              decoration:
                                  _fieldDecoration(context, hint: '选择日期'),
                              readOnly: true,
                              style:
                                  const TextStyle(fontSize: 13, height: 1.25),
                              onTap: () =>
                                  DesktopPicker.at(anchorContext, () async {
                                final date = await ModernDatePickerDialog.show(
                                  context,
                                  initialDate: isEditing
                                      ? (initialDate ?? DateTime.now())
                                      : DateTime.now(),
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime.now()
                                      .add(const Duration(days: 365)),
                                  title: '选择采购日期',
                                );
                                if (date != null) {
                                  dateController.text =
                                      DateFormat('yyyy-MM-dd').format(date);
                                }
                              }),
                            )),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _labeledField(
                  context: context,
                  label: '供应商',
                  icon: Icons.storefront_outlined,
                  field: TextField(
                    controller: supplierController,
                    decoration: _fieldDecoration(context, hint: '可选'),
                    style: const TextStyle(fontSize: 13, height: 1.25),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _labeledField(
                  context: context,
                  label: '采购医生',
                  icon: Icons.person_outline_rounded,
                  field: TextField(
                    controller: doctorController,
                    decoration: _fieldDecoration(context, hint: '可选'),
                    style: const TextStyle(fontSize: 13, height: 1.25),
                    maxLines: 1,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _labeledField(
                  context: context,
                  label: '备注',
                  icon: Icons.notes_outlined,
                  field: TextField(
                    controller: notesController,
                    decoration: _fieldDecoration(context, hint: '可选'),
                    style: const TextStyle(fontSize: 13, height: 1.25),
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
