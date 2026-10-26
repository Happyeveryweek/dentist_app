import 'package:flutter/material.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 表单顶栏：复用 ThemedDialogHeader。
class PatientFormHeader extends StatelessWidget {
  final bool isEditingExistingPatient;
  final bool isNewPatient;
  final String? editingPatientName;
  final VoidCallback onClose;

  const PatientFormHeader({
    Key? key,
    required this.isEditingExistingPatient,
    required this.isNewPatient,
    required this.editingPatientName,
    required this.onClose,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final editing = isEditingExistingPatient || !isNewPatient;
    final name = editingPatientName;
    return ThemedDialogHeader(
      icon: editing ? Icons.edit_rounded : Icons.person_add_alt_1_rounded,
      title: isEditingExistingPatient && name != null && name.isNotEmpty
          ? '编辑患者 · $name'
          : (isNewPatient ? '添加患者' : '编辑患者'),
      subtitle: isNewPatient ? '创建档案并录入首诊牙齿状况' : '更新档案 / 牙齿状况 / 下次预约',
      badge: isNewPatient ? '新建' : '编辑',
      onClose: onClose,
    );
  }
}

/// Hero 身份条：头像字 + 标题说明 + 病历号芯片。
class PatientFormHeroBanner extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? medicalRecordLabel;
  final String? avatarGlyph;

  const PatientFormHeroBanner({
    Key? key,
    required this.title,
    required this.subtitle,
    this.medicalRecordLabel,
    this.avatarGlyph,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final glyph = (avatarGlyph != null && avatarGlyph!.isNotEmpty)
        ? String.fromCharCodes(avatarGlyph!.runes.take(1))
        : '新';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.10),
            tokens.cardBackground,
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
              boxShadow: [
                BoxShadow(
                  color: tokens.primaryAccent.withValues(alpha: 0.28),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              glyph,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (medicalRecordLabel != null && medicalRecordLabel!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: tokens.primaryAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: tokens.primaryAccent.withValues(alpha: 0.22),
                ),
              ),
              child: Text(
                medicalRecordLabel!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.primaryAccent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PatientFormPermissionNotice extends StatelessWidget {
  const PatientFormPermissionNotice({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.warning.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: tokens.warning, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '您正在编辑其他医生的患者，只能修改牙齿状况部分，其他信息为只读状态',
              style: TextStyle(
                color:
                    Color.lerp(tokens.warning, const Color(0xFF8A6420), 0.35),
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PatientFormActions extends StatelessWidget {
  final bool isLoading;
  final bool isEditMode;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  const PatientFormActions({
    Key? key,
    required this.isLoading,
    required this.isEditMode,
    required this.onCancel,
    required this.onSave,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ThemedDialogFooter(
      onCancel: isLoading ? null : onCancel,
      cancelEnabled: !isLoading,
      primaryLabel: isLoading
          ? (isEditMode ? '更新中...' : '保存中...')
          : (isEditMode ? '更新' : '保存'),
      primaryEnabled: !isLoading,
      onPrimary: isLoading ? null : onSave,
    );
  }
}
