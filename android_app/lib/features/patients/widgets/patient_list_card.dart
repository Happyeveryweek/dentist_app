import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/utils/permission_utils.dart';
import 'package:dentist_app/widgets/list_card_icon_action.dart';

/// 密集患者行：头像 + 姓名#病历号 + 性别·年龄·手机 + 常驻编辑/删除图标。
class PatientListCard extends StatelessWidget {
  final Patient patient;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const PatientListCard({
    super.key,
    required this.patient,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final displayPhone = _getDisplayPhone(patient.phone);
    final genderColor = _getGenderColor(patient.gender);
    final recordNo = patient.medicalRecordNumber?.toString() ?? '未分配';

    return Material(
      color: AppTheme.cardBackground,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: genderColor.withValues(alpha: 0.15),
                  child: Text(
                    patient.name.isNotEmpty
                        ? patient.name.characters.first
                        : '?',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: genderColor,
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
                              patient.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '#$recordNo',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.lightText,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${patient.gender} · ${patient.age}岁 · $displayPhone',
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
                ListCardIconAction.edit(
                  onPressed: () async {
                    final ok = await PermissionUtils.canEditDoctor(
                      context,
                      patient.doctor,
                    );
                    if (!context.mounted) return;
                    if (!ok) {
                      PermissionUtils.showPermissionDeniedMessage(
                        context,
                        customMessage: '您只能编辑自己负责的患者',
                      );
                      return;
                    }
                    onEdit();
                  },
                ),
                const SizedBox(width: 6),
                ListCardIconAction.delete(
                  onPressed: () async {
                    final ok = await PermissionUtils.canDeleteDoctor(
                      context,
                      patient.doctor,
                    );
                    if (!context.mounted) return;
                    if (!ok) {
                      PermissionUtils.showPermissionDeniedMessage(
                        context,
                        customMessage: '您只能删除自己负责的患者',
                      );
                      return;
                    }
                    onDelete();
                  },
                ),
                const SizedBox(width: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _getGenderColor(String gender) {
    if (gender == '男') return AppTheme.infoColor;
    if (gender == '女') return AppTheme.accentColor;
    return AppTheme.secondaryText;
  }

  String _getDisplayPhone(String? phone) {
    if (phone == null || phone.isEmpty) {
      return '未设置';
    }
    try {
      if (phone.startsWith('[') && phone.endsWith(']')) {
        final parsed = jsonDecode(phone);
        if (parsed is List && parsed.isNotEmpty) {
          return parsed[0].toString();
        }
      }
      return phone;
    } catch (_) {
      return phone;
    }
  }
}
