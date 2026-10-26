import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

class PatientClinicalInfoCard extends StatelessWidget {
  final Widget dentalCondition;
  final String? treatmentItems;
  final bool showDivider;
  final bool showEmptyState;

  const PatientClinicalInfoCard({
    Key? key,
    required this.dentalCondition,
    required this.treatmentItems,
    required this.showDivider,
    required this.showEmptyState,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final items = treatmentItems;
    final hasTreatmentItems = items != null && items.isNotEmpty;
    final tokens = context.tokens;

    final chips = hasTreatmentItems
        ? items
            .split(RegExp(r'[,，;；、\s]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    return Column(
      children: [
        ThemedDialogSection(
          icon: Icons.medical_services_outlined,
          title: '诊疗信息 · 牙齿状况',
          hint: '十字牙位只读',
          child: dentalCondition,
        ),
        if (hasTreatmentItems || showEmptyState) ...[
          const SizedBox(height: 12),
          ThemedDialogSection(
            icon: Icons.healing_outlined,
            iconColor: tokens.error,
            title: '治疗项目',
            child: showEmptyState && !hasTreatmentItems
                ? const PatientClinicalInfoEmptyState()
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final chip in (chips.isEmpty && hasTreatmentItems
                          ? [items]
                          : chips))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.error.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: tokens.error.withValues(alpha: 0.18),
                            ),
                          ),
                          child: Text(
                            chip,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color.lerp(
                                tokens.error,
                                const Color(0xFFC4475C),
                                0.2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

class PatientClinicalInfoEmptyState extends StatelessWidget {
  const PatientClinicalInfoEmptyState({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border, style: BorderStyle.solid),
      ),
      child: Column(
        children: [
          Icon(
            Icons.medical_information_outlined,
            size: 36,
            color: tokens.textMuted.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 10),
          Text(
            '暂无诊疗信息',
            style: TextStyle(
              color: tokens.textMuted,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
