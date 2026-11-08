import 'package:flutter/material.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../services/patient_form_validators.dart';
import 'patient_form_fields.dart';

class PatientFormBasicSection extends StatelessWidget {
  final TextEditingController medicalRecordController;
  final TextEditingController nameController;
  final TextEditingController ageController;
  final TextEditingController doctorController;
  final GlobalKey nameFieldKey;
  final bool canEditBasicInfo;
  final String gender;
  final DateTime firstVisitDate;
  final VoidCallback onNameTap;
  final ValueChanged<String> onNameSubmitted;
  final ValueChanged<String?> onGenderChanged;
  final VoidCallback onSelectDate;

  const PatientFormBasicSection({
    Key? key,
    required this.medicalRecordController,
    required this.nameController,
    required this.ageController,
    required this.doctorController,
    required this.nameFieldKey,
    required this.canEditBasicInfo,
    required this.gender,
    required this.firstVisitDate,
    required this.onNameTap,
    required this.onNameSubmitted,
    required this.onGenderChanged,
    required this.onSelectDate,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ThemedDialogSection(
      icon: Icons.person_outline_rounded,
      title: '基本档案',
      hint: canEditBasicInfo ? '姓名/年龄必填' : '只读',
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: KeyedSubtree(
                  key: nameFieldKey,
                  child: PatientFormTextField(
                    controller: nameController,
                    labelText: '姓名',
                    hintText: '输入患者姓名',
                    requiredField: true,
                    enabled: canEditBasicInfo,
                    validator: PatientFormValidators.validateName,
                    onTap: onNameTap,
                    onChanged: (value) {},
                    onFieldSubmitted: onNameSubmitted,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PatientFormTextField(
                  controller: ageController,
                  labelText: '年龄',
                  hintText: '输入年龄',
                  requiredField: true,
                  enabled: canEditBasicInfo,
                  keyboardType: TextInputType.number,
                  validator: PatientFormValidators.validateAge,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PatientFormDropdown(
                  value: gender,
                  labelText: '性别',
                  requiredField: true,
                  enabled: canEditBasicInfo,
                  items: const [
                    CompactDropdownItem(value: '男', child: Text('男')),
                    CompactDropdownItem(value: '女', child: Text('女')),
                  ],
                  onChanged: onGenderChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: PatientFormTextField(
                  controller: doctorController,
                  labelText: '主治医生',
                  hintText: '必填',
                  requiredField: true,
                  enabled: canEditBasicInfo,
                  validator: PatientFormValidators.validateDoctor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PatientFormDateField(
                  labelText: '首诊日期',
                  date: firstVisitDate,
                  enabled: canEditBasicInfo,
                  onTap: onSelectDate,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PatientFormTextField(
                  controller: medicalRecordController,
                  labelText: '病历号',
                  hintText: '自动生成',
                  enabled: false,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PatientFormContactSection extends StatelessWidget {
  final TextEditingController primaryPhoneController;
  final TextEditingController backupPhoneController;
  final TextEditingController idNumberController;
  final TextEditingController addressController;
  final bool hasBackupPhone;
  final bool canEditBasicInfo;
  final VoidCallback onToggleBackupPhone;

  const PatientFormContactSection({
    Key? key,
    required this.primaryPhoneController,
    required this.backupPhoneController,
    required this.idNumberController,
    required this.addressController,
    required this.hasBackupPhone,
    required this.canEditBasicInfo,
    required this.onToggleBackupPhone,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.phone_outlined,
      iconColor: tokens.info,
      title: '联系方式',
      hint: '电话可加备用号',
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 1,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: PatientFormTextField(
                        controller: primaryPhoneController,
                        labelText: '主要电话',
                        hintText: '输入11位手机号码',
                        requiredField: true,
                        enabled: canEditBasicInfo,
                        keyboardType: TextInputType.phone,
                        validator: PatientFormValidators.validatePhone,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 0),
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: Material(
                          color: hasBackupPhone
                              ? tokens.error.withValues(alpha: 0.06)
                              : tokens.cardBackground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: hasBackupPhone
                                  ? tokens.error.withValues(alpha: 0.3)
                                  : tokens.border,
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap:
                                canEditBasicInfo ? onToggleBackupPhone : null,
                            mouseCursor: canEditBasicInfo
                                ? SystemMouseCursors.click
                                : SystemMouseCursors.basic,
                            child: Icon(
                              hasBackupPhone
                                  ? Icons.remove_rounded
                                  : Icons.add_rounded,
                              size: 18,
                              color: canEditBasicInfo
                                  ? (hasBackupPhone
                                      ? tokens.error
                                      : tokens.primaryAccent)
                                  : tokens.disabledText,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (hasBackupPhone) ...[
                const SizedBox(width: 12),
                Expanded(
                  flex: 1,
                  child: PatientFormTextField(
                    controller: backupPhoneController,
                    labelText: '备用电话',
                    hintText: '输入11位手机号码',
                    enabled: canEditBasicInfo,
                    keyboardType: TextInputType.phone,
                    validator: PatientFormValidators.validateOptionalPhone,
                  ),
                ),
              ],
              const SizedBox(width: 12),
              Expanded(
                flex: 1,
                child: PatientFormTextField(
                  controller: idNumberController,
                  labelText: '身份证号',
                  hintText: '选填',
                  enabled: canEditBasicInfo,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PatientFormTextField(
            controller: addressController,
            labelText: '住址',
            hintText: '选填住址信息',
            enabled: canEditBasicInfo,
          ),
        ],
      ),
    );
  }
}

class PatientFormTreatmentSection extends StatelessWidget {
  final TextEditingController treatmentItemsController;
  final bool canEditBasicInfo;

  const PatientFormTreatmentSection({
    Key? key,
    required this.treatmentItemsController,
    required this.canEditBasicInfo,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.healing_outlined,
      iconColor: tokens.error,
      title: '治疗项目',
      hint: '选填',
      child: PatientFormTextField(
        controller: treatmentItemsController,
        labelText: '治疗项目',
        showLabel: false,
        hintText: '填写患者需要的治疗项目',
        enabled: canEditBasicInfo,
        maxLines: 2,
      ),
    );
  }
}

class PatientFormDentalConditionSection extends StatelessWidget {
  final Widget child;
  final Widget? trailing;

  const PatientFormDentalConditionSection({
    Key? key,
    required this.child,
    this.trailing,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.medical_services_outlined,
      iconColor: tokens.success,
      title: '牙齿状况',
      hint: '十字牙位 · 每行 3 组',
      trailing: trailing,
      child: child,
    );
  }
}
