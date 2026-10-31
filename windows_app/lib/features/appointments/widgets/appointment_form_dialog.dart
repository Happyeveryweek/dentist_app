import 'package:flutter/material.dart';
import '../../../widgets/themed_dialog_shell.dart';
import 'package:provider/provider.dart';
import '../../../theme/theme_context_extensions.dart';
import 'dart:convert';
import '../../../models/appointment.dart';
import '../../../models/appointment_status.dart';
import '../../../models/patient.dart';
import '../../../providers/appointment_provider.dart';
import '../../../providers/patient_provider.dart';
import './appointment_time_picker.dart' hide CrossPainter;
import '../../../widgets/modern_date_picker.dart';
import './teeth_condition_widget.dart';
import './appointment_treatment_section.dart';
import './appointment_patient_selection_section.dart';
import './appointment_date_time_section.dart';
import './appointment_cost_status_section.dart';
import './appointment_notes_section.dart';
import '../../../widgets/patient_selection_dialog.dart';
import '../../../utils/log_manager.dart';
import '../../../services/data_sync/sync_protocol.dart';
import '../services/latest_patient_teeth.dart';
import 'appointment_treatment_utils.dart';

class AppointmentFormDialog extends StatefulWidget {
  final DateTime initialDate;
  final Appointment? appointment;
  final Patient? preselectedPatient;
  final Future<void> Function(Appointment)? onSave;

  const AppointmentFormDialog({
    Key? key,
    required this.initialDate,
    this.appointment,
    this.preselectedPatient,
    this.onSave,
  }) : super(key: key);

  @override
  State<AppointmentFormDialog> createState() => _AppointmentFormDialogState();
}

