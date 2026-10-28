import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/database_models.dart' show Patient;
import '../../../theme/app_theme.dart';

/// Shared presentation for appointment and financial patient selection.
class PatientPickerDialog extends StatelessWidget {
  const PatientPickerDialog({
    super.key,
    required this.description,
    required this.searchController,
    required this.onSearch,
    required this.patients,
    required this.isLoading,
    required this.onRetry,
    this.errorMessage,
    this.selectedPatientId,
    this.accentColor = _PickerStyle.accent,
    this.accentSurface = _PickerStyle.accentSoft,
  });

  final String description;
  final TextEditingController searchController;
  final ValueChanged<String> onSearch;
  final List<Patient> patients;
  final bool isLoading;
  final VoidCallback onRetry;
  final String? errorMessage;
  final int? selectedPatientId;
  final Color accentColor;
  final Color accentSurface;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final height =
        (media.size.height -
                media.viewInsets.bottom -
                media.padding.vertical -
                48)
            .clamp(0.0, 720.0)
            .toDouble();
    final compact = height < 520 || media.textScaler.scale(14) > 19;
    final hasQuery = searchController.text.trim().isNotEmpty;
    return Dialog(
      backgroundColor: _PickerStyle.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    if (!compact) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: accentSurface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.person_search_outlined,
                          color: accentColor,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '选择患者',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryText,
                            ),
                          ),
                          if (!compact) ...[
                            const SizedBox(height: 4),
                            Text(
                              description,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.secondaryText,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭选择患者',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 22,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  controller: searchController,
                  onChanged: onSearch,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppTheme.primaryText,
                  ),
                  decoration: InputDecoration(
                    hintText: '搜索姓名、拼音或首字母',
                    hintStyle: const TextStyle(
                      fontSize: 14,
                      color: AppTheme.secondaryText,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 22,
                      color: accentColor,
                    ),
                    suffixIcon:
                        hasQuery
                            ? IconButton(
                              tooltip: '清空搜索',
                              onPressed: () {
                                searchController.clear();
                                onSearch('');
                              },
                              icon: const Icon(
                                Icons.cancel_rounded,
                                size: 18,
                                color: AppTheme.lightText,
                              ),
                            )
                            : null,
                    filled: true,
                    fillColor: _PickerStyle.field,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 15,
                    ),
                    border: _PickerStyle.searchBorder,
                    enabledBorder: _PickerStyle.searchBorder,
                    focusedBorder: _PickerStyle.searchBorder.copyWith(
                      borderSide: BorderSide(color: accentColor, width: 1.4),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        hasQuery ? '搜索结果' : '患者列表',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                    ),
                    if (!isLoading && errorMessage == null)
                      Text(
                        '${patients.length} 位',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: accentColor,
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: _PickerStyle.border),
              Expanded(child: _body(context, hasQuery)),
              if (!compact) ...[
                const Divider(height: 1, color: _PickerStyle.border),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '点击患者即可选择',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('取消'),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, bool hasQuery) {
    if (isLoading) {
      return _status(
        SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: accentColor,
          ),
        ),
        hasQuery ? '正在搜索患者…' : '正在加载患者…',
      );
    }
    final error = errorMessage;
    if (error != null) {
      return _status(
        const Icon(
          Icons.cloud_off_outlined,
          color: AppTheme.secondaryText,
          size: 36,
        ),
        error,
        action: TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('重试'),
        ),
      );
    }
    if (patients.isEmpty) {
      return _status(
        Icon(
          hasQuery ? Icons.search_off_rounded : Icons.people_outline_rounded,
          color: AppTheme.lightText,
          size: 36,
        ),
        hasQuery ? '未找到匹配的患者' : '暂无患者数据',
        action:
            hasQuery
                ? TextButton(
                  onPressed: () {
                    searchController.clear();
                    onSearch('');
                  },
                  child: const Text('清空搜索'),
                )
                : null,
      );
    }
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: patients.length,
      separatorBuilder:
          (_, _) => const Padding(
            padding: EdgeInsets.only(left: 72, right: 20),
            child: Divider(height: 1, color: _PickerStyle.border),
          ),
      itemBuilder:
          (context, index) => _PatientRow(
            patient: patients[index],
            accentColor: accentColor,
            accentSurface: accentSurface,
            selected:
                selectedPatientId != null &&
                selectedPatientId == patients[index].id,
            onTap: () {
              final patient = patients[index];
              final id = patient.id;
              if (id == null || id == 0) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('无效的患者 ID，无法选择')));
                return;
              }
              Navigator.of(context).pop(patient);
            },
          ),
    );
  }

  Widget _status(Widget icon, String title, {Widget? action}) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: AppTheme.secondaryText),
          ),
          if (action != null) ...[const SizedBox(height: 8), action],
        ],
      ),
    ),
  );
}

class _PatientRow extends StatelessWidget {
  const _PatientRow({
    required this.patient,
    required this.selected,
    required this.onTap,
    required this.accentColor,
    required this.accentSurface,
  });
  final Color accentColor;
  final Color accentSurface;
  final Patient patient;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
    final avatarColor =
        patient.gender == '女' ? _PickerStyle.femaleAccent : _PickerStyle.accent;
    final date = DateFormat('yyyy-MM-dd').format(patient.updatedAt);
    final metadata = [
      if (patient.medicalRecordNumber != null)
        '病历号 ${patient.medicalRecordNumber}',
      if (patient.gender != '未填' && patient.gender.isNotEmpty) patient.gender,
      if (patient.age > 0) '${patient.age} 岁',
    ].join(' · ');
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? accentSurface : _PickerStyle.surface,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: avatarColor.withValues(alpha: 0.08),
                    child: Text(
                      patient.name.isEmpty
                          ? '?'
                          : patient.name.characters.first,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 15,
                        color: avatarColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        patient.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryText,
                        ),
                      ),
                      if (metadata.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          metadata,
                          maxLines: largeText ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                      ],
                      if (largeText) ...[
                        const SizedBox(height: 4),
                        Text(
                          '最近就诊 $date',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!largeText) ...[
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        '最近就诊',
                        style: TextStyle(
                          fontSize: 10,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        date,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(width: 6),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.chevron_right_rounded,
                  color: selected ? accentColor : AppTheme.lightText,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

abstract final class _PickerStyle {
  static const accent = AppTheme.pageAppointment;
  static const femaleAccent = AppTheme.errorColor;
  static const accentSoft = Color(0xFFEDF3FF);
  static const surface = Colors.white;
  static const field = Color(0xFFF5F7FB);
  static const border = Color(0xFFE9EDF3);
  static const searchBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
    borderSide: BorderSide(color: border),
  );
}
