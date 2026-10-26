import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient.dart';
import '../../../models/financial_record.dart';
import '../../../theme/medical_semantic_colors.dart';
import '../../../widgets/data_list/data_list.dart';

/// 财务列表（按患者显示）列定义：只展示 应收 / 已收 / 欠费 三个金额列。
const List<DataListColumn> financialPatientColumns = [
  DataListColumn('患者', flex: 3),
  DataListColumn('病历号', flex: 2),
  DataListColumn('初诊', flex: 2, minTableWidth: 880),
  DataListColumn('更新', flex: 2, minTableWidth: 980),
  DataListColumn('应收', width: 100, alignEnd: true),
  DataListColumn('已收', width: 100, alignEnd: true),
  DataListColumn('欠费', width: 100, alignEnd: true),
];

String formatFinancialAmount(double value) =>
    '¥${NumberFormat('#,##0.##').format(value)}';

/// 财务行组件（按患者显示）。
///
/// 应收 = [totalCost]（收费项目 单价×数量 合计），已收 = [received]，
/// 欠费 = [debt]（应收 - 已收，>0 时红色加粗）。[fee]（加工费）不再在列表展示。
class FinancialCard extends StatelessWidget {
  final Patient patient;
  final FinancialRecord record;
  final double totalCost;
  final DateTime? lastFinancialUpdateDate;
  final double? receivedSum;
  final double? processingSum;
  final double fee;
  final double received;
  final double debt;
  final VoidCallback onTap;
  final Future<bool?> Function() onEdit;
  final VoidCallback onDelete;

  const FinancialCard({
    super.key,
    required this.patient,
    required this.record,
    required this.totalCost,
    this.lastFinancialUpdateDate,
    this.receivedSum,
    this.processingSum,
    required this.fee,
    required this.received,
    required this.debt,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final updateDate = lastFinancialUpdateDate;
    final hasDebt = debt > 0.005;
    return DataListRow(
      onTap: onTap,
      cells: [
        AvatarNameCell(
          name: patient.name,
          color: patient.gender == '女'
              ? MedicalSemanticColors.femaleGender
              : MedicalSemanticColors.maleGender,
        ),
        CellText(
          patient.medicalRecordNumber?.toString() ?? '未设置',
          tabular: true,
        ),
        CellText(
          DateFormat('yy-MM-dd').format(patient.firstVisitDate),
          muted: true,
          tabular: true,
        ),
        CellText(
          updateDate == null ? '—' : DateFormat('yy-MM-dd').format(updateDate),
          muted: true,
          tabular: true,
        ),
        CellText(formatFinancialAmount(totalCost), tabular: true),
        CellText(
          formatFinancialAmount(received),
          tabular: true,
          color: tokens.success,
        ),
        Text(
          formatFinancialAmount(hasDebt ? debt : 0),
          key: const ValueKey('financial-debt-cell'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: hasDebt ? FontWeight.w700 : FontWeight.w400,
            color: hasDebt ? tokens.error : tokens.disabledText,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
      actions: DataListActions(
        onView: onTap,
        onEdit: () {
          onEdit();
        },
        onDelete: onDelete,
      ),
    );
  }
}
