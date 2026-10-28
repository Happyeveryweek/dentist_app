import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/management_sort_sheet.dart';

class PatientSortOptions {
  PatientSortOptions._();

  static const options = [
    ManagementSortOption(
      value: 'updated',
      label: '修改时间',
      icon: Icons.update,
      ascendingDescription: '较早修改的患者排在前面',
      descendingDescription: '最近修改的患者排在前面',
    ),
    ManagementSortOption(
      value: 'age',
      label: '年龄',
      icon: Icons.person_outline,
      ascendingDescription: '年龄从小到大',
      descendingDescription: '年龄从大到小',
    ),
    ManagementSortOption(
      value: 'medical_record',
      label: '病历号',
      icon: Icons.badge_outlined,
      ascendingDescription: '病历号从小到大',
      descendingDescription: '病历号从大到小',
    ),
  ];

  static String labelFor(String sort) {
    for (final option in options) {
      if (option.value == sort) return option.label;
    }
    return options.first.label;
  }

  static Future<void> showDialogMenu(
    BuildContext context, {
    required String currentSort,
    required bool ascending,
    required void Function(String field, bool ascending) onApply,
  }) async {
    final selection = await ManagementSortSheet.show(
      context,
      options: options,
      currentSort: currentSort,
      ascending: ascending,
      accent: AppTheme.pagePatient,
      accentSurface: AppTheme.patientSoft,
    );
    if (selection != null && context.mounted) {
      onApply(selection.field, selection.ascending);
    }
  }
}
