import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'dart:convert';
import 'dart:typed_data';
import '../../../models/patient.dart';
import '../../../models/dental_chart.dart';
import '../../../models/appointment.dart';
import '../../../models/appointment_status.dart';
import '../../../providers/appointment_provider.dart';
import '../../../providers/patient_provider.dart';
import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/sync_protocol.dart';
import '../../../services/data_sync/sync_runtime.dart';
import '../../../providers/user_provider.dart';

import '../../../widgets/modern_date_picker.dart';
import '../../appointments/widgets/appointment_time_picker.dart';
import '../../appointments/widgets/appointment_treatment_utils.dart';
import '../models/patient_form_state.dart';
import '../services/patient_default_doctor_resolver.dart';
import 'patient_form_components.dart';
import '../../../utils/permission_utils.dart';
import '../../../utils/log_manager.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../utils/pinyin_util.dart';

// 患者表单对话框组件
class PatientFormDialog extends StatefulWidget {
  final Function(Patient) onSave;
  final Patient? patient;

  const PatientFormDialog({
    Key? key,
    required this.onSave,
    this.patient,
  }) : super(key: key);

  @override
  State<PatientFormDialog> createState() => _PatientFormDialogState();
}

class _PatientFormDialogState extends State<PatientFormDialog> {
  late final PatientFormState _formState = PatientFormState();
  List<String> _appointmentTreatmentSuggestions = [];
  int? _savedPatientId;
  bool _isDefaultDoctorLoading = false;
  PatientProvider? _patientProvider;
  Map<String, Object?>? _initialEditableFields;

  // Overlay 相关（保留在 State 中，与 Flutter Overlay 交互紧密）
  OverlayEntry? _overlayEntry;

  @override
  void initState() {
    super.initState();

    _checkEditPermissions();

    if (widget.patient != null) {
      _loadPatientData();
    } else {
      _initializeDefaultValues();
      _isDefaultDoctorLoading = true;
      _setDefaultDoctor();
    }

    _formState.nameController.addListener(_onNameChanged);
    _loadAppointmentTreatmentSuggestions();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<PatientProvider>();
    final currentId = _savedPatientId ?? widget.patient?.id;
    if (currentId != null) provider.noteOpenForm(currentId);
    if (!identical(_patientProvider, provider)) {
      _patientProvider?.removeListener(_adoptMappedPatientId);
      _patientProvider = provider;
      provider.addListener(_adoptMappedPatientId);
    }
  }

  @override
  void dispose() {
    _patientProvider?.removeListener(_adoptMappedPatientId);
    _formState.nameController.removeListener(_onNameChanged);
    _formState.dispose();
    _hideExistingPatientOverlay();
    super.dispose();
  }

  void _adoptMappedPatientId() {
    final provider = _patientProvider;
    final currentId = _savedPatientId ?? widget.patient?.id;
    if (provider == null || currentId == null || !mounted) return;
    final resolved = provider.resolveDisplayedPatientId(currentId);
    if (resolved == currentId) return;
    setState(() {
      _savedPatientId = resolved;
    });
  }

