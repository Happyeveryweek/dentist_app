import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'dart:convert';

import '../models/appointment.dart';
import '../models/appointment_status.dart';
import '../models/patient.dart';
import '../providers/appointment_provider.dart';
import '../providers/patient_provider.dart';
import '../features/dashboard/helpers/dashboard_status_helper.dart';
import '../features/appointments/widgets/appointment_form_dialog.dart';
import '../features/appointments/services/latest_patient_teeth.dart';
import '../features/appointments/widgets/teeth_cross_widget.dart';
import '../utils/permission_utils.dart';
import '../widgets/success_toast.dart';
import '../widgets/themed_dialog_shell.dart';
import './patient_detail_screen.dart';
import '../utils/log_manager.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

/// 以对话框打开预约详情（对齐 dialogs_proto/appointment_view）。
Future<void> showAppointmentDetailsDialog({
  required BuildContext context,
  required int appointmentId,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (context) => AppointmentDetailsDialog(
      appointmentId: appointmentId,
    ),
  );
}

/// 兼容旧路由：仍可 push，但内部同样使用对话框视觉。
class AppointmentDetailsScreen extends StatelessWidget {
  final int appointmentId;

  const AppointmentDetailsScreen({
    Key? key,
    required this.appointmentId,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 兼容旧 MaterialPageRoute；视觉同对话框。
    return AppointmentDetailsDialog(appointmentId: appointmentId);
  }
}

class AppointmentDetailsDialog extends StatefulWidget {
  final int appointmentId;

  const AppointmentDetailsDialog({
    Key? key,
    required this.appointmentId,
  }) : super(key: key);

  @override
  State<AppointmentDetailsDialog> createState() =>
      _AppointmentDetailsDialogState();
}

class _AppointmentDetailsDialogState extends State<AppointmentDetailsDialog> {
  Appointment? _appointment;
  Patient? _patient;
  bool _isLoading = true;
  bool _isUpdatingStatus = false;

  /// 芯片仅本地选中；点「更新状态」才写入主库。
  String? _selectedStatus;
  List<Map<String, String>> _teethData = [];

  @override
  void initState() {
    super.initState();
    _loadAppointmentData();
  }

  Future<void> _loadAppointmentData() async {
    setState(() => _isLoading = true);
    try {
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);
      final appointmentProvider =
          Provider.of<AppointmentProvider>(context, listen: false);
      final appointments = await appointmentProvider.getAllAppointments();
      final appointment = appointments.firstWhere(
        (a) => a.id == widget.appointmentId,
        orElse: () => throw Exception('预约不存在'),
      );
      final patientId = appointment.patientId;
      final patient = patientId != null
          ? await patientProvider.getPatient(patientId)
          : null;
      final treatmentType = appointment.treatmentType;
      _teethData = [];
      if (treatmentType != null) {
        _parseTreatmentTypeData(treatmentType);
      }
      if (!mounted) return;
      setState(() {
        _appointment = appointment;
        _patient = patient;
        _selectedStatus = appointment.status;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('加载预约数据失败: $e'),
            backgroundColor: context.tokens.error),
      );
      Navigator.of(context).pop();
    }
  }

  void _parseTreatmentTypeData(String treatmentTypeStr) {
    try {
      final decoded = json.decode(treatmentTypeStr);
      if (decoded is! Map<String, dynamic>) return;
      if (decoded.containsKey('teethData')) {
        final teethJsonData = decoded['teethData'];
        _teethData = List<Map<String, String>>.from(
            teethJsonData.map((item) => Map<String, String>.from(item)));
      }
    } catch (e) {
      LogManager.e('AppointmentDetailsDialog', '解析treatment_type失败', error: e);
    }
  }

  void _applyAppointmentLocally(Appointment appointment) {
    _appointment = appointment;
    _patient = appointment.patient ?? _patient;
    _teethData = [];
    final treatmentType = appointment.treatmentType;
    if (treatmentType != null) {
      _parseTreatmentTypeData(treatmentType);
    }
  }

  void _selectStatusLocally(String newStatus) {
    setState(() => _selectedStatus = newStatus);
  }

