import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/database_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/management_ui.dart';
import 'patient_phone_display.dart' show parsePatientPhoneNumbers;

/// 患者详情专用，收费状态不以患者的旧 totalCost 字段代替。
class PatientDetailInfoCard extends StatelessWidget {
  const PatientDetailInfoCard({
    super.key,
    required this.patient,
    required this.totalCollected,
    required this.loadingCharges,
    required this.chargeFailed,
    required this.onChargeTap,
    required this.onPhoneCall,
  });

  final Patient patient;
  final double? totalCollected;
  final bool loadingCharges;
  final bool chargeFailed;
  final VoidCallback onChargeTap;
  final ValueChanged<String> onPhoneCall;

  @override
  Widget build(BuildContext context) {
    final phones = parsePatientPhoneNumbers(patient.phone);
    final female = patient.gender == '女';
    final amount = totalCollected;
    return ManagementCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.patientSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  patient.name.isEmpty ? '?' : patient.name.characters.first,
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.pagePatient,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          patient.name,
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryText,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: (female
                                    ? AppTheme.errorColor
                                    : AppTheme.userAccent)
                                .withValues(alpha: .07),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${patient.gender} · ${patient.age} 岁',
                            style: TextStyle(
                              fontSize: 11,
                              color:
                                  female
                                      ? AppTheme.errorColor
                                      : AppTheme.userAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '病历号 ${patient.medicalRecordNumber ?? '未填写'}',
                      style: AppTheme.captionStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Divider(height: 1, color: AppTheme.managementBorder),
          ),
          LayoutBuilder(
            builder: (_, constraints) {
              final columns = [
                _summary(
                  Icons.medical_services_outlined,
                  '主治医生',
                  _value(patient.doctor),
                ),
                _summary(
                  Icons.calendar_today_outlined,
                  '初诊日期',
                  DateFormat('yyyy-MM-dd').format(patient.firstVisitDate),
                ),
              ];
              if (constraints.maxWidth < 260 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    columns[0],
                    const SizedBox(height: 14),
                    columns[1],
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: columns[0]),
                  const SizedBox(width: 12),
                  Expanded(child: columns[1]),
                ],
              );
            },
          ),
          for (var i = 0; i < phones.length; i++)
            InkWell(
              onTap: phones[i] == '未设置' ? null : () => onPhoneCall(phones[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    const Icon(
                      Icons.phone_outlined,
                      size: 18,
                      color: AppTheme.secondaryText,
                    ),
                    const SizedBox(width: 9),
                    Text(
                      i == 0 ? '联系电话' : '备用电话',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            phones[i],
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.pagePatient,
                            ),
                          ),
                          if (phones[i] != '未设置')
                            const Icon(
                              Icons.call_outlined,
                              size: 15,
                              color: AppTheme.pagePatient,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 1, color: AppTheme.managementBorder),
          ManagementInfoRow(
            icon: Icons.location_on_outlined,
            label: '联系地址',
            value: _value(patient.address),
          ),
          const Divider(height: 1, color: AppTheme.managementBorder),
          ManagementInfoRow(
            icon: Icons.badge_outlined,
            label: '身份证号',
            value: _value(patient.identificationNumber),
          ),
          const Divider(height: 1, color: AppTheme.managementBorder),
          const SizedBox(height: 16),
          Material(
            color: AppTheme.patientSoft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: AppTheme.pagePatient.withValues(alpha: .18),
              ),
            ),
            child: InkWell(
              key: const ValueKey('patient-charge-entry'),
              onTap: loadingCharges ? null : onChargeTap,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final summary = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '已收费',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.pagePatient,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          loadingCharges
                              ? '正在读取…'
                              : chargeFailed
                              ? '读取失败'
                              : amount == null
                              ? '待查询'
                              : '¥${amount.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.pagePatient,
                          ),
                        ),
                      ],
                    );
                    final action = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (loadingCharges)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.pagePatient,
                            ),
                          )
                        else
                          Text(
                            chargeFailed
                                ? '点击重试'
                                : amount == 0
                                ? '添加收费'
                                : '查看收费',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.pagePatient,
                            ),
                          ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right,
                          size: 19,
                          color: AppTheme.pagePatient,
                        ),
                      ],
                    );
                    if (MediaQuery.textScalerOf(context).scale(13) > 20) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          summary,
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: action,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: summary),
                        const SizedBox(width: 12),
                        action,
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          if (patient.treatmentItems case final treatment?)
            if (treatment.isNotEmpty) ...[
              const SizedBox(height: 18),
              const ManagementSectionTitle(
                icon: Icons.healing_outlined,
                title: '治疗项目',
                color: AppTheme.pagePatient,
              ),
              const SizedBox(height: 12),
              Text(treatment, style: AppTheme.bodyStyle),
            ],
        ],
      ),
    );
  }

  String _value(String? value) =>
      value == null || value.trim().isEmpty ? '未填写' : value;

  Widget _summary(IconData icon, String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(icon, size: 15, color: AppTheme.secondaryText),
          const SizedBox(width: 5),
          Flexible(child: Text(label, style: AppTheme.captionStyle)),
        ],
      ),
      const SizedBox(height: 7),
      Text(value, style: const TextStyle(fontSize: 13)),
    ],
  );
}
