import 'package:flutter/material.dart';
import '../../../models/financial_record.dart';
import '../../../models/financial_item.dart';
import '../../../models/patient.dart';
import 'financial_item_card.dart';
import '../../../widgets/data_list/data_list.dart';
import '../../../widgets/pagination_control.dart';
import 'financial_card.dart';

/// 财务记录列表视图
///
/// 包含患者模式和记录模式的列表渲染逻辑
class FinancialRecordsListView extends StatelessWidget {
  final String displayMode;
  final List<Map<String, dynamic>> financialItemsWithDetails;
  final ScrollController horizontalScrollController;
  final int totalRecords;
  final int currentPage;
  final int pageSize;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int>? onPageSizeChanged;
  final List<Map<String, dynamic>> Function() getPagedData;
  final Patient? Function(int) getPatientById;
  final double Function(int) getPatientTotalReceivable;
  final DateTime? Function(int) getPatientLastFinancialUpdateDate;
  final Widget Function(Patient, FinancialRecord, double, DateTime?,
      {double? receivedSum, double? processingSum}) buildFinancialCard;
  final Widget Function(Patient, FinancialRecord, FinancialItem)
      buildFinancialItemCard;

  const FinancialRecordsListView({
    Key? key,
    required this.displayMode,
    required this.financialItemsWithDetails,
    required this.horizontalScrollController,
    required this.totalRecords,
    required this.currentPage,
    required this.pageSize,
    required this.onPageChanged,
    this.onPageSizeChanged,
    required this.getPagedData,
    required this.getPatientById,
    required this.getPatientTotalReceivable,
    required this.getPatientLastFinancialUpdateDate,
    required this.buildFinancialCard,
    required this.buildFinancialItemCard,
  }) : super(key: key);

  Widget _pagination() => PaginationControl(
        currentPage: currentPage,
        pageSize: pageSize,
        totalRecords: totalRecords,
        onPageChanged: onPageChanged,
        onPageSizeChanged: onPageSizeChanged,
      );

  @override
  Widget build(BuildContext context) {
    if (displayMode == 'patient') {
      final pagedData = getPagedData();
      return DataListCard(
        columns: financialPatientColumns,
        itemCount: pagedData.length,
        itemBuilder: (context, index) {
          final data = pagedData[index];
          final patient = data['patient'] as Patient;
          final record = data['record'] as FinancialRecord;
          final totalCost = data['totalCost'] as double? ??
              getPatientTotalReceivable(record.patientId);
          final lastFinancialUpdateDate =
              data['lastFinancialUpdateDate'] as DateTime? ??
                  getPatientLastFinancialUpdateDate(record.patientId);
          return buildFinancialCard(
            patient,
            record,
            totalCost,
            lastFinancialUpdateDate,
            receivedSum: data['receivedSum'] as double?,
            processingSum: data['processingSum'] as double?,
          );
        },
        footer: totalRecords > 0 ? _pagination() : null,
      );
    }

    // 记录模式：统一表格行样式
    return DataListCard(
      columns: financialItemColumns,
      itemCount: financialItemsWithDetails.length,
      itemBuilder: (context, index) {
        final data = financialItemsWithDetails[index];
        final item = data['item'] as FinancialItem;
        final patientId = data['patient_id'] as int;
        final record = FinancialRecord(
          id: item.financialRecordId,
          patientId: patientId,
          totalQuantity: 0,
          notes: data['record_notes'] as String?,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
        );
        final displayPatient = getPatientById(patientId) ??
            Patient.placeholderForFinancialRecord(
              patientId: patientId,
              recordId: record.id,
              createdAt: record.createdAt,
            );
        return buildFinancialItemCard(displayPatient, record, item);
      },
      footer: totalRecords > 0 ? _pagination() : null,
    );
  }
}