  Future<void> _persistSelectedStatus() async {
    final appointment = _appointment;
    final selected = _selectedStatus;
    if (appointment == null || selected == null) return;
    if (selected == appointment.status) {
      AppToastManager.showSuccess(context, message: '状态未变化');
      return;
    }
    if (!PermissionUtils.canEditDoctor(
        context, appointment.patient?.doctor ?? _patient?.doctor)) {
      AppToastManager.showError(context, message: '您只能编辑自己医生患者的预约');
      return;
    }
    final appointmentProvider =
        Provider.of<AppointmentProvider>(context, listen: false);
    setState(() => _isUpdatingStatus = true);
    try {
      // 不改动 updatedAt 以外的字段；写入后从 Provider 取回带新 syncRevision 的行，避免再次冲突。
      final updatedAppointment = appointment.copyWith(status: selected);
      await appointmentProvider.updateAppointment(updatedAppointment);
      final refreshed =
          await appointmentProvider.getAppointmentById(appointment.id!);
      if (!mounted) return;
      setState(() {
        _isUpdatingStatus = false;
        if (refreshed != null) {
          _applyAppointmentLocally(refreshed);
          _selectedStatus = refreshed.status;
        } else {
          _applyAppointmentLocally(updatedAppointment);
          _selectedStatus = selected;
        }
      });
      final statusColor =
          DashboardStatusHelper.getStatusColor(context, selected);
      AppToastManager.showSuccess(
        context,
        message: '预约状态已更新为: ${AppointmentStatus.displayNameOf(selected)}',
        backgroundColor: statusColor,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingStatus = false);
      AppToastManager.showError(context, message: '更新预约状态失败: $e');
    }
  }

  Future<void> _showEditAppointmentDialog() async {
    final appointment = _appointment;
    if (appointment == null) return;
    if (!PermissionUtils.canEditDoctor(
        context, appointment.patient?.doctor ?? _patient?.doctor)) {
      AppToastManager.showError(context, message: '您只能编辑自己医生患者的预约');
      return;
    }
    final result = await showDialog<Appointment>(
      context: context,
      builder: (context) => AppointmentFormDialog(
        initialDate: appointment.appointmentDate,
        appointment: appointment,
        preselectedPatient: _patient,
      ),
    );
    if (result == null || !mounted) return;
    final appointmentProvider =
        Provider.of<AppointmentProvider>(context, listen: false);
    try {
      await appointmentProvider.updateAppointment(result);
      if (!mounted) return;
      setState(() => _applyAppointmentLocally(result));
      AppToastManager.showSuccess(context, message: '预约已更新');
    } catch (e) {
      if (!mounted) return;
      AppToastManager.showError(context, message: '更新预约失败: $e');
    }
  }

