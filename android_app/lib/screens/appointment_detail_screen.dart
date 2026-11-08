import 'dart:convert';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/providers/appointments_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_form_sheet.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_teeth_crosses.dart';
import 'package:dentist_app/features/appointments/services/latest_patient_teeth.dart';
import 'package:dentist_app/features/patients/widgets/patient_phone_display.dart';
import 'package:dentist_app/widgets/list_card_icon_action.dart';
import 'package:dentist_app/utils/toast_util.dart';
import 'package:dentist_app/utils/permission_utils.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/app_logger.dart';

class AppointmentDetailScreen extends StatefulWidget {
  final Appointment appointment;

  const AppointmentDetailScreen({super.key, required this.appointment});

  @override
  State<AppointmentDetailScreen> createState() =>
      _AppointmentDetailScreenState();
}

class _AppointmentDetailScreenState extends State<AppointmentDetailScreen> {
  static const Color _accent = AppTheme.pageAppointment;
  static const Color _soft = Color(0xFFE8F0FF);
  static const Color _pageBg = Color(0xFFF3F5F9);

  Appointment? _appointment;
  Patient? _patient;
  bool _isLoading = true;
  bool _dataUpdated = false;
  late final Future<String?> _appointmentPatientDoctorFuture;

  @override
  void initState() {
    super.initState();
    _appointment = widget.appointment;
    final patientProvider = Provider.of<PatientProvider>(
      context,
      listen: false,
    );
    _patient = patientProvider.getCachedPatientById(
      widget.appointment.patientId,
    );
    _isLoading = _patient == null;
    _appointmentPatientDoctorFuture = _loadPatientAndDoctor();
  }

  Future<void> _loadPatientData() async {
    await _loadPatientAndDoctor();
  }

