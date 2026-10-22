import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'dart:convert';
import 'package:dentist_app/features/appointments/services/latest_patient_teeth.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_teeth_crosses.dart';
import 'package:dentist_app/theme/app_theme.dart';

class TreatmentInfoDisplay extends StatelessWidget {
  final String treatmentTypeJson;

  const TreatmentInfoDisplay({super.key, required this.treatmentTypeJson});

  @override
  Widget build(BuildContext context) {
    final treatmentData = _decodeTreatmentData(treatmentTypeJson);
    final treatments = treatmentData?['treatments'];
    final teeth = appointmentTeethForDisplay(treatmentTypeJson);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(
              CupertinoIcons.bandage,
              size: 18,
              color: AppTheme.secondaryTextColor,
            ),
            SizedBox(width: 8),
            Text(
              '治疗信息:',
              style: TextStyle(
                color: AppTheme.secondaryTextColor,
                fontSize: 14,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          margin: const EdgeInsets.only(left: 26),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.blue.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue.withValues(alpha: 0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '牙位情况:',
                    style: TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: '从医生视角看患者：显示的是患者的实际牙位（右上、左上、右下、左下）',
                    child: Icon(
                      Icons.info_outline,
                      size: 14,
                      color: Colors.blue[700],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AppointmentTeethCrosses(teethData: teeth),
            ],
          ),
        ),
        if (treatments is List && treatments.isNotEmpty) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '治疗项目: ',
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                    color: AppTheme.secondaryTextColor,
                  ),
                ),
                Expanded(
                  child: Text(
                    treatments.join('、'),
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppTheme.textColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (treatmentData == null && treatmentTypeJson.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 8),
            child: Text(
              treatmentTypeJson,
              style: const TextStyle(fontSize: 14, color: AppTheme.textColor),
            ),
          ),
      ],
    );
  }

  Map<String, dynamic>? _decodeTreatmentData(String source) {
    if (source.trim().isEmpty) return null;
    try {
      final decoded = json.decode(source);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }
}