  List<String> _extractTreatments() {
    final raw = _appointment?.treatmentType;
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        final list = decoded['treatments'] ?? decoded['treatmentTypes'];
        if (list is List) {
          return list
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      }
    } catch (_) {}
    return raw.contains('、')
        ? raw.split('、').where((e) => e.trim().isNotEmpty).toList()
        : [raw];
  }

  @override
  Widget build(BuildContext context) {
    final appointment = _appointment;
    final patient = _patient;
    final tokens = context.tokens;

    return ThemedDialogShell(
      width: 720,
      header: ThemedDialogHeader(
        icon: Icons.visibility_rounded,
        title: '预约详情',
        subtitle: appointment == null
            ? '加载中…'
            : DateFormat('MM/dd HH:mm').format(appointment.appointmentDate),
        badge: '查看',
      ),
      body: _isLoading || appointment == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeroCard(appointment, patient),
                  const SizedBox(height: 12),
                  ThemedDialogSection(
                    icon: Icons.person_rounded,
                    title: '患者信息',
                    child: patient == null
                        ? Text('暂无患者信息',
                            style: TextStyle(color: tokens.textMuted))
                        : ThemedPatientIdentityCard(
                            name: patient.name,
                            medicalRecordNumber:
                                patient.medicalRecordNumber?.toString(),
                            firstVisitLabel: [
                              '${patient.age}岁',
                              if (patient.gender.isNotEmpty) patient.gender,
                              if (patient.mainPhone.isNotEmpty)
                                patient.mainPhone,
                              if ((patient.address ?? '').isNotEmpty)
                                '地址 ${patient.address}',
                            ].join(' · '),
                            trailing: IconButton(
                              tooltip: '查看患者',
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        PatientDetailScreen(patient: patient),
                                  ),
                                );
                              },
                              icon: Icon(Icons.open_in_new_rounded,
                                  size: 18, color: tokens.primaryAccent),
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  ThemedDialogSection(
                    icon: Icons.medical_services_rounded,
                    iconColor: tokens.secondaryAccent,
                    title: '牙齿情况',
                    child: Row(
                      children: [
                        for (final entry
                            in normalizeAppointmentTeethData(_teethData)
                                .take(appointmentDentalChartCount)
                                .toList()
                                .asMap()
                                .entries) ...[
                          if (entry.key > 0) const SizedBox(width: 12),
                          Expanded(
                            child: TeethCrossWidget(
                              teethData: entry.value,
                              index: entry.key,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ThemedDialogSection(
                    icon: Icons.medical_information_rounded,
                    iconColor: const Color(0xFF5A7BB0),
                    title: '治疗项目',
                    child: _extractTreatments().isEmpty
                        ? Text('暂无治疗项目',
                            style: TextStyle(
                                color: tokens.textMuted, fontSize: 13))
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final t in _extractTreatments())
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                        color: tokens.primaryAccent
                                            .withValues(alpha: 0.28)),
                                  ),
                                  child: Text(
                                    t,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 12),
                  ThemedDialogSection(
                    icon: Icons.update_rounded,
                    iconColor: tokens.warning,
                    title: '更新预约状态',
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: AppointmentStatus.values
                          .map((s) => _buildStatusChip(appointment, s))
                          .toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ThemedDialogSection(
                    icon: Icons.payments_rounded,
                    iconColor: tokens.success,
                    title: '费用估计',
                    child: Container(
                      height: 36,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: tokens.mutedBackground,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Text(
                        appointment.cost == null
                            ? '¥ 0.00'
                            : '¥ ${appointment.cost!.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ),
                  if (appointment.notes != null &&
                      appointment.notes!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ThemedDialogSection(
                      icon: Icons.notes_rounded,
                      title: '备注信息',
                      child: Text(appointment.notes!,
                          style: const TextStyle(fontSize: 13)),
                    ),
                  ],
                ],
              ),
            ),
      footer: ThemedDialogFooter(
        cancelLabel: '关闭',
        onCancel: () => Navigator.of(context).pop(),
        secondaryLabel: '编辑',
        onSecondary: _isLoading ? null : _showEditAppointmentDialog,
        primaryLabel: _isUpdatingStatus ? '更新中…' : '更新状态',
        primaryEnabled: !_isLoading && !_isUpdatingStatus,
        onPrimary: _isUpdatingStatus ? null : _persistSelectedStatus,
      ),
    );
  }

  Widget _buildHeroCard(Appointment appointment, Patient? patient) {
    final tokens = context.tokens;
    final displayStatus = _selectedStatus ?? appointment.status;
    final statusColor =
        DashboardStatusHelper.getStatusColor(context, displayStatus);
    final mr = patient?.medicalRecordNumber?.toString();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: tokens.primaryHeaderGradient,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.calendar_today_outlined,
                color: tokens.cardBackground, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat('yyyy年MM月dd日 · EEEE', 'zh_CN')
                      .format(appointment.appointmentDate),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    '时间 ${DateFormat('HH:mm').format(appointment.appointmentDate)}',
                    if (mr != null && mr.isNotEmpty) '病历号 $mr',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: tokens.textMuted),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: statusColor.withValues(alpha: 0.35)),
            ),
            child: Text(
              AppointmentStatus.displayNameOf(displayStatus),
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(Appointment appointment, AppointmentStatus status) {
    final effective = _selectedStatus ?? appointment.status;
    final isCurrent = AppointmentStatus.tryParse(effective) == status;
    final color = DashboardStatusHelper.getStatusColor(
      context,
      status.storageValue,
    );
    final tokens = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: (_isUpdatingStatus || isCurrent)
            ? null
            : () => _selectStatusLocally(status.storageValue),
        borderRadius: BorderRadius.circular(999),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isCurrent ? color : tokens.cardBackground,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: color.withValues(alpha: isCurrent ? 1 : 0.55),
            ),
          ),
          child: Text(
            status.displayName,
            style: TextStyle(
              color: isCurrent ? tokens.cardBackground : color,
              fontWeight: FontWeight.w600,
              fontSize: 12.5,
            ),
          ),
        ),
      ),
    );
  }
}
