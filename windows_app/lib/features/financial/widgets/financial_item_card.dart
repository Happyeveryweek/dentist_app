import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient.dart';
import '../../../models/financial_record.dart';
import '../../../models/financial_item.dart';
import '../../../widgets/data_list/data_list.dart';
import '../helpers/financial_payment_method_helper.dart';
import 'financial_card.dart';

/// 按收费记录模式的列定义（与 [FinancialItemCard] 的单元格一一对应）。
const List<DataListColumn> financialItemColumns = [
  DataListColumn('病历号', width: 80),
  DataListColumn('患者', flex: 2),
  DataListColumn('收费日期', flex: 2),
  DataListColumn('最近就诊', flex: 2, minTableWidth: 1000),
  DataListColumn('收费项目', flex: 3),
  DataListColumn('收费方式', width: 84, minTableWidth: 860),
  DataListColumn('应收', width: 100, alignEnd: true),
  DataListColumn('已收', width: 100, alignEnd: true),
  DataListColumn('加工费', width: 100, alignEnd: true, minTableWidth: 920),
];

/// 财务项目行（按收费记录模式）。
class FinancialItemCard extends StatelessWidget {
  final Patient patient;
  final FinancialRecord record;
  final FinancialItem item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const FinancialItemCard({
    super.key,
    required this.patient,
    required this.record,
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final dateFormat = DateFormat('yyyy-MM-dd');
    final receivable = item.itemPrice * item.quantity;
    return DataListRow(
      onTap: onEdit,
      cells: [
        CellText('${patient.medicalRecordNumber ?? '未设置'}',
            muted: patient.medicalRecordNumber == null, tabular: true),
        CellText(patient.name, bold: true),
        CellText(dateFormat.format(item.chargeDate), tabular: true),
        CellText(dateFormat.format(record.updatedAt),
            muted: true, tabular: true),
        Align(
          alignment: Alignment.centerLeft,
          child: SoftChip(label: item.itemName, color: tokens.success),
        ),
        _buildPaymentMethodCell(),
        CellText(formatFinancialAmount(receivable), tabular: true),
        CellText(formatFinancialAmount(item.totalPrice),
            color: tokens.success, tabular: true),
        CellText(formatFinancialAmount(item.processingFee),
            muted: true, tabular: true),
      ],
      actions: DataListActions(
        onEdit: onEdit,
        onDelete: onDelete,
      ),
    );
  }

  Widget _buildPaymentMethodCell() {
    if (item.paymentMethod == null || item.paymentMethod!.isEmpty) {
      return const CellText('—', muted: true);
    }
    return CellText(
      FinancialPaymentMethodHelper.displayNameOrDefault(item.paymentMethod),
      muted: true,
    );
  }
}
