import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/list_card_icon_action.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/screens/appointment_detail_screen.dart';
import 'package:dentist_app/utils/permission_utils.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_status_info.dart';

/// 密集预约行：头像 + 姓名/时间 + 状态 + 治疗项 + 常驻编辑/删除。
class AppointmentCard extends StatelessWidget {
  final Appointment appointment;
  final Function(String) formatTreatmentType;
  final String? patientGender;
  final Future<String?> Function(Appointment) getAppointmentPatientDoctor;
  final Function(Appointment) onEdit;
  final Function(Appointment) onDelete;
  final VoidCallback onDetailUpdated;

  const AppointmentCard({
    super.key,
    required this.appointment,
    required this.formatTreatmentType,
    required this.patientGender,
    required this.getAppointmentPatientDoctor,
    required this.onEdit,
    required this.onDelete,
    required this.onDetailUpdated,
  });

  @override
  Widget build(BuildContext context) {
    final statusInfo = getStatusInfo(appointment.status);
    final patientName = appointment.patientName ?? '未知患者';
    final avatarColor = _getGenderColor(patientGender);
    final treatment = formatTreatmentType(appointment.treatmentType ?? '');
    final timeText =
        '${DateFormat('yyyy-MM-dd').format(appointment.appointmentDate)} ${DateFormat.Hm().format(appointment.appointmentDate)}';

    return Material(
      color: AppTheme.cardBackground,
      child: InkWell(
        onTap: () async {
          final result = await Navigator.push(
            context,
            CupertinoPageRoute(
              builder:
                  (context) =>
                      AppointmentDetailScreen(appointment: appointment),
            ),
          );
          if (result == true) {
            onDetailUpdated();
          }
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: avatarColor.withValues(alpha: 0.15),
                  child: Text(
                    patientName.isNotEmpty ? patientName.characters.first : '?',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: avatarColor,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              patientName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: statusInfo.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              statusInfo.text,
                              style: TextStyle(
                                color: statusInfo.color,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$timeText · $treatment',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
                FutureBuilder<String?>(
                  future: getAppointmentPatientDoctor(appointment),
                  builder: (context, snapshot) {
                    final patientDoctor = snapshot.data;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PermissionWrapper(
                          module: 'appointments',
                          action: 'edit',
                          recordDoctor: patientDoctor,
                          onPermissionDenied: () {
                            PermissionUtils.showPermissionDeniedMessage(
                              context,
                              customMessage: '您只能编辑自己负责患者的预约',
                            );
                          },
                          child: ListCardIconAction.edit(
                            onPressed: () => onEdit(appointment),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PermissionWrapper(
                          module: 'appointments',
                          action: 'delete',
                          recordDoctor: patientDoctor,
                          onPermissionDenied: () {
                            PermissionUtils.showPermissionDeniedMessage(
                              context,
                              customMessage: '您只能删除自己负责患者的预约',
                            );
                          },
                          child: ListCardIconAction.delete(
                            onPressed: () => onDelete(appointment),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _getGenderColor(String? gender) {
    if (gender == '男') return AppTheme.infoColor;
    if (gender == '女') return AppTheme.accentColor;
    return AppTheme.secondaryText;
  }
}
