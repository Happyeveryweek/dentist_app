import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient.dart';
import '../../../widgets/themed_dialog_shell.dart';

class PatientPersonalInfoCard extends StatelessWidget {
  final Patient patient;

  const PatientPersonalInfoCard({
    Key? key,
    required this.patient,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final patientAddress = patient.address;
    final phone = patient.phoneList.isNotEmpty
        ? (patient.phoneList.length > 1
            ? '${patient.mainPhone} (+${patient.phoneList.length - 1})'
            : patient.mainPhone)
        : '无';

    return ThemedDialogSection(
      icon: Icons.person_outline_rounded,
      iconColor: tokens.success,
      title: '个人信息',
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        // Slightly taller tiles so 2-line values (e.g. phone) fit.
        childAspectRatio: 1.55,
        children: [
          _InfoTile(
            icon: Icons.badge_outlined,
            label: '病历号',
            value: patient.medicalRecordNumber?.toString() ?? '无',
          ),
          _InfoTile(
            icon: Icons.medical_services_outlined,
            label: '主治医生',
            value: patient.doctor ?? '无',
          ),
          _InfoTile(
            icon: Icons.phone_outlined,
            label: '联系电话',
            value: phone,
          ),
          _InfoTile(
            icon: Icons.home_outlined,
            label: '住址',
            value: (patientAddress != null && patientAddress.isNotEmpty)
                ? patientAddress
                : '无',
          ),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: tokens.textMuted),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: context.colors.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
