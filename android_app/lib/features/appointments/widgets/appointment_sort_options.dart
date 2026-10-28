import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/management_sort_sheet.dart';

class AppointmentSortOptions {
  AppointmentSortOptions._();

  static const options = [
    ManagementSortOption(
      value: 'time',
      label: '预约时间',
      icon: Icons.event_outlined,
      ascendingDescription: '较早的预约排在前面',
      descendingDescription: '较晚的预约排在前面',
    ),
    ManagementSortOption(
      value: 'status',
      label: '状态',
      icon: Icons.checklist,
      ascendingDescription: '按现有状态顺序正序排列',
      descendingDescription: '按现有状态顺序倒序排列',
    ),
    ManagementSortOption(
      value: 'patient',
      label: '患者姓名',
      icon: Icons.person_outline,
      ascendingDescription: '按姓名正序排列',
      descendingDescription: '按姓名倒序排列',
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
      accent: AppTheme.pageAppointment,
      accentSurface: AppTheme.userSoft,
    );
    if (selection != null && context.mounted) {
      onApply(selection.field, selection.ascending);
    }
  }
}
