import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient.dart';
import '../../../widgets/themed_dialog_shell.dart';

class AppointmentPatientSelectionSection extends StatelessWidget {
  final Patient? selectedPatient;
  final bool hasPreselectedPatient;
  final bool isLoadingPatients;
  final VoidCallback onSelectPatient;

  const AppointmentPatientSelectionSection({
    Key? key,
    required this.selectedPatient,
    required this.hasPreselectedPatient,
    required this.isLoadingPatients,
    required this.onSelectPatient,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final patient = selectedPatient;
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.person_rounded,
      title: '患者信息',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (patient != null) ...[
            ThemedPatientIdentityCard(
              name: patient.name,
              medicalRecordNumber: patient.medicalRecordNumber?.toString(),
              firstVisitLabel: [
                if (patient.age > 0) '${patient.age}岁',
                if (patient.gender.isNotEmpty) patient.gender,
                if (patient.mainPhone.isNotEmpty) patient.mainPhone,
              ].where((e) => e.isNotEmpty).join(' · '),
              gender: patient.gender.isNotEmpty ? patient.gender : null,
              trailing: hasPreselectedPatient
                  ? null
                  : IconButton(
                      tooltip: '重新选择',
                      onPressed: onSelectPatient,
                      icon: Icon(Icons.swap_horiz_rounded,
                          size: 18, color: tokens.primaryAccent),
                    ),
            ),
          ] else ...[
            Row(
              children: [
                Text(
                  '选择患者',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.colors.onSurface,
                  ),
                ),
                Text(' *',
                    style: TextStyle(color: tokens.error, fontSize: 11.5)),
              ],
            ),
            const SizedBox(height: 5),
            if (isLoadingPatients)
              const SizedBox(
                height: 36,
                child: Center(
                    child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else
              Material(
                color: Colors.transparent,
                child: InkWell(
                  mouseCursor: SystemMouseCursors.click,
                  onTap: onSelectPatient,
                  borderRadius: BorderRadius.circular(10),
                  child: Ink(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: tokens.inputBackground,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search, color: tokens.textMuted, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '搜索姓名 / 病历号…',
                            style: TextStyle(
                              color: tokens.textMuted,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Icon(Icons.expand_more_rounded,
                            color: tokens.textMuted, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