  Future<String?> _loadPatientAndDoctor() async {
    final appointment = _appointment;
    if (appointment == null) return null;
    final existing = _patient;
    if (existing != null) {
      return existing.doctor;
    }
    if (mounted) {
      setState(() {
        _isLoading = true;
      });
    }
    try {
      final patient = await Provider.of<PatientProvider>(
        context,
        listen: false,
      ).getPatientById(appointment.patientId);
      if (!mounted) return patient?.doctor;
      setState(() {
        _patient = patient;
        _isLoading = false;
      });
      return patient?.doctor;
    } catch (e) {
      AppLogger.info('加载患者数据错误: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final appointment = _appointment;
    if (appointment == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          Navigator.of(context).pop(_dataUpdated ? true : null);
        }
      },
      child: Scaffold(
        backgroundColor: _pageBg,
        appBar: AppBar(
          title: const Text(
            '预约详情',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          centerTitle: true,
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF374151),
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: const Color(0xFFEEF0F4)),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              Navigator.of(context).pop(_dataUpdated ? true : null);
            },
          ),
          actions: [
            FutureBuilder<String?>(
              future: _appointmentPatientDoctorFuture,
              builder: (context, snapshot) {
                final patientDoctor = snapshot.data;
                return Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Row(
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
                        child: ListCardIconAction(
                          icon: Icons.edit_outlined,
                          tooltip: '编辑预约',
                          iconColor: _accent,
                          borderColor: const Color(0xFFC7D7FE),
                          onPressed: _showEditAppointment,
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
                        child: ListCardIconAction(
                          icon: Icons.delete_outline_rounded,
                          tooltip: '删除预约',
                          iconColor: const Color(0xFFDC2626),
                          borderColor: const Color(0xFFFECACA),
                          onPressed: _showDeleteConfirmation,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
        body:
            _isLoading
                ? const Center(child: CircularProgressIndicator(color: _accent))
                : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHero(appointment),
                      const SizedBox(height: 10),
                      _buildTeethAndTreatmentCard(appointment),
                      const SizedBox(height: 10),
                      _buildPatientCard(),
                      const SizedBox(height: 10),
                      FutureBuilder<String?>(
                        future: _appointmentPatientDoctorFuture,
                        builder: (context, snapshot) {
                          return _buildQuickStatusCard(
                            appointment.status,
                            snapshot.data,
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildMetaFooter(appointment),
                    ],
                  ),
                ),
      ),
    );
  }

  Widget _buildHero(Appointment appointment) {
    final date = appointment.appointmentDate;
    final weekday =
        const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][date.weekday - 1];
    final statusLabel = _statusLabel(appointment.status);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2563EB), Color(0xFF3B82F6), Color(0xFF60A5FA)],
          stops: [0.0, 0.55, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: _accent.withValues(alpha: 0.28),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -8,
            bottom: -22,
            child: Icon(
              Icons.calendar_month_rounded,
              size: 88,
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '预约信息',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      statusLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                DateFormat('yyyy年MM月dd日').format(date),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.1,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Text(
                    weekday,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Container(
                      width: 3,
                      height: 3,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                  Text(
                    DateFormat('HH:mm').format(date),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEEF0F4)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF142850).withValues(alpha: 0.055),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildSectionHeader(IconData icon, String title) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: _soft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: _accent),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
      ],
    );
  }

  Widget _buildTeethAndTreatmentCard(Appointment appointment) {
    final treatmentType = appointment.treatmentType ?? '';
    final treatments = _extractTreatments(treatmentType);
    final teeth = appointmentTeethForDisplay(treatmentType);
    final notes = appointment.notes;
    final cost = appointment.cost;

    return _buildCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(Icons.medical_services_outlined, '牙位与治疗'),
          const SizedBox(height: 8),
          AppointmentTeethCrosses(teethData: teeth),
          const SizedBox(height: 10),
          _buildKvRow(
            icon: Icons.medication_outlined,
            iconBlue: true,
            label: '治疗项目',
            child:
                treatments.isEmpty
                    ? const Text(
                      '未填写',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF9CA3AF),
                      ),
                    )
                    : Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in treatments)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _soft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _accent,
                              ),
                            ),
                          ),
                      ],
                    ),
          ),
          if (notes != null && notes.isNotEmpty)
            _buildKvRow(icon: Icons.notes_outlined, label: '备注', value: notes),
          if (cost != null && cost > 0)
            _buildKvRow(
              icon: Icons.payments_outlined,
              label: '费用',
              value: '¥${cost.toStringAsFixed(2)}',
              valueColor: AppTheme.accentColor,
              isLast: true,
            ),
        ],
      ),
    );
  }

  Widget _buildPatientCard() {
    final p = _patient;
    if (p == null) {
      return _buildCard(
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('无法加载患者信息', style: TextStyle(color: Color(0xFF9CA3AF))),
        ),
      );
    }

    final doctor = p.doctor;
    final address = p.address;
    final treatmentItems = p.treatmentItems;
    final record = p.medicalRecordNumber;
    final phones = parsePatientPhoneNumbers(p.phone);
    final primaryPhone = phones.isNotEmpty ? phones.first : '未设置';

    return _buildCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFFDBEAFE), Color(0xFF93C5FD)],
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  p.name.isNotEmpty ? p.name.characters.first : '?',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E40AF),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            p.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDBEAFE),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            p.gender,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      record != null ? '${p.age}岁 · 病历号 $record' : '${p.age}岁',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildKvRow(
            icon: Icons.phone_outlined,
            iconBlue: true,
            label: '联系电话',
            child:
                primaryPhone == '未设置'
                    ? const Text(
                      '未设置',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF9CA3AF),
                      ),
                    )
                    : InkWell(
                      onTap: () => _callPhoneNumber(primaryPhone),
                      child: Text(
                        primaryPhone,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _accent,
                        ),
                      ),
                    ),
          ),
          if (doctor != null && doctor.isNotEmpty)
            _buildKvRow(
              icon: Icons.medical_information_outlined,
              label: '主治医生',
              value: doctor,
            ),
          if (address != null && address.isNotEmpty)
            _buildKvRow(
              icon: Icons.location_on_outlined,
              label: '地址',
              value: address,
              isLast: treatmentItems == null || treatmentItems.isEmpty,
            ),
          if (treatmentItems != null && treatmentItems.isNotEmpty)
            _buildKvRow(
              icon: Icons.healing_outlined,
              label: '患者治疗项目',
              value: treatmentItems,
              isLast: true,
            ),
        ],
      ),
    );
  }

  Widget _buildQuickStatusCard(String currentStatus, String? patientDoctor) {
    final options = <(String, String, Color, Color)>[
      ('scheduled', '已预约', _accent, _soft),
      ('completed', '已完成', const Color(0xFF15803D), const Color(0xFFF0FDF4)),
      ('no_show', '未到诊', const Color(0xFFEA580C), const Color(0xFFFFF7ED)),
      ('cancelled', '已取消', const Color(0xFFDC2626), const Color(0xFFFEF2F2)),
    ];

    return _buildCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(Icons.bolt_outlined, '快捷改状态'),
          const SizedBox(height: 10),
          PermissionWrapper(
            module: 'appointments',
            action: 'edit',
            recordDoctor: patientDoctor,
            onPermissionDenied: () {
              PermissionUtils.showPermissionDeniedMessage(
                context,
                customMessage: '您只能修改自己负责患者的预约',
              );
            },
            child: Row(
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _buildQuickOp(
                      value: options[i].$1,
                      label: options[i].$2,
                      color: options[i].$3,
                      bg: options[i].$4,
                      current: currentStatus,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickOp({
    required String value,
    required String label,
    required Color color,
    required Color bg,
    required String current,
  }) {
    final isCurrent = _statusMatches(current, value);
    return Material(
      color: isCurrent ? bg : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: isCurrent ? null : () => _changeAppointmentStatus(value),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color:
                  isCurrent
                      ? color.withValues(alpha: 0.45)
                      : const Color(0xFFE5E7EB),
              width: 1.5,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isCurrent ? color : const Color(0xFF4B5563),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetaFooter(Appointment appointment) {
    final created = DateFormat(
      'yyyy-MM-dd HH:mm',
    ).format(appointment.createdAt);
    final updated = DateFormat(
      'yyyy-MM-dd HH:mm',
    ).format(appointment.updatedAt);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(
        '创建 $created · 更新 $updated',
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFF9CA3AF),
          height: 1.5,
        ),
      ),
    );
  }

  Widget _buildKvRow({
    required IconData icon,
    required String label,
    String? value,
    Widget? child,
    bool iconBlue = false,
    Color? valueColor,
    bool isLast = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border:
            isLast
                ? null
                : const Border(bottom: BorderSide(color: Color(0xFFF0F2F6))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: iconBlue ? _soft : const Color(0xFFF3F5F9),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              icon,
              size: 14,
              color: iconBlue ? _accent : const Color(0xFF6B7280),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
                const SizedBox(height: 2),
                child ??
                    Text(
                      value ?? '',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: valueColor ?? const Color(0xFF111827),
                        height: 1.35,
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'scheduled':
      case '已预约':
        return '已预约';
      case 'completed':
      case '已完成':
        return '已完成';
      case 'cancelled':
      case '已取消':
        return '已取消';
      case 'missed':
      case 'no_show':
      case '未到诊':
        return '未到诊';
      default:
        return status;
    }
  }

  bool _statusMatches(String current, String value) {
    final mapped = switch (current) {
      '已预约' => 'scheduled',
      '已完成' => 'completed',
      '已取消' => 'cancelled',
      '未到诊' || 'missed' => 'no_show',
      _ => current,
    };
    return mapped == value;
  }

  List<String> _extractTreatments(String source) {
    if (source.trim().isEmpty) return [];
    try {
      final decoded = json.decode(source);
      if (decoded is Map && decoded['treatments'] is List) {
        return List<String>.from(
          decoded['treatments'],
        ).map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
      }
    } catch (_) {}
    return source
        .split(RegExp(r'[、,，\n]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<void> _callPhoneNumber(String phoneNumber) async {
    final trimmed = phoneNumber.trim();
    if (trimmed.isEmpty || trimmed == '未设置') {
      if (mounted) {
        ToastUtil.showInfo(context, '无效的电话号码');
      }
      return;
    }

    final launchUri = Uri(scheme: 'tel', path: trimmed);

    try {
      final launched = await launchUrl(
        launchUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ToastUtil.showInfo(context, '无法打开拨号界面: $trimmed');
      }
    } catch (e) {
      AppLogger.info('拨打电话错误: $e');
      if (mounted) {
        ToastUtil.showInfo(context, '当前环境无法拨号，号码: $trimmed');
      }
    }
  }

  Future<void> _showEditAppointment() async {
    final appointment = _appointment;
    if (appointment == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) => Scaffold(
              resizeToAvoidBottomInset: true,
              body: SafeArea(
                child: AppointmentFormSheet(
                  appointment: appointment,
                  onSaved: (isSuccess, message) {
                    if (isSuccess) {
                      _loadPatientData();
                      ToastUtil.showSuccess(context, message);
                      setState(() {
                        _dataUpdated = true;
                      });
                      Navigator.of(context).pop(true);
                    } else {
                      ToastUtil.showError(context, message);
                      Navigator.of(context).pop(false);
                    }
                  },
                ),
              ),
            ),
      ),
    );
  }

  void _showDeleteConfirmation() {
    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('确认删除'),
            content: const Text('确定要删除此预约吗？此操作无法撤销。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.secondaryText,
                ),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  _deleteAppointment();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.errorColor,
                ),
                child: const Text('确认删除'),
              ),
            ],
          ),
    );
  }

  Future<void> _deleteAppointment() async {
    if (!allowWriteEntry(context)) return;
    final appointment = _appointment;
    if (appointment == null) return;
    if (appointment.id == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法删除：预约ID无效')));
      return;
    }

    final appointmentId = appointment.id;
    if (appointmentId == null) {
      if (mounted) {
        ToastUtil.showError(context, '预约ID无效，无法删除');
      }
      return;
    }
    try {
      final appointmentsProvider = Provider.of<AppointmentsProvider>(
        context,
        listen: false,
      );
      await appointmentsProvider.deleteAppointment(appointmentId);

      if (!mounted) return;
      Navigator.of(context).pop(true);
      ToastUtil.showSuccess(context, '预约已成功删除');
    } catch (e) {
      AppLogger.info('删除预约错误: $e');
      if (!mounted) return;
      ToastUtil.showError(context, '删除预约失败: $e');
    }
  }

  Future<void> _changeAppointmentStatus(String newStatus) async {
    if (!allowWriteEntry(context)) return;
    final appointment = _appointment;
    if (appointment == null) return;
    try {
      final appointmentsProvider = Provider.of<AppointmentsProvider>(
        context,
        listen: false,
      );

      final updatedAppointment = appointment.copyWith(
        status: newStatus,
        updatedAt: DateTime.now(),
      );

      await appointmentsProvider.updateAppointment(updatedAppointment);

      setState(() {
        _appointment = updatedAppointment;
        _dataUpdated = true;
      });

      if (!mounted) return;
      ToastUtil.showSuccess(context, '预约状态已更新');
    } catch (e) {
      AppLogger.info('更新预约状态错误: $e');
      if (!mounted) return;
      ToastUtil.showError(context, '更新预约状态失败: $e');
    }
  }
}
