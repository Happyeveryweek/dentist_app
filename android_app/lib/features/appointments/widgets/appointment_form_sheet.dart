import '../../../services/data_sync/replica_form_mixin.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'dart:convert';
import 'dart:collection';
import 'package:dentist_app/providers/appointments_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';
import 'package:dentist_app/features/patients/widgets/patient_selection_dialog.dart';
import 'package:dentist_app/features/appointments/widgets/time_picker_dialog.dart'
    as custom;
import 'package:dentist_app/features/appointments/services/latest_patient_teeth.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_teeth_crosses.dart';
import 'package:dentist_app/features/appointments/widgets/treatment_items_input.dart';
import 'package:dentist_app/utils/toast_util.dart';
import '../../../utils/app_logger.dart';

/// 预约新建/编辑表单（共享骨架，按设计稿 A/B）。
class AppointmentFormSheet extends StatefulWidget {
  final Appointment? appointment;
  final Function(bool isSuccess, String message) onSaved;
  final DateTime? initialDate;

  const AppointmentFormSheet({
    super.key,
    this.appointment,
    required this.onSaved,
    this.initialDate,
  });

  @override
  State<AppointmentFormSheet> createState() => _AppointmentFormSheetState();
}

class _AppointmentFormSheetState extends State<AppointmentFormSheet>
    with ReplicaFormMixin<AppointmentFormSheet> {
  static const Color _accent = AppTheme.pageAppointment;
  static const Color _soft = Color(0xFFE8F0FF);
  static const Color _pageBg = Color(0xFFF3F5F9);
  static const Color _fieldBg = Color(0xFFF6F8FB);
  static const Color _fieldBorder = Color(0xFFE8ECF2);

  final _formKey = GlobalKey<FormState>();

  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = const TimeOfDay(hour: 9, minute: 0);
  late DateTime _defaultDate;
  late TimeOfDay _defaultTime;
  int? _selectedPatientId;
  String _status = 'scheduled';
  String _notes = '';

  List<Map<String, String>> _teethData = blankAppointmentTeethData();
  int _teethDataVersion = 0;

  List<String> _selectedTreatments = [];
  List<String> _treatmentSuggestions = [];

  bool _isLoading = true;
  bool _isSaving = false;
  String _selectedPatientName = '';
  int? _selectedPatientAge;
  String _selectedPatientGender = '';
  int? _selectedPatientRecordNumber;
  final TextEditingController _patientNameController = TextEditingController();
  final TextEditingController _treatmentTypeController =
      TextEditingController();
  final TextEditingController _costController = TextEditingController();
  late String _initialTreatmentData;
  late String _initialStatus;
  final TextEditingController _notesController = TextEditingController();

  final Map<String, String> _statusMapping = {
    '已预约': 'scheduled',
    '已完成': 'completed',
    '已取消': 'cancelled',
    '未到诊': 'no_show',
    'scheduled': 'scheduled',
    'completed': 'completed',
    'cancelled': 'cancelled',
    'no_show': 'no_show',
    'missed': 'no_show',
  };

  /// 写入库时与快捷改状态对齐：英文键（未到诊用 no_show）。
  final Map<String, String> _persistStatusMapping = {
    'scheduled': 'scheduled',
    'completed': 'completed',
    'cancelled': 'cancelled',
    'no_show': 'no_show',
  };

  static const _statusOptions = <(String, String)>[
    ('scheduled', '已预约'),
    ('completed', '已完成'),
    ('cancelled', '已取消'),
    ('no_show', '未到诊'),
  ];

  bool get _isEdit => widget.appointment != null;

  @override
  void initState() {
    super.initState();
    final original = widget.appointment;
    initializeReplicaEdit(
      displayedRows: {
        if (original != null && original.id != null)
          'appointments:${original.id}': original.toMap(),
      },
    );
    _loadTreatmentSuggestions();

    final existingAppointment = widget.appointment;
    if (existingAppointment != null) {
      final appointment = existingAppointment;
      _selectedDate = appointment.appointmentDate;
      _selectedTime = TimeOfDay.fromDateTime(appointment.appointmentDate);
      _selectedPatientId = appointment.patientId;
      _status = _statusMapping[appointment.status] ?? 'scheduled';
      _notes = appointment.notes ?? '';

      final treatmentType = appointment.treatmentType;
      if (treatmentType != null && treatmentType.isNotEmpty) {
        _parseTreatmentTypeData(treatmentType);
      }

      _costController.text = appointment.cost?.toString() ?? '';
      _notesController.text = _notes;

      _loadSelectedPatientName();
    } else {
      _isLoading = false;

      final initialDate = widget.initialDate;
      if (initialDate != null) {
        _selectedDate = initialDate;
        _selectedTime = const TimeOfDay(hour: 9, minute: 0);
      } else {
        final now = DateTime.now();
        final minutes = now.minute;
        final roundedMinutes = (minutes / 30).ceil() * 30;
        _selectedDate = now;
        _selectedTime = TimeOfDay(
          hour: (now.hour + (roundedMinutes >= 60 ? 1 : 0)) % 24,
          minute: roundedMinutes % 60,
        );
      }
    }

    _defaultDate = _selectedDate;
    _defaultTime = _selectedTime;
    _initialTreatmentData = _buildTreatmentTypeData();
    _initialStatus = _status;
  }

  Future<void> _loadTreatmentSuggestions() async {
    try {
      final appointmentsProvider = Provider.of<AppointmentsProvider>(
        context,
        listen: false,
      );
      final appointments = appointmentsProvider.cachedAppointments;
      if (appointments == null || !appointmentsProvider.isCacheValid()) {
        if (!mounted) return;
        setState(() => _treatmentSuggestions = []);
        return;
      }
      final suggestions = <String>{};

      for (final appointment in appointments) {
        for (final item in _extractTreatmentItems(appointment.treatmentType)) {
          suggestions.add(item);
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _treatmentSuggestions = suggestions.toList();
      });
    } catch (e) {
      AppLogger.info('加载治疗项目下拉数据失败: $e');
      if (!mounted) {
        return;
      }
      setState(() {
        _treatmentSuggestions = [];
      });
    }
  }

  Future<void> _loadSelectedPatientName() async {
    final selectedPatientId = _selectedPatientId;
    if (selectedPatientId == null) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final patient = await Provider.of<PatientProvider>(
        context,
        listen: false,
      ).getPatientById(selectedPatientId);
      setState(() {
        if (patient != null) {
          _applyPatientMeta(patient);
        }
        _isLoading = false;
      });
    } catch (e) {
      AppLogger.info('加载当前患者数据错误: $e');
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _applyPatientMeta(Patient patient) {
    _selectedPatientName = patient.name;
    _patientNameController.text = patient.name;
    _selectedPatientAge = patient.age;
    _selectedPatientGender = patient.gender;
    _selectedPatientRecordNumber = patient.medicalRecordNumber;
  }

  void _parseTreatmentTypeData(String treatmentTypeStr) {
    try {
      Map<String, dynamic> data = json.decode(treatmentTypeStr);

      if (data.containsKey('teethData')) {
        var teethJsonData = data['teethData'];
        _teethData = normalizeAppointmentTeethData(
          List<Map<String, String>>.from(
            teethJsonData.map((item) => Map<String, String>.from(item)),
          ),
        );
      }

      if (data.containsKey('treatments')) {
        _selectedTreatments = _normalizeTreatmentItems(
          List<String>.from(data['treatments']),
        );
        _updateTreatmentTypeController();
      }
    } catch (e) {
      AppLogger.info('解析treatment_type失败: $e');
      _selectedTreatments = _extractTreatmentItems(treatmentTypeStr);
    }
  }

  void _updateTreatmentTypeController() {
    _treatmentTypeController.clear();
  }

  List<String> _normalizeTreatmentItems(List<String> items) {
    return LinkedHashSet<String>.from(
      items.map((item) => item.trim()).where((item) => item.isNotEmpty),
    ).toList();
  }

  List<String> _extractTreatmentItems(String? source) {
    if (source == null || source.trim().isEmpty) {
      return [];
    }

    final trimmed = source.trim();

    try {
      final decoded = json.decode(trimmed);
      if (decoded is Map<String, dynamic> && decoded['treatments'] is List) {
        return _normalizeTreatmentItems(
          List<String>.from(decoded['treatments']),
        );
      }
    } catch (_) {}

    return _normalizeTreatmentItems(trimmed.split(RegExp(r'[、,，\n]')));
  }

  void _ensurePendingTreatmentInputIncluded() {
    final pending = _treatmentTypeController.text.trim();
    if (pending.isEmpty) {
      return;
    }

    _selectedTreatments = _normalizeTreatmentItems([
      ..._selectedTreatments,
      pending,
    ]);
    _treatmentTypeController.clear();
  }

  String _buildTreatmentTypeData() {
    Map<String, dynamic> data = {
      'teethData': _teethData,
      'treatments': _selectedTreatments,
    };
    return json.encode(data);
  }

  Future<void> _saveAppointment() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    final costText = _costController.text.trim();
    final cost = costText.isEmpty ? null : double.tryParse(costText);
    if (costText.isNotEmpty && (cost == null || !cost.isFinite)) {
      ToastUtil.showError(context, '请输入有效的预约费用，未填写可留空');
      return;
    }
    if (_selectedPatientId == null) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请选择患者'), duration: Duration(seconds: 2)),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      _ensurePendingTreatmentInputIncluded();

      var appointmentDate = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _selectedTime.hour,
        _selectedTime.minute,
      );
      final original = widget.appointment;
      final oldDate = original?.appointmentDate;
      if (oldDate != null &&
          oldDate.year == appointmentDate.year &&
          oldDate.month == appointmentDate.month &&
          oldDate.day == appointmentDate.day &&
          oldDate.hour == appointmentDate.hour &&
          oldDate.minute == appointmentDate.minute) {
        appointmentDate = oldDate;
      }
      final treatment = _buildTreatmentTypeData();

      final selectedPatientId = _selectedPatientId;
      if (selectedPatientId == null) {
        if (mounted) {
          ToastUtil.showError(context, '请选择患者');
        }
        return;
      }

      final appointment = Appointment(
        id: widget.appointment?.id,
        patientId: selectedPatientId,
        appointmentDate: appointmentDate,
        status:
            original != null && _status == _initialStatus
                ? original.status
                : _persistStatusMapping[_status] ?? _status,
        treatmentType:
            original != null && treatment == _initialTreatmentData
                ? original.treatmentType
                : treatment,
        notes:
            original != null && _notesController.text == (original.notes ?? '')
                ? original.notes
                : _notesController.text.isEmpty
                ? null
                : _notesController.text,
        cost: cost,
        createdAt: widget.appointment?.createdAt,
      );

      final appointmentsProvider = Provider.of<AppointmentsProvider>(
        context,
        listen: false,
      );

      if (widget.appointment == null) {
        await appointmentsProvider.addAppointment(appointment);
      } else {
        await appointmentsProvider.updateAppointment(appointment);
      }

      setState(() {
        _isSaving = false;
      });

      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      widget.onSaved(true, widget.appointment == null ? '预约创建成功' : '预约更新成功');
    } catch (e) {
      setState(() {
        _isSaving = false;
      });

      widget.onSaved(false, '保存失败: $e');
      AppLogger.info('保存预约错误: $e');
    }
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showPickerSheet<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return ModernDatePickerDialog(
          accentColor: AppTheme.pageAppointment,
          initialDate: _selectedDate,
          firstDate: DateTime.now().subtract(const Duration(days: 365)),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          title: '选择预约日期',
        );
      },
    );

    if (mounted && picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  Future<void> _selectTime(BuildContext context) async {
    final newTime = await showPickerSheet<TimeOfDay>(
      context: context,
      builder:
          (context) =>
              custom.CustomTimePickerDialog(initialTime: _selectedTime),
    );

    if (mounted && newTime != null && newTime != _selectedTime) {
      setState(() {
        _selectedTime = newTime;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBg,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(
          _isEdit ? '编辑预约' : '新建预约',
          style: const TextStyle(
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
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSectionCard(
                      icon: Icons.person_outline_rounded,
                      title: '患者信息',
                      hint: _isEdit ? '可更换' : '必选',
                      child: _buildPatientSelection(),
                    ),
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      icon: Icons.access_time_rounded,
                      title: '预约安排',
                      child: Column(
                        children: [
                          _buildDateTimeRow(),
                          const SizedBox(height: 10),
                          _buildStatusSegment(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      icon: Icons.medical_services_outlined,
                      title: '牙位情况',
                      hint: '点格填写',
                      child: AppointmentTeethCrosses(
                        key: ValueKey('appointment-teeth-$_teethDataVersion'),
                        teethData: _teethData,
                        onChanged: (newData) {
                          setState(() {
                            _teethData = newData;
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      icon: Icons.medication_outlined,
                      title: '治疗项目',
                      child: TreatmentItemsInput(
                        controller: _treatmentTypeController,
                        selectedTreatments: _selectedTreatments,
                        suggestions: _treatmentSuggestions,
                        onChanged: (newTreatments) {
                          setState(() {
                            _selectedTreatments = _normalizeTreatmentItems(
                              newTreatments,
                            );
                            _updateTreatmentTypeController();
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      icon: Icons.notes_outlined,
                      title: '备注',
                      hint: '可选',
                      child: _buildNotesSection(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _buildFixedFooter(),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required IconData icon,
    required String title,
    required Widget child,
    String? hint,
  }) {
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
              if (hint != null)
                Text(
                  hint,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildPatientSelection() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
          ),
        ),
      );
    }

    final hasPatient =
        _selectedPatientId != null && _selectedPatientName.isNotEmpty;

    return InkWell(
      onTap: _showPatientSelectionDialog,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: hasPatient ? Colors.white : _fieldBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: hasPatient ? _accent.withValues(alpha: 0.35) : _fieldBorder,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: _soft,
              ),
              alignment: Alignment.center,
              child: Text(
                hasPatient ? _selectedPatientName.characters.first : '+',
                style: TextStyle(
                  fontSize: hasPatient ? 13 : 16,
                  fontWeight: FontWeight.w800,
                  color: _accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child:
                  hasPatient
                      ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _patientTitleLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                              height: 1.2,
                            ),
                          ),
                          if (_patientSubLine.isNotEmpty)
                            Text(
                              _patientSubLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF9CA3AF),
                              ),
                            ),
                        ],
                      )
                      : const Text(
                        '请选择患者',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
            ),
            const Icon(Icons.search_rounded, color: _accent, size: 20),
          ],
        ),
      ),
    );
  }

  String get _patientTitleLine {
    final age = _selectedPatientAge;
    if (age != null) {
      return '$_selectedPatientName · $age岁';
    }
    return _selectedPatientName;
  }

  String get _patientSubLine {
    final parts = <String>[];
    final record = _selectedPatientRecordNumber;
    if (record != null) {
      parts.add('病历号 $record');
    }
    if (_selectedPatientGender.isNotEmpty && _selectedPatientGender != '未知') {
      parts.add(_selectedPatientGender);
    }
    return parts.join(' · ');
  }

  Widget _buildDateTimeRow() {
    return Row(
      children: [
        Expanded(
          child: _buildDateTimeTile(
            label: '日期',
            value: DateFormat('yyyy-MM-dd').format(_selectedDate),
            icon: Icons.calendar_today_rounded,
            onTap: () => _selectDate(context),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildDateTimeTile(
            label: '时间',
            value: _formatTimeOfDay(_selectedTime),
            icon: Icons.access_time_rounded,
            onTap: () => _selectTime(context),
          ),
        ),
      ],
    );
  }

  String _formatTimeOfDay(TimeOfDay t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Widget _buildDateTimeTile({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: _fieldBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _fieldBorder, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 12, color: _accent),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusSegment() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final opt in _statusOptions)
            Expanded(child: _buildStatusSegItem(value: opt.$1, label: opt.$2)),
        ],
      ),
    );
  }

  Widget _buildStatusSegItem({required String value, required String label}) {
    final selected = _status == value;
    Color fg = const Color(0xFF6B7280);
    if (selected) {
      switch (value) {
        case 'completed':
          fg = const Color(0xFF15803D);
          break;
        case 'cancelled':
          fg = const Color(0xFFDC2626);
          break;
        case 'no_show':
          fg = const Color(0xFFEA580C);
          break;
        default:
          fg = _accent;
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        elevation: selected ? 1 : 0,
        shadowColor: fg.withValues(alpha: 0.25),
        child: InkWell(
          onTap: () => setState(() => _status = value),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotesSection() {
    return Container(
      decoration: BoxDecoration(
        color: _fieldBg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _fieldBorder, width: 1.5),
      ),
      child: TextFormField(
        controller: _notesController,
        decoration: const InputDecoration(
          hintText: '输入备注信息…',
          hintStyle: TextStyle(
            color: Color(0xFF6B7280),
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        ),
        maxLines: 3,
        minLines: 3,
        style: const TextStyle(
          fontSize: 13.5,
          color: Color(0xFF111827),
          fontWeight: FontWeight.w500,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _buildFixedFooter() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        14,
        10,
        14,
        12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: const BoxDecoration(
        color: _pageBg,
        border: Border(top: BorderSide(color: Color(0xFFEEF0F4))),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            height: 48,
            child: OutlinedButton(
              onPressed: _isSaving ? null : () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF4B5563),
                side: const BorderSide(color: Color(0xFFE5E7EB), width: 1.5),
                backgroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                '取消',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2563EB), Color(0xFF3B82F6)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _accent.withValues(alpha: 0.32),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _saveAppointment,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white70,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child:
                      _isSaving
                          ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          )
                          : Text(
                            _isEdit ? '保存修改' : '创建预约',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPatientSelectionDialog() async {
    final patientProvider = Provider.of<PatientProvider>(
      context,
      listen: false,
    );

    final selectedPatient = await showDialog<Patient>(
      context: context,
      builder:
          (context) => PatientSelectionDialog(
            patients: const [],
            selectedPatientId: _selectedPatientId,
            onLoadPatients:
                () => patientProvider.getPatientsPage(
                  1,
                  50,
                  sortField: 'updated',
                  ascending: false,
                ),
            onSearchPatients: patientProvider.searchPatients,
          ),
    );

    if (selectedPatient != null && mounted) {
      final selectedId = selectedPatient.id;
      setState(() {
        _selectedPatientId = selectedId;
        _applyPatientMeta(selectedPatient);
      });
      // 分页列表已去掉 dental_condition 大字段；新建预约补牙位时再按 ID 读全量副本行。
      // 编辑时可更换患者，但不自动覆盖已填牙位。
      if (!_isEdit && selectedId != null) {
        try {
          final full = await patientProvider.getPatientById(selectedId);
          if (!mounted) return;
          if (full != null) {
            setState(() {
              _applyPatientMeta(full);
              _applyLatestPatientDentalRecord(full);
            });
          }
        } catch (e) {
          AppLogger.info('加载所选患者牙位失败: $e');
        }
      }
    }
  }

  void _applyLatestPatientDentalRecord(Patient patient) {
    final dentalCondition = patient.dentalCondition;
    final loaded = latestPatientTeethForAppointment(dentalCondition);
    _teethData = normalizeAppointmentTeethData(loaded);
    _teethDataVersion++;

    final appointmentDateTime = appointmentDateTimeFromLatestDentalRecord(
      dentalCondition,
    );
    if (appointmentDateTime == null) {
      _selectedDate = _defaultDate;
      _selectedTime = _defaultTime;
      return;
    }
    _selectedDate = DateTime(
      appointmentDateTime.year,
      appointmentDateTime.month,
      appointmentDateTime.day,
    );
    _selectedTime = TimeOfDay(
      hour: appointmentDateTime.hour,
      minute: appointmentDateTime.minute,
    );
  }

  @override
  void dispose() {
    _patientNameController.dispose();
    _treatmentTypeController.dispose();
    _costController.dispose();
    _notesController.dispose();
    super.dispose();
  }
}
