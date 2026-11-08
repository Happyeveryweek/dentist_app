import 'package:flutter/material.dart';

import 'assistant_visual.dart';
import 'assistant_chrome.dart';
import '../services/patient_phone_rules.dart';

/// 预约只关联已有患者；库中资料只用于核对，不参与预约草稿的写入。
class AppointmentPatientLink extends StatelessWidget {
  const AppointmentPatientLink({
    super.key,
    this.patient,
    this.onSelect,
    this.onView,
    this.recognizedName,
    this.patientId,
  });

  final Map<String, Object?>? patient;
  final VoidCallback? onSelect;
  final VoidCallback? onView;
  final String? recognizedName;
  final int? patientId;

  String? get _nameMismatch {
    final paper = recognizedName?.trim() ?? '';
    final linked = patient?['name']?.toString().trim() ?? '';
    if (paper.isEmpty ||
        linked.isEmpty ||
        paper.replaceAll(RegExp(r'\s+'), '') ==
            linked.replaceAll(RegExp(r'\s+'), '')) {
      return null;
    }
    final storedId = patient?['id'];
    final id = patientId ?? (storedId is int ? storedId : null);
    return '识别姓名“$paper”与关联患者“$linked”不一致。'
        '本次预约将按已关联患者“$linked”（病历号 ${_shown(patient?['medicalRecordNumber'])}${id == null ? '' : '，患者 ID $id'}）录入，'
        '以关联患者为准。${onSelect == null ? '' : '如关联有误，请点击上方更换。'}';
  }

  String _shown(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? '未填写' : text;
  }

  @override
  Widget build(BuildContext context) => Material(
    color: AssistantVisual.blueLight,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: const BorderSide(color: AssistantVisual.previewLine),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onSelect,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        patient == null
                            ? (onSelect == null ? '未关联患者' : '待关联患者 · 点击选择')
                            : (onSelect == null ? '已关联患者（只读）' : '已关联患者 · 点击更换'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AssistantVisual.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (patient == null)
                        const Text(
                          '请按病历号或姓名搜索已有患者',
                          style: TextStyle(
                            fontSize: 13,
                            color: AssistantVisual.ink,
                          ),
                        )
                      else ...[
                        Text(
                          '${_shown(patient?['name'])} · 病历号 ${_shown(patient?['medicalRecordNumber'])}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AssistantVisual.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_shown(patient?['gender'])} · ${_shown(patient?['age'])} 岁 · 电话 ${patientPhoneDisplay(patient?['phone']?.toString())}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AssistantVisual.ink,
                          ),
                        ),
                        Text(
                          '地址 ${_shown(patient?['address'])}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AssistantVisual.ink,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onSelect != null)
                  const Icon(
                    Icons.chevron_right,
                    color: AssistantVisual.primary,
                  ),
              ],
            ),
          ),
        ),
        if (_nameMismatch case final String message)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AssistantNotice(message, tone: AssistantNoticeTone.amber),
          ),
        if (onView != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onView,
              icon: const Icon(Icons.person_outline, size: 18),
              label: const Text('查看患者／历史牙位'),
            ),
          ),
      ],
    ),
  );
}