  void _onNameChanged() {
    if (_formState.nameController.text.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 800), () {
        if (_formState.nameController.text.isNotEmpty && mounted) {
          _checkNameExists();
        }
      });
    }
  }

  Future<void> _initializeDefaultValues() async {
    _addNewDentalChartRow();
    await _getDefaultMedicalRecordNumber();
  }

  Future<void> _setDefaultDoctor() async {
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final currentUser =
          userProvider.currentUser ?? await userProvider.getCurrentUser();

      _formState.doctorController.text =
          PatientDefaultDoctorResolver.resolve(currentUser) ?? '';
    } catch (e) {
      LogManager.e('PatientFormDialog', '通过UserProvider设置默认医生时出错', error: e);
      _formState.doctorController.text = '';
    } finally {
      if (mounted) {
        setState(() => _isDefaultDoctorLoading = false);
      }
    }
  }

  Future<void> _getDefaultMedicalRecordNumber() async {
    try {
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);
      int defaultRecordNumber = 1;

      final session = SyncRuntime.instance.session;
      if (session is PatientSyncSession) {
        for (final row in await session.listPatients()) {
          final mrn = row['medical_record_number'];
          if (mrn is int && mrn >= defaultRecordNumber) {
            defaultRecordNumber = mrn + 1;
          }
        }
      } else if (patientProvider.dataSourceType == 'sqlite') {
        final db = patientProvider.database;
        if (db == null) return;
        final result = await db.query(
          'patients',
          columns: ['medical_record_number'],
          where: 'medical_record_number IS NOT NULL',
          orderBy: 'medical_record_number DESC',
          limit: 1,
        );

        if (result.isNotEmpty) {
          var maxRecordNumber = result.first['medical_record_number'];
          if (maxRecordNumber != null) {
            if (maxRecordNumber is int) {
              defaultRecordNumber = maxRecordNumber + 1;
            } else if (maxRecordNumber is String) {
              defaultRecordNumber = int.tryParse(maxRecordNumber) ?? 1;
              defaultRecordNumber += 1;
            }
          }
        }
      } else {
        final mysqlConnection = patientProvider.mysqlConnection;
        if (mysqlConnection == null) return;
        final results = await mysqlConnection.query(
          'SELECT medical_record_number FROM patients WHERE medical_record_number IS NOT NULL ORDER BY medical_record_number + 0 DESC LIMIT 1',
        );

        if (results.isNotEmpty &&
            results.first['medical_record_number'] != null) {
          var maxRecordNumber = results.first['medical_record_number'];
          if (maxRecordNumber != null) {
            if (maxRecordNumber is int) {
              defaultRecordNumber = maxRecordNumber + 1;
            } else if (maxRecordNumber is String) {
              defaultRecordNumber = int.tryParse(maxRecordNumber) ?? 1;
              defaultRecordNumber += 1;
            }
          }
        }
      }
      if (mounted) {
        setState(() {
          _formState.medicalRecordController.text =
              defaultRecordNumber.toString();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _formState.medicalRecordController.text = '1';
        });
      }
    }
  }

  void _loadPatientData() {
    final patient = widget.patient;
    if (patient != null) {
      _formState.loadFromPatient(patient);

      // 处理电话号码
      try {
        List<String> phones = patient.phoneList;

        if (phones.isNotEmpty) {
          _formState.primaryPhoneController.text = phones[0];

          if (phones.length > 1) {
            _formState.backupPhoneController.text = phones[1];
            _formState.hasBackupPhone = true;
          }
        }
      } catch (e) {
        LogManager.e('PatientFormDialog', '处理电话时出错', error: e);

        final patientPhone = patient.phone;
        if (patientPhone is String) {
          String phoneStr = patientPhone.toString();

          if (phoneStr.startsWith('[') && phoneStr.endsWith(']')) {
            try {
              var phoneJson = jsonDecode(phoneStr);
              if (phoneJson is List && phoneJson.isNotEmpty) {
                _formState.primaryPhoneController.text =
                    phoneJson[0].toString();

                if (phoneJson.length > 1) {
                  _formState.backupPhoneController.text =
                      phoneJson[1].toString();
                  _formState.hasBackupPhone = true;
                }
              }
            } catch (jsonError) {
              RegExp regex = RegExp(r'"([^"]*)"');
              var matches = regex.allMatches(phoneStr);
              List<String> extractedPhones = matches
                  .map((match) => match.group(1))
                  .whereType<String>()
                  .toList();

              if (extractedPhones.isNotEmpty) {
                _formState.primaryPhoneController.text = extractedPhones[0];

                if (extractedPhones.length > 1) {
                  _formState.backupPhoneController.text = extractedPhones[1];
                  _formState.hasBackupPhone = true;
                }
              } else {
                _formState.primaryPhoneController.text = phoneStr;
              }
            }
          } else {
            _formState.primaryPhoneController.text = phoneStr;
          }
        }
      }

      _loadDentalCondition();
      _initialEditableFields = _editableFields();
    }
  }

  void _loadDentalCondition() {
    final patient = widget.patient;
    final dentalCondition = patient?.dentalCondition;
    if (dentalCondition == null || dentalCondition.isEmpty) {
      _addNewDentalChartRow();
      return;
    }

    try {
      _formState.clearDentalChartRows();

      Map<String, dynamic> dentalCharts = patient?.dentalCharts ?? {};

      if (dentalCharts.isEmpty) {
        _addNewDentalChartRow();
        return;
      }

      int rowCount = 0;
      for (String key in dentalCharts.keys) {
        if (key.startsWith('date-')) {
          int index = int.tryParse(key.split('-').last) ?? 0;
          rowCount = rowCount > index ? rowCount : index + 1;
        }
      }

      if (rowCount == 0) {
        _addNewDentalChartRow();
        return;
      }

      List<DentalChartRow> tempRows = [];

      for (int i = 0; i < rowCount; i++) {
        String dateStr = dentalCharts['date-$i'] ??
            DateFormat('yyyy-MM-dd').format(DateTime.now());

        DateTime chartDate;
        try {
          if (dateStr.contains('-')) {
            chartDate = DateFormat('yyyy-MM-dd').parse(dateStr);
          } else if (dateStr.contains('/')) {
            chartDate = DateFormat('yyyy/MM/dd').parse(dateStr);
          } else {
            chartDate = DateTime.parse(dateStr);
          }
        } catch (e) {
          chartDate = DateTime.now();
        }

        String createdByDoctor = dentalCharts['created_by_doctor-$i'] ?? '';

        DentalChartRow row = DentalChartRow(
          index: i,
          date: chartDate,
          createdByDoctor: createdByDoctor,
        );

        row.chart1.topLeftController.text =
            dentalCharts['chart1-top-left-$i'] ?? '';
        row.chart1.topRightController.text =
            dentalCharts['chart1-top-right-$i'] ?? '';
        row.chart1.bottomLeftController.text =
            dentalCharts['chart1-bottom-left-$i'] ?? '';
        row.chart1.bottomRightController.text =
            dentalCharts['chart1-bottom-right-$i'] ?? '';
        row.chart1.noteController.text = dentalCharts['chart1-note-$i'] ?? '';

        row.chart2.topLeftController.text =
            dentalCharts['chart2-top-left-$i'] ?? '';
        row.chart2.topRightController.text =
            dentalCharts['chart2-top-right-$i'] ?? '';
        row.chart2.bottomLeftController.text =
            dentalCharts['chart2-bottom-left-$i'] ?? '';
        row.chart2.bottomRightController.text =
            dentalCharts['chart2-bottom-right-$i'] ?? '';
        row.chart2.noteController.text = dentalCharts['chart2-note-$i'] ?? '';

        row.chart3.topLeftController.text =
            dentalCharts['chart3-top-left-$i'] ?? '';
        row.chart3.topRightController.text =
            dentalCharts['chart3-top-right-$i'] ?? '';
        row.chart3.bottomLeftController.text =
            dentalCharts['chart3-bottom-left-$i'] ?? '';
        row.chart3.bottomRightController.text =
            dentalCharts['chart3-bottom-right-$i'] ?? '';
        row.chart3.noteController.text = dentalCharts['chart3-note-$i'] ?? '';

        tempRows.add(row);
      }

      tempRows.sort((a, b) => b.date.compareTo(a.date));

      setState(() {
        _formState.dentalChartRows.addAll(tempRows);
      });

      if (_formState.dentalChartRows.isEmpty) {
        _addNewDentalChartRow();
      }
    } catch (e) {
      LogManager.e('PatientFormDialog', '加载牙齿状况时出错', error: e);
      _addNewDentalChartRow();
    }
  }

  Future<Patient> _savePatientAndGetId(Patient patient) async {
    try {
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);

      if (patient.id != null) {
        await patientProvider.updatePatient(patient);
        return patient;
      } else {
        final newId = await patientProvider.addPatient(patient);
        return patient.copyWith(id: newId);
      }
    } catch (e) {
      LogManager.e('PatientFormDialog', '保存患者失败', error: e);
      rethrow;
    }
  }

  Future<void> _loadAppointmentTreatmentSuggestions() async {
    try {
      final appointmentProvider =
          Provider.of<AppointmentProvider>(context, listen: false);
      final appointments = await appointmentProvider.getAllAppointments();
      final suggestions = <String>{};
      for (final appointment in appointments) {
        suggestions.addAll(
          extractAppointmentTreatments(appointment.treatmentType),
        );
      }
      if (!mounted) return;
      setState(() => _appointmentTreatmentSuggestions = suggestions.toList());
    } catch (e) {
      LogManager.e('PatientFormDialog', '加载预约内容下拉数据失败', error: e);
    }
  }

  Future<void> _selectAppointmentDate(DentalChartRow row) async {
    final draft = _formState.appointmentDraftFor(row);
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) => ModernDatePickerDialog(
        initialDate: draft.appointmentDateTime,
        firstDate: DateTime.now(),
        lastDate: DateTime(2100),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final current = draft.appointmentDateTime;
      draft.appointmentDateTime = DateTime(
        picked.year,
        picked.month,
        picked.day,
        current.hour,
        current.minute,
      );
    });
  }

  Future<void> _selectAppointmentTime(DentalChartRow row) async {
    final draft = _formState.appointmentDraftFor(row);
    await showDialog<void>(
      context: context,
      builder: (context) => ModernTimePickerDialog(
        initialTime: TimeOfDay.fromDateTime(draft.appointmentDateTime),
        onTimeSelected: (time) {
          setState(() {
            final current = draft.appointmentDateTime;
            draft.appointmentDateTime = DateTime(
              current.year,
              current.month,
              current.day,
              time.hour,
              time.minute,
            );
          });
          Navigator.of(context).pop();
        },
      ),
    );
  }

  List<Map<String, Object?>> _appointmentCommandFields() {
    final fields = <Map<String, Object?>>[];
    for (final row in _formState.dentalChartRows) {
      final draft = _formState.appointmentDraftFor(row);
      if (!draft.enabled) continue;
      final appointmentDateTime = draft.appointmentDateTime;
      fields.add({
        'appointment_date': DateFormat('yyyy-MM-dd HH:mm:ss').format(
          appointmentDateTime,
        ),
        'appointment_time': DateFormat('HH:mm:ss').format(appointmentDateTime),
        'status': AppointmentStatus.scheduled.storageValue,
        'treatment_type': draft.treatmentController.text,
        'created_at': DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
        'updated_at': DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
      });
    }
    return fields;
  }

  Future<void> _createSelectedAppointments(Patient patient) async {
    final patientId = patient.id;
    if (patientId == null) {
      throw StateError('创建预约前未取得患者ID');
    }

    final appointmentProvider =
        Provider.of<AppointmentProvider>(context, listen: false);
    for (final row in _formState.dentalChartRows) {
      final draft = _formState.appointmentDraftFor(row);
      if (!draft.enabled) continue;

      final appointmentDateTime = draft.appointmentDateTime;
      final charts = [row.chart1, row.chart2, row.chart3];
      final selectedTeethData = <Map<String, String>>[];
      for (final chartIndex in [1, 2, 3]) {
        if (!draft.selectedChartIndexes.contains(chartIndex)) continue;
        final chart = charts[chartIndex - 1];
        selectedTeethData.add({
          'topLeft': chart.topLeftController.text,
          'topRight': chart.topRightController.text,
          'bottomLeft': chart.bottomLeftController.text,
          'bottomRight': chart.bottomRightController.text,
        });
      }
      await appointmentProvider.addAppointment(
        Appointment(
          patientId: patientId,
          patient: patient,
          appointmentDate: appointmentDateTime,
          appointmentTime: DateFormat('HH:mm:ss').format(appointmentDateTime),
          status: AppointmentStatus.scheduled.storageValue,
          treatmentType: buildAppointmentTreatmentData(
            [draft.treatmentController.text],
            teethData: selectedTeethData,
          ),
        ),
      );
      draft.enabled = false;
    }
  }

  void _addNewDentalChartRow() {
    setState(() {
      _formState.dentalChartRows.add(DentalChartRow(
        index: _formState.dentalChartRows.length,
        date: DateTime.now(),
        createdByDoctor: _getCurrentDoctorName(),
      ));
      _formState.dentalChartRows.sort((a, b) => b.date.compareTo(a.date));
      for (int i = 0; i < _formState.dentalChartRows.length; i++) {
        _formState.dentalChartRows[i].index = i;
      }
    });
  }

  String _generateDentalConditionJson() {
    Map<String, String> result = {};

    for (int i = 0; i < _formState.dentalChartRows.length; i++) {
      DentalChartRow row = _formState.dentalChartRows[i];

      result['date-$i'] = DateFormat('yyyy-MM-dd').format(row.date);
      result['created_by_doctor-$i'] =
          row.createdByDoctor ?? _getCurrentDoctorName();

      result['chart1-top-left-$i'] = row.chart1.topLeftController.text;
      result['chart1-top-right-$i'] = row.chart1.topRightController.text;
      result['chart1-bottom-left-$i'] = row.chart1.bottomLeftController.text;
      result['chart1-bottom-right-$i'] = row.chart1.bottomRightController.text;
      result['chart1-note-$i'] = row.chart1.noteController.text;

      result['chart2-top-left-$i'] = row.chart2.topLeftController.text;
      result['chart2-top-right-$i'] = row.chart2.topRightController.text;
      result['chart2-bottom-left-$i'] = row.chart2.bottomLeftController.text;
      result['chart2-bottom-right-$i'] = row.chart2.bottomRightController.text;
      result['chart2-note-$i'] = row.chart2.noteController.text;

      result['chart3-top-left-$i'] = row.chart3.topLeftController.text;
      result['chart3-top-right-$i'] = row.chart3.topRightController.text;
      result['chart3-bottom-left-$i'] = row.chart3.bottomLeftController.text;
      result['chart3-bottom-right-$i'] = row.chart3.bottomRightController.text;
      result['chart3-note-$i'] = row.chart3.noteController.text;
    }

    return jsonEncode(result);
  }

  String _getCurrentDoctorName() {
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final currentUser = userProvider.currentUser;

      return PatientDefaultDoctorResolver.resolve(currentUser) ?? '';
    } catch (e) {
      LogManager.e('PatientFormDialog', '获取当前医生姓名失败', error: e);
    }
    return '';
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDialog<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return ModernDatePickerDialog(
          initialDate: _formState.firstVisitDate,
          firstDate: DateTime(2000),
          lastDate: DateTime.now(),
        );
      },
    );

    if (picked != null && picked != _formState.firstVisitDate) {
      setState(() {
        _formState.firstVisitDate = picked;
      });
    }
  }

  Future<void> _selectChartDate(
      BuildContext context, DentalChartRow row) async {
    final DateTime? picked = await showDialog<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return ModernDatePickerDialog(
          initialDate: row.date,
          firstDate: DateTime(2000),
          lastDate: DateTime.now().add(const Duration(days: 365)),
        );
      },
    );

    if (picked != null && picked != row.date) {
      setState(() {
        row.date = picked;
        _formState.dentalChartRows.sort((a, b) => b.date.compareTo(a.date));
        for (int i = 0; i < _formState.dentalChartRows.length; i++) {
          _formState.dentalChartRows[i].index = i;
        }
      });
    }
  }

  void _loadExistingPatientData(Patient patient) {
    setState(() {
      _formState.editingExistingPatient = patient;

      _formState.nameController.text = patient.name;
      _formState.ageController.text = patient.age.toString();
      _formState.primaryPhoneController.text = patient.mainPhone;
      _formState.medicalRecordController.text =
          patient.medicalRecordNumber?.toString() ?? '';
      _formState.addressController.text = patient.address ?? '';
      _formState.idNumberController.text = patient.identificationNumber ?? '';
      _formState.doctorController.text = patient.doctor ?? '';
      _formState.treatmentItemsController.text = patient.treatmentItems ?? '';
      _formState.gender = patient.gender;
      _formState.firstVisitDate = patient.firstVisitDate;

      // 加载备用电话
      if (patient.phone != null) {
        try {
          if (patient.phone is String) {
            try {
              final phoneData = json.decode(patient.phone);
              if (phoneData is Map &&
                  phoneData.containsKey('backup') &&
                  phoneData['backup'].isNotEmpty) {
                _formState.backupPhoneController.text = phoneData['backup'];
                _formState.hasBackupPhone = true;
              } else if (phoneData is List && phoneData.length > 1) {
                _formState.backupPhoneController.text = phoneData[1].toString();
                _formState.hasBackupPhone = true;
              }
            } catch (e) {
              // 不是JSON格式
            }
          }
        } catch (e) {
          LogManager.e('PatientFormDialog', '解析电话数据失败', error: e);
        }
      }

      // 加载牙齿状况数据
      final dentalCondition = patient.dentalCondition;
      if (dentalCondition != null && dentalCondition.isNotEmpty) {
        try {
          _formState.clearDentalChartRows();
          Map<String, dynamic> dentalCharts = patient.dentalCharts;

          if (dentalCharts.isEmpty) {
            _addNewDentalChartRow();
            return;
          }

          int rowCount = 0;
          for (String key in dentalCharts.keys) {
            if (key.startsWith('date-')) {
              int index = int.tryParse(key.split('-').last) ?? 0;
              rowCount = rowCount > index ? rowCount : index + 1;
            }
          }

          if (rowCount == 0) {
            _addNewDentalChartRow();
            return;
          }

          List<DentalChartRow> tempRows = [];

          for (int i = 0; i < rowCount; i++) {
            String dateStr = dentalCharts['date-$i'] ??
                DateFormat('yyyy-MM-dd').format(DateTime.now());

            DateTime chartDate;
            try {
              if (dateStr.contains('-')) {
                chartDate = DateFormat('yyyy-MM-dd').parse(dateStr);
              } else if (dateStr.contains('/')) {
                chartDate = DateFormat('yyyy/MM/dd').parse(dateStr);
              } else {
                chartDate = DateTime.parse(dateStr);
              }
            } catch (e) {
              chartDate = DateTime.now();
            }

            String createdByDoctor = dentalCharts['created_by_doctor-$i'] ?? '';

            DentalChartRow row = DentalChartRow(
              index: i,
              date: chartDate,
              createdByDoctor: createdByDoctor,
            );

            row.chart1.topLeftController.text =
                dentalCharts['chart1-top-left-$i'] ?? '';
            row.chart1.topRightController.text =
                dentalCharts['chart1-top-right-$i'] ?? '';
            row.chart1.bottomLeftController.text =
                dentalCharts['chart1-bottom-left-$i'] ?? '';
            row.chart1.bottomRightController.text =
                dentalCharts['chart1-bottom-right-$i'] ?? '';
            row.chart1.noteController.text =
                dentalCharts['chart1-note-$i'] ?? '';

            row.chart2.topLeftController.text =
                dentalCharts['chart2-top-left-$i'] ?? '';
            row.chart2.topRightController.text =
                dentalCharts['chart2-top-right-$i'] ?? '';
            row.chart2.bottomLeftController.text =
                dentalCharts['chart2-bottom-left-$i'] ?? '';
            row.chart2.bottomRightController.text =
                dentalCharts['chart2-bottom-right-$i'] ?? '';
            row.chart2.noteController.text =
                dentalCharts['chart2-note-$i'] ?? '';

            row.chart3.topLeftController.text =
                dentalCharts['chart3-top-left-$i'] ?? '';
            row.chart3.topRightController.text =
                dentalCharts['chart3-top-right-$i'] ?? '';
            row.chart3.bottomLeftController.text =
                dentalCharts['chart3-bottom-left-$i'] ?? '';
            row.chart3.bottomRightController.text =
                dentalCharts['chart3-bottom-right-$i'] ?? '';
            row.chart3.noteController.text =
                dentalCharts['chart3-note-$i'] ?? '';

            tempRows.add(row);
          }

          tempRows.sort((a, b) => b.date.compareTo(a.date));

          for (int i = 0; i < tempRows.length; i++) {
            tempRows[i].index = i;
          }

          _formState.dentalChartRows.addAll(tempRows);

          if (_formState.dentalChartRows.isEmpty) {
            _addNewDentalChartRow();
          }
        } catch (e) {
          LogManager.e('PatientFormDialog', '解析牙齿状况数据失败', error: e);
          _formState.dentalChartRows = [];
          _addNewDentalChartRow();
        }
      } else {
        _formState.dentalChartRows = [];
        _addNewDentalChartRow();
      }
    });
    _initialEditableFields = _editableFields();
  }

  Map<String, Object?> _editableFields() {
    final phone = _formState.buildPhoneData();
    String? optional(String value) => value.isEmpty ? null : value;
    return {
      'name': _formState.nameController.text,
      'age': int.tryParse(_formState.ageController.text) ?? 0,
      'gender': _formState.gender,
      'phone': phone is List ? jsonEncode(phone) : phone,
      'medical_record_number':
          int.tryParse(_formState.medicalRecordController.text),
      'address': optional(_formState.addressController.text),
      'identification_number': optional(_formState.idNumberController.text),
      'doctor': optional(_formState.doctorController.text.trim()),
      'dental_condition': _generateDentalConditionJson(),
      'treatment_items': optional(_formState.treatmentItemsController.text),
      'first_visit_date':
          DateTimeFormatter.toDbString(_formState.firstVisitDate),
    };
  }

  Map<String, Object?> _changedFields() {
    final initial = _initialEditableFields;
    if (initial == null) {
      throw SyncProtocolException('validation', '缺少独立表单编辑基准，已保留输入');
    }
    final fields = <String, Object?>{
      for (final entry in _editableFields().entries)
        if (entry.value != initial[entry.key]) entry.key: entry.value,
      'updated_at': DateTimeFormatter.toDbString(DateTime.now()),
    };
    final name = fields['name'];
    if (name is String) {
      fields['name_pinyin'] = PinyinUtil.toPinyin(name);
      fields['name_initials'] = PinyinUtil.getInitials(name);
    }
    if (fields.containsKey('address')) {
      final address = fields['address'];
      fields['address_pinyin'] =
          address is String ? PinyinUtil.toPinyin(address) : null;
    }
    return fields;
  }

  void _checkNameExists() async {
    if (_formState.nameController.text.isEmpty) {
      return;
    }

    final patientProvider =
        Provider.of<PatientProvider>(context, listen: false);

    try {
      bool nameExists = await patientProvider.checkPatientNameExists(
          _formState.nameController.text,
          _savedPatientId ?? _formState.excludePatientId ?? widget.patient?.id);

      if (nameExists) {
        List<Patient> patients = await patientProvider
            .searchPatients(_formState.nameController.text);

        if (patients.isNotEmpty) {
          for (var patient in patients) {
            if (patient.name == _formState.nameController.text &&
                patient.id !=
                    (_savedPatientId ??
                        _formState.excludePatientId ??
                        widget.patient?.id)) {
              setState(() {
                _formState.existingPatient = patient;
              });
              _showExistingPatientOverlay();
              return;
            }
          }
        }

        await _tryDirectDatabaseQuery(_formState.nameController.text);
      } else {
        setState(() {
          _formState.existingPatient = null;
          _hideExistingPatientOverlay();
        });
      }
    } catch (e) {
      LogManager.e('PatientFormDialog', '检查姓名时出错', error: e);
    }
  }

  Future<void> _tryDirectDatabaseQuery(String name) async {
    try {
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);

      if (patientProvider.dataSourceType == 'sqlite') {
        final db = patientProvider.database;
        if (db != null) {
          final result = await db.query(
            'patients',
            where: 'name = ?',
            whereArgs: [name],
          );

          if (result.isNotEmpty) {
            final patient = Patient.fromMap(result.first);
            setState(() {
              _formState.existingPatient = patient;
            });
            _showExistingPatientOverlay();
          }
        }
      } else if (patientProvider.dataSourceType == 'mysql') {
        try {
          final mysqlConnection = patientProvider.mysqlConnection;
          if (mysqlConnection == null) return;
          final results = await mysqlConnection.query(
            'SELECT * FROM patients WHERE name = ?',
            [name],
          );

          if (results.isNotEmpty) {
            final mysqlRow = results.first;
            final Map<String, dynamic> patientMap = {};

            for (var field in mysqlRow.fields.keys) {
              var value = mysqlRow[field];
              if (value is Uint8List) {
                try {
                  patientMap[field] = utf8.decode(value, allowMalformed: true);
                } catch (e) {
                  patientMap[field] = '';
                }
              } else if (value is List<int>) {
                try {
                  patientMap[field] = utf8.decode(value, allowMalformed: true);
                } catch (e) {
                  patientMap[field] = '';
                }
              } else {
                patientMap[field] = value;
              }
            }

            final patient = Patient.fromMap(patientMap);
            setState(() {
              _formState.existingPatient = patient;
            });
            _showExistingPatientOverlay();
          }
        } catch (mysqlError) {
          LogManager.e('PatientFormDialog', 'MySQL查询出错');
        }
      }
    } catch (e) {
      LogManager.e('PatientFormDialog', '直接查询数据库时出错', error: e);
    }
  }

  void _showExistingPatientOverlay() {
    if (_formState.existingPatient == null) {
      return;
    }

    _hideExistingPatientOverlay();

    final overlay = Overlay.of(context);
    final existingPatient = _formState.existingPatient;
    if (existingPatient == null) return;

    _overlayEntry = ExistingPatientOverlayBuilder.buildOverlayEntry(
      existingPatient: existingPatient,
      nameFieldKey: _formState.nameFieldKey,
      context: context,
      onContinue: () {
        _hideExistingPatientOverlay();
        setState(() {
          _formState.editingExistingPatient = null;
        });
      },
      onLoadExisting: () {
        _hideExistingPatientOverlay();
        _loadExistingPatientData(existingPatient);
      },
      onClose: _hideExistingPatientOverlay,
    );

    final overlayEntry = _overlayEntry;
    if (overlayEntry != null) {
      overlay.insert(overlayEntry);
    }
  }

  void _hideExistingPatientOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      backgroundColor: Colors.transparent,
      child: Container(
        width: MediaQuery.of(context).size.width * 0.8,
        height: MediaQuery.of(context).size.height * 0.95,
        decoration: BoxDecoration(
          gradient: context.tokens.primaryHeaderGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: context.tokens.primaryAccent.withValues(alpha: 0.2),
              blurRadius: 20,
              offset: const Offset(0, 10),
              spreadRadius: 0,
            ),
            BoxShadow(
              color: context.tokens.primaryAccent.withValues(alpha: 0.1),
              blurRadius: 40,
              offset: const Offset(0, 20),
              spreadRadius: 0,
            ),
          ],
        ),
        child: Container(
          decoration: BoxDecoration(
            color: context.tokens.cardBackground.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: context.tokens.primaryAccent.withValues(alpha: 0.1),
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PatientFormHeader(
                isEditingExistingPatient:
                    _formState.editingExistingPatient != null,
                isNewPatient: widget.patient == null,
                editingPatientName: _formState.editingExistingPatient?.name,
                onClose: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formState.formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!_formState.canEditBasicInfo)
                          const PatientFormPermissionNotice(),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _formState.scrollController,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                PatientFormBasicSection(
                                  medicalRecordController:
                                      _formState.medicalRecordController,
                                  nameController: _formState.nameController,
                                  ageController: _formState.ageController,
                                  doctorController: _formState.doctorController,
                                  nameFieldKey: _formState.nameFieldKey,
                                  canEditBasicInfo: _formState.canEditBasicInfo,
                                  gender: _formState.gender,
                                  firstVisitDate: _formState.firstVisitDate,
                                  onNameTap: () =>
                                      _hideExistingPatientOverlay(),
                                  onNameSubmitted: (value) =>
                                      _checkNameExists(),
                                  onGenderChanged: (value) {
                                    if (value != null) {
                                      setState(() => _formState.gender = value);
                                    }
                                  },
                                  onSelectDate: () => _selectDate(context),
                                ),
                                const SizedBox(height: 12),
                                PatientFormContactSection(
                                  primaryPhoneController:
                                      _formState.primaryPhoneController,
                                  backupPhoneController:
                                      _formState.backupPhoneController,
                                  idNumberController:
                                      _formState.idNumberController,
                                  addressController:
                                      _formState.addressController,
                                  hasBackupPhone: _formState.hasBackupPhone,
                                  canEditBasicInfo: _formState.canEditBasicInfo,
                                  onToggleBackupPhone: () {
                                    setState(() {
                                      _formState.hasBackupPhone =
                                          !_formState.hasBackupPhone;
                                      if (!_formState.hasBackupPhone) {
                                        _formState.backupPhoneController
                                            .clear();
                                      }
                                    });
                                  },
                                ),
                                const SizedBox(height: 16),
                                PatientFormDentalConditionSection(
                                  child: _buildDentalConditionSection(),
                                ),
                                const SizedBox(height: 16),
                                PatientFormTreatmentSection(
                                  treatmentItemsController:
                                      _formState.treatmentItemsController,
                                  canEditBasicInfo: _formState.canEditBasicInfo,
                                ),
                                const SizedBox(height: 16),
                              ],
                            ),
                          ),
                        ),
                        PatientFormActions(
                          isLoading: _formState.isLoading,
                          isEditMode: widget.patient != null,
                          onCancel: () => Navigator.of(context).pop(),
                          onSave: _handleSave,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    if (_isDefaultDoctorLoading) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('正在加载当前用户的医生姓名，请稍后再保存')),
      );
      return;
    }
    final formState = _formState.formKey.currentState;
    if (formState != null && formState.validate()) {
      setState(() {
        _formState.isLoading = true;
      });

      try {
        final invalidAppointment = _formState.dentalChartRows.any((row) {
          final draft = _formState.appointmentDraftFor(row);
          return draft.enabled &&
              !draft.appointmentDateTime.isAfter(DateTime.now());
        });
        if (invalidAppointment) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('下次预约时间必须晚于当前时间')),
          );
          return;
        }

        final patientProvider =
            Provider.of<PatientProvider>(context, listen: false);
        bool canProceed = true;

        // 检查病历号是否重复
        if (_formState.medicalRecordController.text.isNotEmpty) {
          int medicalRecordNumber =
              int.parse(_formState.medicalRecordController.text);
          bool medicalRecordExists =
              await patientProvider.checkMedicalRecordExists(
                  medicalRecordNumber,
                  _savedPatientId ??
                      _formState.excludePatientId ??
                      widget.patient?.id);

          if (medicalRecordExists) {
            if (!mounted) return;
            await showDialog(
              context: context,
              builder: (context) => const DuplicateMedicalRecordDialog(),
            );
            canProceed = false;
          }
        }

        // 检查姓名是否重复
        if (canProceed) {
          bool nameExists = await patientProvider.checkPatientNameExists(
              _formState.nameController.text,
              _savedPatientId ??
                  _formState.excludePatientId ??
                  widget.patient?.id);

          if (nameExists) {
            List<Patient> existingPatients = await patientProvider
                .searchPatients(_formState.nameController.text);
            Patient? selectedPatient;

            for (var patient in existingPatients) {
              if (patient.name == _formState.nameController.text &&
                  patient.id !=
                      (_savedPatientId ??
                          _formState.excludePatientId ??
                          widget.patient?.id)) {
                selectedPatient = patient;
                break;
              }
            }

            if (selectedPatient != null) {
              final existingPatient = selectedPatient;
              if (!mounted) return;
              final bool? shouldLoadExisting = await showDialog<bool>(
                context: context,
                builder: (context) =>
                    ExistingPatientChoiceDialog(patient: existingPatient),
              );

              if (shouldLoadExisting == true) {
                _loadExistingPatientData(existingPatient);
                return;
              } else if (shouldLoadExisting == false) {
                setState(() {
                  _formState.editingExistingPatient = null;
                });
                canProceed = true;
              } else {
                canProceed = false;
              }
            } else {
              canProceed = false;
            }
          }
        }

        if (!canProceed) {
          return;
        }

        // 构建电话号码数据
        final phoneRawData = _formState.buildPhoneData();
        dynamic phoneData;
        if (phoneRawData is List) {
          phoneData = jsonEncode(phoneRawData);
        } else {
          phoneData = phoneRawData;
        }

        // 生成牙齿状况JSON
        String dentalCondition = _generateDentalConditionJson();

        // 创建患者对象
        final rawPatientId = _savedPatientId ??
            _formState.editingExistingPatient?.id ??
            widget.patient?.id;
        final Patient patient = Patient(
          id: rawPatientId == null
              ? null
              : patientProvider.resolveDisplayedPatientId(rawPatientId),
          name: _formState.nameController.text,
          namePinyin:
              (_formState.editingExistingPatient ?? widget.patient)?.namePinyin,
          age: _formState.ageController.text.isNotEmpty
              ? int.parse(_formState.ageController.text)
              : 0,
          gender: _formState.gender,
          phone: phoneData,
          medicalRecordNumber:
              _formState.medicalRecordController.text.isNotEmpty
                  ? int.parse(_formState.medicalRecordController.text)
                  : null,
          address: _formState.addressController.text.isNotEmpty
              ? _formState.addressController.text
              : null,
          addressPinyin: (_formState.editingExistingPatient ?? widget.patient)
              ?.addressPinyin,
          identificationNumber: _formState.idNumberController.text.isNotEmpty
              ? _formState.idNumberController.text
              : null,
          doctor: _formState.doctorController.text.trim().isNotEmpty
              ? _formState.doctorController.text.trim()
              : null,
          dentalCondition: dentalCondition.isNotEmpty ? dentalCondition : null,
          treatmentItems: _formState.treatmentItemsController.text.isNotEmpty
              ? _formState.treatmentItemsController.text
              : null,
          firstVisitDate: _formState.firstVisitDate,
          medicalHistory: (_formState.editingExistingPatient ?? widget.patient)
              ?.medicalHistory,
          totalCost: (_formState.editingExistingPatient ?? widget.patient)
                  ?.totalCost ??
              0.0,
          createdAt: (_formState.editingExistingPatient ?? widget.patient)
                  ?.createdAt ??
              DateTime.now(),
          updatedAt: DateTime.now(),
          syncRevision: (_formState.editingExistingPatient ?? widget.patient)
              ?.syncRevision,
        );

        final appointmentFields = _appointmentCommandFields();
        final Patient savedPatient;
        if (SyncRuntime.instance.session is PatientSyncSession) {
          if (patient.id == null) {
            final newId = await patientProvider.addPatientWithAppointments(
                patient, appointmentFields);
            savedPatient = patient.copyWith(id: newId);
          } else {
            await patientProvider.updatePatientWithAppointments(
                patient, appointmentFields,
                changedFields: _changedFields());
            savedPatient = patient.copyWith(
                id: await (SyncRuntime.instance.session as PatientSyncSession)
                    .resolvePatientId(patient.id as int));
          }
        } else {
          savedPatient = await _savePatientAndGetId(patient);
          await _createSelectedAppointments(savedPatient);
        }
        _savedPatientId = savedPatient.id;

        if (!mounted) return;
        widget.onSave(savedPatient);

        Navigator.of(context).pop();
      } on SyncProtocolException catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      } finally {
        setState(() {
          _formState.isLoading = false;
        });
      }
    }
  }

  Widget _buildDentalConditionSection() {
    return PatientFormDentalSection(
      rows: _formState.dentalChartRows,
      onAddRow: _addNewDentalChartRow,
      onSelectDate: (row) => _selectChartDate(context, row),
      onDeleteRow: (row) {
        setState(() {
          _formState.removeDentalChartRow(row);
          for (int i = 0; i < _formState.dentalChartRows.length; i++) {
            _formState.dentalChartRows[i].index = i;
          }
        });
      },
      canEditRow: _canEditDentalChartRow,
      canDeleteRow: _canDeleteDentalChartRow,
      appointmentDraftFor: _formState.appointmentDraftFor,
      treatmentSuggestions: _appointmentTreatmentSuggestions,
      onToggleAppointment: (row) {
        setState(() {
          final draft = _formState.appointmentDraftFor(row);
          draft.enabled = !draft.enabled;
          if (!draft.enabled) {
            draft.selectedChartIndexes.clear();
          }
        });
      },
      onSelectAppointmentDate: _selectAppointmentDate,
      onSelectAppointmentTime: _selectAppointmentTime,
      onTreatmentChanged: (row, treatment) {
        setState(() {
          _formState.appointmentDraftFor(row).treatmentController.text =
              treatment;
        });
      },
      onChartSelectionChanged: (row, chartIndex, selected) {
        setState(() {
          final selectedIndexes =
              _formState.appointmentDraftFor(row).selectedChartIndexes;
          if (selected) {
            selectedIndexes.add(chartIndex);
          } else {
            selectedIndexes.remove(chartIndex);
          }
        });
      },
    );
  }

  void _checkEditPermissions() {
    final patient = widget.patient;
    if (patient != null) {
      _formState.canEditBasicInfo =
          PermissionUtils.canEditDoctor(context, patient.doctor);
    } else {
      _formState.canEditBasicInfo = true;
    }
  }

  bool _canEditDentalChartRow(DentalChartRow row) {
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final currentUser = userProvider.currentUser;

      if (currentUser == null) {
        return false;
      }

      if (currentUser.role == 'admin') {
        return true;
      }

      final createdByDoctor = row.createdByDoctor;
      if (createdByDoctor == null || createdByDoctor.isEmpty) {
        return false;
      }

      final currentDoctorName = currentUser.doctor;
      final doctorName = currentDoctorName?.isNotEmpty == true
          ? currentDoctorName
          : currentUser.username;

      return createdByDoctor == doctorName;
    } catch (e) {
      LogManager.e('PatientFormDialog', '检查牙齿状况编辑权限时出错', error: e);
      return false;
    }
  }

  bool _canDeleteDentalChartRow(DentalChartRow row) {
    return _canEditDentalChartRow(row);
  }
}
