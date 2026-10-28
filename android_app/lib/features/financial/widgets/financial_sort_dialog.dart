import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../../../widgets/management_sort_sheet.dart';

class FinancialSortOptions {
  FinancialSortOptions._();

  static const options = [
    ManagementSortOption(
      value: 'updated_time',
      label: '更新时间',
      icon: Icons.update,
      ascendingDescription: '较早更新的记录排在前面',
      descendingDescription: '最近更新的记录排在前面',
    ),
    ManagementSortOption(
      value: 'collected_amount',
      label: '已收金额',
      icon: Icons.account_balance_wallet_outlined,
      ascendingDescription: '已收金额从低到高',
      descendingDescription: '已收金额从高到低',
    ),
    ManagementSortOption(
      value: 'outstanding_amount',
      label: '欠费金额',
      icon: Icons.receipt_long_outlined,
      ascendingDescription: '欠费金额从低到高',
      descendingDescription: '欠费金额从高到低',
    ),
  ];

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
      accent: AppTheme.financeAccent,
      accentSurface: AppTheme.financeSoft,
    );
    if (selection != null && context.mounted) {
      onApply(selection.field, selection.ascending);
    }
  }
}
