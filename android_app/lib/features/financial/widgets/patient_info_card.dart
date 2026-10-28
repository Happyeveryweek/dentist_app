import 'package:flutter/material.dart';
import '../../../widgets/app_card.dart';
import '../../../models/database_models.dart';
import '../../../models/financial_record.dart';
import 'finance_ui_style.dart';

/// 患者信息卡片组件（身份 + 备注摘要入口）
class PatientInfoCard extends StatelessWidget {
  final Patient? patient;
  final FinancialRecord record;
  final VoidCallback? onEditNotes;

  const PatientInfoCard({
    super.key,
    required this.patient,
    required this.record,
    this.onEditNotes,
  });

  @override
  Widget build(BuildContext context) {
    final displayName = record.patientName ?? patient?.name ?? '未知患者';
    final firstVisitDate = patient?.firstVisitDate;
    final notes = (record.notes ?? '').trim();
    final mrn = patient?.medicalRecordNumber ?? patient?.id ?? record.patientId;

    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        FinanceUiStyle.accentSoft,
                        FinanceUiStyle.accentBorder,
                      ],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    displayName.isNotEmpty ? displayName.substring(0, 1) : '?',
                    style: const TextStyle(
                      color: FinanceUiStyle.accent,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '病历号 $mrn · 首诊 ${_formatDate(firstVisitDate)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey[600],
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.only(top: 11),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Color(0xFFE8ECF2),
                    style: BorderStyle.solid,
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '备注',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.grey[400],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      notes.isEmpty ? '暂无备注' : notes,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[700],
                        height: 1.4,
                      ),
                    ),
                  ),
                  if (onEditNotes != null)
                    GestureDetector(
                      onTap: onEditNotes,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: FinanceUiStyle.accentSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          '编辑',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: FinanceUiStyle.accent,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '未知';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
}
