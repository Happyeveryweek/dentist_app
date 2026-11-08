import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 财务详情顶部身份卡（对齐 dialogs_proto/finance_view）。
class FinancialPatientInfoSection extends StatelessWidget {
  final Patient patient;
  final String notes;
  final VoidCallback? onPatientTap;

  const FinancialPatientInfoSection({
    super.key,
    required this.patient,
    required this.notes,
    this.onPatientTap,
  });

  @override
  Widget build(BuildContext context) {
    final noteText =
        notes.trim().isEmpty || notes == '暂无备注' ? '暂无备注' : notes.trim();
    return ThemedPatientIdentityCard(
      name: patient.name,
      onNameTap: onPatientTap,
      medicalRecordNumber: patient.medicalRecordNumber?.toString(),
      firstVisitLabel:
          '初诊 ${DateFormat('yyyy-MM-dd').format(patient.firstVisitDate)}',
      trailing: Text(
        noteText,
        style: TextStyle(
          fontSize: 11.5,
          color: context.tokens.textMuted,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