class _AppointmentFormDialogState extends State<AppointmentFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late DateTime _date;
  late TimeOfDay _time;
  late DateTime _defaultDate;
  late TimeOfDay _defaultTime;
  String _status = AppointmentStatus.scheduled.storageValue;
  late String _initialTreatmentData;
  late String _initialStatus;
  Patient? _selectedPatient;
  final TextEditingController _treatmentTypeController =
      TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _costController = TextEditingController();
  final TextEditingController _patientSearchController =
      TextEditingController();
  List<Patient> _patients = [];
  bool _isLoadingPatients = true;
  bool _isSaving = false;
  String? _saveError;

  // 牙齿情况数据。版本号只在按患者重新加载时递增，避免输入时重建输入框。
  List<Map<String, String>> _teethData = blankAppointmentTeethData();
  int _teethDataVersion = 0;

  // 治疗项目
  List<String> _selectedTreatments = [];
  List<String> _treatmentSuggestions = [];

  @override
  void initState() {
    super.initState();

    final existingAppointment = widget.appointment;
    if (existingAppointment != null) {
      final appointmentDate = existingAppointment.appointmentDate;
      _date = DateTime(
          appointmentDate.year, appointmentDate.month, appointmentDate.day);
      _time =
          TimeOfDay(hour: appointmentDate.hour, minute: appointmentDate.minute);
      _status =
          AppointmentStatus.normalizeStorageValue(existingAppointment.status);

      // 解析 treatment_type 字段
      final treatmentType = existingAppointment.treatmentType;
      if (treatmentType != null) {
        _parseTreatmentTypeData(treatmentType);
      }

      _notesController.text = existingAppointment.notes ?? '';
      _costController.text = existingAppointment.cost?.toString() ?? '';
      _selectedPatient =
          existingAppointment.patient ?? widget.preselectedPatient;
    } else {
      _date = widget.initialDate;
      _time = TimeOfDay.now();
      if (_time.minute > 30) {
        _time = TimeOfDay(hour: (_time.hour + 1) % 24, minute: 0);
      } else if (_time.minute > 0) {
        _time = TimeOfDay(hour: _time.hour, minute: 30);
      }
    }

    _defaultDate = _date;
    _defaultTime = _time;
    _initialTreatmentData = _buildTreatmentTypeData();
    _initialStatus = _status;

    // 如果有预选患者，直接设置
    if (widget.preselectedPatient != null) {
      _selectedPatient = widget.preselectedPatient;
    }

    _loadPatients();
    _loadTreatmentSuggestions();
  }

  // 解析 treatment_type 字段中的数据
  void _parseTreatmentTypeData(String treatmentTypeStr) {
    try {
      // 尝试解析为JSON
      final decoded = json.decode(treatmentTypeStr);
      if (decoded is! Map<String, dynamic>) {
        _selectedTreatments = extractAppointmentTreatments(treatmentTypeStr);
        _updateTreatmentTypeController();
        return;
      }
      final data = decoded;

      // 提取牙齿情况数据
      if (data.containsKey('teethData')) {
        var teethJsonData = data['teethData'];
        _teethData = normalizeAppointmentTeethData(
          List<Map<String, String>>.from(
            teethJsonData.map((item) => Map<String, String>.from(item)),
          ),
        );
      }

      // 提取治疗项目数据
      _selectedTreatments = extractAppointmentTreatmentsFromMap(data);
      _updateTreatmentTypeController();
    } catch (e) {
      // 如果解析失败，可能是旧数据格式，直接设为治疗项目
      LogManager.e('AppointmentFormDialog', '解析treatment_type失败', error: e);
      _selectedTreatments = extractAppointmentTreatments(treatmentTypeStr);
      _updateTreatmentTypeController();
    }
  }

  // 更新治疗项目控制器
  void _updateTreatmentTypeController() {
    _treatmentTypeController.clear();
  }

  // 准备 treatment_type 数据，将牙齿情况和治疗项目合并为一个 JSON 字符串
  String _buildTreatmentTypeData() {
    Map<String, dynamic> data = {
      'teethData': _teethData,
      'treatments': _selectedTreatments,
    };
    return json.encode(data);
  }

  Future<void> _loadTreatmentSuggestions() async {
    try {
      final appointmentProvider = Provider.of<AppointmentProvider>(
        context,
        listen: false,
      );
      final appointments = await appointmentProvider.getAllAppointments();
      final suggestions = <String>{};

      for (final appointment in appointments) {
        for (final item
            in extractAppointmentTreatments(appointment.treatmentType)) {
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
      LogManager.e('AppointmentFormDialog', '加载治疗项目下拉数据失败', error: e);
      if (!mounted) {
        return;
      }
      setState(() {
        _treatmentSuggestions = [];
      });
    }
  }

  void _ensurePendingTreatmentInputIncluded() {
    final pending = _treatmentTypeController.text.trim();
    if (pending.isEmpty) {
      return;
    }

    _selectedTreatments = normalizeAppointmentTreatments([
      ..._selectedTreatments,
      pending,
    ]);
    _treatmentTypeController.clear();
  }

  @override
  void dispose() {
    _treatmentTypeController.dispose();
    _notesController.dispose();
    _costController.dispose();
    _patientSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadPatients() async {
    setState(() => _isLoadingPatients = true);

    try {
      final appointmentProvider =
          Provider.of<AppointmentProvider>(context, listen: false);
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);
      final patientsDataSourceType = appointmentProvider.dataSourceType;
      final patients = await patientProvider.getAllPatientsInDataSource(
        patientsDataSourceType,
      );

      // 按最近更新时间倒序排序
      patients.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      Patient? resolvedSelectedPatient;
      final preselectedPatient = widget.preselectedPatient;
      if (preselectedPatient != null) {
        resolvedSelectedPatient =
            await patientProvider.resolvePatientForDataSource(
          preselectedPatient,
          targetDataSourceType: patientsDataSourceType,
        );
      }

      setState(() {
        _patients = patients;
        _isLoadingPatients = false;
        _selectedPatient = resolvedSelectedPatient;

        final selectedPatient = _selectedPatient;
        if (selectedPatient != null) {
          _patientSearchController.text = selectedPatient.name;
        }

        final existingAppointment = widget.appointment;
        final existingPatientId = existingAppointment?.patientId;
        if (existingPatientId != null) {
          try {
            _selectedPatient = _patients.firstWhere(
              (p) => p.id == existingPatientId,
            );
            // 选中后设置搜索框文本
            final selectedPatient = _selectedPatient;
            if (selectedPatient != null) {
              _patientSearchController.text = selectedPatient.name;
            }
          } catch (e) {
            _selectedPatient = null;
          }
        }

        final patientForTeeth = _selectedPatient;
        if (widget.appointment == null && patientForTeeth != null) {
          _applyLatestPatientTeeth(patientForTeeth);
        }
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _isLoadingPatients = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('加载患者数据失败: $e'),
            backgroundColor: context.tokens.error),
      );
    }
  }

  // 显示治疗项目选择对话框

  // 显示患者搜索对话框

  // 显示添加患者对话框

  // 显示患者表单对话框

  // 选择时间
  Future<void> _selectTime(BuildContext context) async {
    final time = await ModernTimePickerDialog.show(context, initialTime: _time);
    if (time != null && mounted) setState(() => _time = time);
  }

  // 选择日期
  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await ModernDatePickerDialog.show(
      context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (picked != null && picked != _date) {
      setState(() => _date = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saveError = _saveError;
    final isEditing = widget.appointment != null;
    return ThemedDialogShell(
      width: 700,
      header: ThemedDialogHeader(
        icon: isEditing ? Icons.edit_rounded : Icons.add_rounded,
        title: isEditing ? '编辑预约' : '添加预约',
        subtitle: isEditing ? '修改预约信息' : '选择患者、时间与治疗项目',
        badge: isEditing ? '编辑' : '添加',
        closeEnabled: !_isSaving,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppointmentPatientSelectionSection(
                selectedPatient: _selectedPatient,
                hasPreselectedPatient: widget.preselectedPatient != null ||
                    widget.appointment != null,
                isLoadingPatients: _isLoadingPatients,
                onSelectPatient: () => _showPatientSearchDialog(context),
              ),
              const SizedBox(height: 12),
              AppointmentDateTimeSection(
                date: _date,
                time: _time,
                onSelectDate: () => _selectDate(context),
                onSelectTime: () => _selectTime(context),
              ),
              const SizedBox(height: 12),
              TeethConditionWidget(
                key: ValueKey('appointment-teeth-$_teethDataVersion'),
                teethData: _teethData,
                onChanged: (newTeethData) {
                  setState(() {
                    _teethData = newTeethData;
                  });
                },
              ),
              const SizedBox(height: 12),
              TreatmentSectionWidget(
                selectedTreatments: _selectedTreatments,
                treatmentTypeController: _treatmentTypeController,
                suggestions: _treatmentSuggestions,
                onTreatmentsChanged: (treatments) {
                  setState(() {
                    _selectedTreatments =
                        normalizeAppointmentTreatments(treatments);
                  });
                },
              ),
              const SizedBox(height: 12),
              AppointmentCostStatusSection(
                costController: _costController,
                status: _status,
                onStatusChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _status = value;
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              AppointmentNotesSection(
                notesController: _notesController,
              ),
              if (saveError != null) ...[
                const SizedBox(height: 10),
                Text(saveError, style: TextStyle(color: context.tokens.error)),
              ],
            ],
          ),
        ),
      ),
      footer: ThemedDialogFooter(
        cancelEnabled: !_isSaving,
        primaryLabel: _isSaving ? '保存中…' : (isEditing ? '保存修改' : '添加预约'),
        primaryEnabled: !_isSaving,
        onPrimary: _isSaving ? null : () => _submitAppointment(context),
      ),
    );
  }

  Future<void> _submitAppointment(BuildContext context) async {
    final selectedPatient = _selectedPatient;
    if (_formKey.currentState?.validate() != true || selectedPatient == null) {
      return;
    }
    _ensurePendingTreatmentInputIncluded();
    var appointmentDateTime = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _time.hour,
      _time.minute,
    );
    final original = widget.appointment;
    final oldDate = original?.appointmentDate;
    final unchangedTime = oldDate != null &&
        oldDate.year == appointmentDateTime.year &&
        oldDate.month == appointmentDateTime.month &&
        oldDate.day == appointmentDateTime.day &&
        oldDate.hour == appointmentDateTime.hour &&
        oldDate.minute == appointmentDateTime.minute;
    if (unchangedTime) appointmentDateTime = oldDate;
    final treatment = _buildTreatmentTypeData();

    final appointment = Appointment(
      id: widget.appointment?.id,
      syncRevision: widget.appointment?.syncRevision,
      patientId: selectedPatient.id,
      patient: selectedPatient,
      appointmentDate: appointmentDateTime,
      appointmentTime: unchangedTime
          ? original?.appointmentTime
          : '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}:00',
      status: original != null && _status == _initialStatus
          ? original.status
          : _status,
      treatmentType: original != null && treatment == _initialTreatmentData
          ? original.treatmentType
          : treatment,
      notes: original != null && _notesController.text == (original.notes ?? '')
          ? original.notes
          : _notesController.text.isEmpty
              ? null
              : _notesController.text,
      cost: _costController.text.isEmpty
          ? null
          : double.tryParse(_costController.text),
      createdAt: widget.appointment?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final onSave = widget.onSave;
    if (onSave != null) {
      setState(() {
        _isSaving = true;
        _saveError = null;
      });
      try {
        await onSave(appointment);
      } catch (error) {
        if (mounted) {
          setState(() => _saveError = error is SyncProtocolException
              ? error.message
              : '预约保存失败，输入已保留，请重试');
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _isSaving = false);
        }
      }
    }
    if (!context.mounted) return;
    Navigator.of(context).pop(appointment);
  }

  void _showPatientSearchDialog(BuildContext context) async {
    if (_isLoadingPatients) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('正在加载患者数据，请稍候')),
      );
      return;
    }

    if (_patients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂无患者数据')),
      );
      return;
    }

    final Patient? selected = await showDialog<Patient>(
      context: context,
      builder: (context) => PatientSelectionDialog(
        patients: _patients,
        subtitle: '为本次预约选择患者',
        selectedPatientId: _selectedPatient?.id,
      ),
    );

    if (selected != null && mounted) {
      setState(() {
        _selectedPatient = selected;
        _patientSearchController.text = selected.name;
        if (widget.appointment == null) {
          _applyLatestPatientTeeth(selected);
        }
      });
    }
  }

  void _applyLatestPatientTeeth(Patient patient) {
    final dentalCondition = patient.dentalCondition;
    final loaded = latestPatientTeethForAppointment(dentalCondition);
    _teethData = loaded ?? blankAppointmentTeethData();
    _teethDataVersion++;

    final appointmentDateTime =
        appointmentDateTimeFromLatestDentalRecord(dentalCondition);
    if (appointmentDateTime == null) {
      _date = _defaultDate;
      _time = _defaultTime;
      return;
    }
    _date = DateTime(
      appointmentDateTime.year,
      appointmentDateTime.month,
      appointmentDateTime.day,
    );
    _time = TimeOfDay(
      hour: appointmentDateTime.hour,
      minute: appointmentDateTime.minute,
    );
  }
}
