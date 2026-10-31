import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app/features/ai_assistant/services/patient_phone_rules.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/widgets/confirm_dialogs.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';
import 'package:dentist_app/widgets/toast_manager.dart';

import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../utils/app_logger.dart';
import '../../../theme/app_theme.dart';
import '../models/dental_chart_data.dart';
import '../services/medical_record_number.dart';
import 'dental_cross_view.dart';
import 'patient_dental_editor.dart';

/// 性别选项；'未填' 原样存库（VARCHAR(10)）。旧数据中的 '未知' 视为未填。
const List<String> kPatientGenderOptions = ['男', '女', '未填'];

String normalizePatientGender(String? raw) {
  final v = raw?.trim() ?? '';
  return (v == '男' || v == '女') ? v : '未填';
}

/// 年龄校验：必填，0-150 的整数。
String? validatePatientAge(String? raw) {
  final v = raw?.trim() ?? '';
  if (v.isEmpty) return '请输入年龄';
  final n = int.tryParse(v);
  if (n == null) return '年龄只能填写数字';
  if (n < 0 || n > 150) return '年龄需在 0-150 之间';
  return null;
}

/// 电话列表：去掉空项；全部为空时存 '[]'，不再写入 [""]。
String encodePatientPhones(Iterable<String> phones) => jsonEncode([
  for (final p in phones)
    if (p.trim().isNotEmpty) p.trim(),
]);

enum _NumberState { loading, ready, failed }

class PatientFormSheet extends StatefulWidget {
  final Patient? patient;
  final Function(bool, String) onSaved;
  final int? initialMedicalRecordNumber;

  const PatientFormSheet({
    super.key,
    this.patient,
    required this.onSaved,
    this.initialMedicalRecordNumber,
  });

  @override
  PatientFormSheetState createState() => PatientFormSheetState();
}

class PatientFormSheetState extends State<PatientFormSheet>
    with ReplicaFormMixin<PatientFormSheet>, SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  late final TabController _tabs = TabController(length: 2, vsync: this);

  final _name = TextEditingController();
  final _age = TextEditingController();
  final _address = TextEditingController();
  final _idNumber = TextEditingController();
  final _treatmentItems = TextEditingController();
  final List<TextEditingController> _phones = [];

  String _gender = '未填';
  DateTime _firstVisitDate = DateTime.now();
  String _doctor = '';
  String _currentDoctor = '';
  List<DentalVisit> _visits = [];
  String? _dentalError;
  String? _initialDentalState;
  Map<String, Object?>? _initialPatientFields;

  int? _recordNumber;
  _NumberState _numberState = _NumberState.ready;

  bool _saving = false;
  bool _allowPop = false;
  late String _initialSnapshot;

  bool get _isEdit => widget.patient != null;

  @override
  void initState() {
    super.initState();
    final p = widget.patient;
    initializeReplicaEdit(
      displayedRows: {
        if (p != null && p.id != null) 'patients:${p.id}': p.toMap(),
      },
    );
    _currentDoctor = _loggedInDoctorName();

    if (p != null) {
      _name.text = p.name;
      _age.text = p.age.toString();
      _gender = normalizePatientGender(p.gender);
      _address.text = p.address ?? '';
      _idNumber.text = p.identificationNumber ?? '';
      _treatmentItems.text = p.treatmentItems ?? '';
      _firstVisitDate = p.firstVisitDate;
      // 编辑时保留原主治医生；原来为空才用当前登录医生。
      final existingDoctor = (p.doctor ?? '').trim();
      _doctor = existingDoctor.isNotEmpty ? existingDoctor : _currentDoctor;
      for (final phone in patientPhoneValues(p.phone)) {
        _phones.add(TextEditingController(text: phone));
      }
      try {
        _visits = parseDentalCondition(p.dentalCondition);
        _initialDentalState = encodeDentalCondition(_visits);
      } on FormatException catch (error) {
        _dentalError = error.message;
      }
      // 编辑：只显示已有病历号；没有就显示“未分配”，不自动补号。
      _recordNumber = p.medicalRecordNumber;
    } else {
      _doctor = _currentDoctor;
      final initial = widget.initialMedicalRecordNumber;
      if (initial != null && initial > 1) {
        _recordNumber = initial;
      } else {
        _numberState = _NumberState.loading;
        WidgetsBinding.instance.addPostFrameCallback((_) => _fetchNumber());
      }
    }
    if (_phones.isEmpty) _phones.add(TextEditingController());
    _initialSnapshot = _snapshot();
    _initialPatientFields = _editablePatientFields();
  }

  String _loggedInDoctorName() {
    try {
      final user =
          Provider.of<UserProvider>(context, listen: false).currentUser;
      final doctor = user?.doctor?.trim() ?? '';
      return doctor.isNotEmpty ? doctor : (user?.username ?? '');
    } catch (e) {
      AppLogger.info('读取当前医生失败: $e');
      return '';
    }
  }

  Future<int> _maxNumber() =>
      Provider.of<PatientProvider>(
        context,
        listen: false,
      ).getMaxMedicalRecordNumber();

  Future<void> _fetchNumber() async {
    if (!mounted) return;
    setState(() => _numberState = _NumberState.loading);
    try {
      final max = await _maxNumber();
      if (!mounted) return;
      setState(() {
        _recordNumber = max + 1;
        _numberState = _NumberState.ready;
      });
    } catch (e) {
      AppLogger.info('获取病历号失败: $e');
      if (mounted) {
        setState(() => _numberState = _NumberState.failed);
        SuccessToastManager.showError(
          context,
          message: '病历号获取失败，暂不能保存；点右上角病历号重试',
        );
      }
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in [
      _name,
      _age,
      _address,
      _idNumber,
      _treatmentItems,
      ..._phones,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _dentalJson() {
    final original = widget.patient?.dentalCondition;
    if (_dentalError != null) return original ?? '';
    final encoded = encodeDentalCondition(_visits);
    return _isEdit && encoded == _initialDentalState ? original ?? '' : encoded;
  }

  Map<String, Object?> _editablePatientFields() => {
    'name': _name.text.trim(),
    'age': int.tryParse(_age.text.trim()),
    'gender': _gender,
    'address': _address.text.trim().isEmpty ? null : _address.text.trim(),
    'identification_number':
        _idNumber.text.trim().isEmpty ? null : _idNumber.text.trim(),
    'treatment_items':
        _treatmentItems.text.trim().isEmpty
            ? null
            : _treatmentItems.text.trim(),
    'phone': encodePatientPhones(_phones.map((c) => c.text)),
    'first_visit_date': DateFormat(
      'yyyy-MM-dd HH:mm:ss',
    ).format(_firstVisitDate),
    'dental_condition': _dentalJson(),
  };

  String _snapshot() => jsonEncode([
    _name.text.trim(),
    _age.text.trim(),
    _gender,
    _address.text.trim(),
    _idNumber.text.trim(),
    _treatmentItems.text.trim(),
    DateFormat('yyyy-MM-dd').format(_firstVisitDate),
    encodePatientPhones(_phones.map((c) => c.text)),
    _dentalJson(),
  ]);

  bool get _dirty => _snapshot() != _initialSnapshot;

  void _changed() => setState(() {});

  Future<void> _attemptLeave() async {
    if (_saving) return;
    if (!_dirty) {
      _leave();
      return;
    }
    final ok = await DeleteConfirmDialogManager.show(
      context,
      title: '放弃修改？',
      message: '当前修改尚未保存，离开后将丢失。',
      confirmText: '放弃修改',
      cancelText: '继续编辑',
    );
    if (ok && mounted) _leave();
  }

  void _leave([bool? result]) {
    setState(() => _allowPop = true);
    Navigator.of(context).pop(result);
  }

  Future<void> _savePatient() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    FocusScope.of(context).unfocus();
    // 校验：先基本信息，再联系方式，出错时切到对应页。
    String? error;
    if (_name.text.trim().isEmpty) {
      error = '请输入姓名';
    } else if (validatePatientAge(_age.text) != null) {
      error = validatePatientAge(_age.text);
    } else {
      final phones = encodePatientPhones(_phones.map((c) => c.text));
      error = invalidPatientPhoneMessage(phones);
    }
    if (error != null) {
      _tabs.animateTo(0);
      _formKey.currentState?.validate();
      SuccessToastManager.showError(context, message: error);
      return;
    }

    setState(() => _saving = true);
    try {
      int? number = _recordNumber;
      if (!_isEdit) {
        if (_numberState == _NumberState.loading) {
          SuccessToastManager.showInfo(context, message: '病历号获取中，请稍候');
          return;
        }
        // 保存前重新查最大病历号，防止重复。
        final int max;
        try {
          max = await _maxNumber();
        } catch (e) {
          if (mounted) {
            setState(() => _numberState = _NumberState.failed);
            SuccessToastManager.showError(
              context,
              message: '无法校验病历号，请检查数据连接后重试',
            );
          }
          return;
        }
        final resolved = resolveNewMedicalRecordNumber(
          candidate: number,
          max: max,
        );
        if (number != null && resolved != number && mounted) {
          SuccessToastManager.showInfo(
            context,
            message: '病历号 $number 已被占用，已改为 $resolved',
          );
        }
        number = resolved;
        if (mounted) {
          setState(() {
            _recordNumber = resolved;
            _numberState = _NumberState.ready;
          });
        }
      }
      if (!mounted) return;

      final address = _address.text.trim();
      final idNumber = _idNumber.text.trim();
      final treatment = _treatmentItems.text.trim();
      final patient = Patient(
        id: widget.patient?.id,
        medicalRecordNumber: number,
        name: _name.text.trim(),
        age: int.parse(_age.text.trim()),
        gender: _gender,
        phone: encodePatientPhones(_phones.map((c) => c.text)),
        address: address.isEmpty ? null : address,
        identificationNumber: idNumber.isEmpty ? null : idNumber,
        doctor: _doctor.isEmpty ? null : _doctor,
        firstVisitDate: _firstVisitDate,
        createdAt: widget.patient?.createdAt,
        totalCost: widget.patient?.totalCost ?? 0.0,
        dentalCondition: _dentalJson(),
        treatmentItems: treatment.isEmpty ? null : treatment,
      );

      final provider = Provider.of<PatientProvider>(context, listen: false);
      bool success;
      String message;
      if (_isEdit && widget.patient?.id != null) {
        success = await provider.updatePatient(
          patient,
          changedFields: {
            for (final entry in _editablePatientFields().entries)
              if (entry.value != _initialPatientFields?[entry.key])
                entry.key: entry.value,
          },
        );
        message = success ? '患者信息更新成功！' : '患者信息更新失败';
      } else {
        final id = await provider.addPatient(patient);
        success = id > 0 || (id < 0 && boundReplicaSession != null);
        message = success ? '患者添加成功！' : '患者添加失败';
      }
      if (!mounted) return;
      setState(() => _saving = false);
      widget.onSaved(success, message);
      if (success) _leave(true);
    } catch (e) {
      AppLogger.info('保存患者信息时发生错误: $e');
      if (mounted) widget.onSaved(false, '保存失败: $e');
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  // ---------------- UI ----------------

  String get _numberLabel {
    if (_isEdit) {
      return _recordNumber == null ? '病历号 未分配' : '病历号 $_recordNumber';
    }
    return switch (_numberState) {
      _NumberState.loading => '病历号 获取中…',
      _NumberState.failed => '病历号 获取失败·重试',
      _NumberState.ready => '病历号 $_recordNumber',
    };
  }

  @override
  Widget build(BuildContext context) {
    final dentalCount =
        _visits.where((v) => v.nonEmptyCharts.isNotEmpty).length;
    return Theme(
      data: AppTheme.patientTheme(Theme.of(context)),
      child: PopScope(
        canPop: _allowPop,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _attemptLeave();
        },
        child: Scaffold(
          backgroundColor: AppTheme.managementBackground,
          appBar: AppBar(
            backgroundColor: AppTheme.cardBackground,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              tooltip: '关闭',
              icon: const Icon(Icons.close),
              onPressed: _attemptLeave,
            ),
            titleSpacing: 0,
            title: Text(
              _isEdit ? '编辑患者' : '新增患者',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: ActionChip(
                  key: const ValueKey('record-number-chip'),
                  label: Text(
                    _numberLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color:
                          _numberState == _NumberState.failed
                              ? Colors.red.shade700
                              : AppTheme.pagePatient,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  backgroundColor: AppTheme.patientSoft,
                  side: BorderSide.none,
                  tooltip:
                      _isEdit && _recordNumber == null
                          ? '该患者没有病历号；编辑不会自动补号'
                          : '病历号自动生成，不可手动修改',
                  onPressed:
                      !_isEdit && _numberState == _NumberState.failed
                          ? _fetchNumber
                          : null,
                ),
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              labelColor: AppTheme.pagePatient,
              unselectedLabelColor: kDentalSubText,
              indicatorColor: AppTheme.pagePatient,
              tabs: [
                const Tab(text: '基本信息'),
                Tab(text: dentalCount == 0 ? '牙齿状况' : '牙齿状况 $dentalCount'),
              ],
            ),
          ),
          body: GestureDetector(
            onTap: () => FocusScope.of(context).unfocus(),
            child: Form(
              key: _formKey,
              child: AnimatedBuilder(
                animation: _tabs,
                builder:
                    (context, _) => IndexedStack(
                      index: _tabs.index,
                      children: [
                        _buildBasic(),
                        if (_dentalError != null)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text('牙位历史格式异常，已保留原记录。$_dentalError'),
                          )
                        else
                          PatientDentalEditor(
                            initialVisits: _visits,
                            currentDoctor: _currentDoctor,
                            onChanged: (v) => setState(() => _visits = v),
                          ),
                      ],
                    ),
              ),
            ),
          ),
          bottomNavigationBar: _buildSaveBar(),
        ),
      ),
    );
  }

  Widget _buildSaveBar() {
    final waitingNumber = !_isEdit && _numberState == _NumberState.loading;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE8EAED))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                waitingNumber ? '正在获取病历号…' : (_dirty ? '已修改 · 未保存' : '尚无修改'),
                style: const TextStyle(fontSize: 12, color: kDentalSubText),
              ),
            ),
            FilledButton(
              key: const ValueKey('cancel-patient'),
              style: _barButtonStyle(
                background: const Color(0xFFF1F3F4),
                foreground: kDentalText,
              ),
              onPressed: _saving ? null : _attemptLeave,
              child: const Text('取消'),
            ),
            const SizedBox(width: 10),
            FilledButton(
              key: const ValueKey('save-patient'),
              style: _barButtonStyle(
                background: AppTheme.pagePatient,
                foreground: Colors.white,
              ),
              onPressed: (_saving || waitingNumber) ? null : _savePatient,
              child:
                  _saving
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                      : Text(_isEdit ? '保存修改' : '保存患者'),
            ),
          ],
        ),
      ),
    );
  }

  /// 底部栏两个按钮同高、同宽、同圆角，只有颜色不同（与设计稿一致）。
  ButtonStyle _barButtonStyle({
    required Color background,
    required Color foreground,
  }) => FilledButton.styleFrom(
    backgroundColor: background,
    foregroundColor: foreground,
    disabledBackgroundColor: background.withValues(alpha: 0.5),
    minimumSize: const Size(96, 44),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: Theme.of(
      context,
    ).textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
  );

  Widget _section(String title, List<Widget> children, {String? trailing}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: kDentalText,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing,
                  style: const TextStyle(fontSize: 12, color: kDentalHint),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  InputDecoration _decoration(String label, {bool required = false}) =>
      InputDecoration(
        labelText: required ? '$label *' : label,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8F9FA),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFDADCE0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppTheme.pagePatient),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFDADCE0)),
        ),
      );

  Widget _readonlyBox(String label, String value, {Widget? trailing}) {
    return InputDecorator(
      decoration: _decoration(label),
      child: Row(
        children: [
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: kDentalText),
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _buildBasic() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _section('基本信息', trailing: '* 为必填', [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextFormField(
                  key: const ValueKey('field-name'),
                  controller: _name,
                  decoration: _decoration('姓名', required: true),
                  onChanged: (_) => _changed(),
                  validator:
                      (v) => (v == null || v.trim().isEmpty) ? '请输入姓名' : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextFormField(
                  key: const ValueKey('field-age'),
                  controller: _age,
                  keyboardType: TextInputType.number,
                  decoration: _decoration('年龄', required: true),
                  onChanged: (_) => _changed(),
                  validator: validatePatientAge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            key: const ValueKey('field-gender'),
            showSelectedIcon: false,
            segments: [
              for (final g in kPatientGenderOptions)
                ButtonSegment(value: g, label: Text(g)),
            ],
            selected: {_gender},
            onSelectionChanged: (s) => setState(() => _gender = s.first),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _pickFirstVisit,
                  child: _readonlyBox(
                    '首诊日期',
                    DateFormat('yyyy-MM-dd').format(_firstVisitDate),
                    trailing: const Icon(
                      Icons.calendar_today,
                      size: 16,
                      color: AppTheme.pagePatient,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _readonlyBox(
                  '主治医生',
                  _doctor,
                  trailing: const Icon(
                    Icons.lock_outline,
                    size: 15,
                    color: kDentalHint,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('field-address'),
            controller: _address,
            decoration: _decoration('地址'),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('field-id-number'),
            controller: _idNumber,
            decoration: _decoration('身份证号'),
            onChanged: (_) => _changed(),
          ),
        ]),
        _buildContact(),
        _section('治疗项目', [
          TextFormField(
            key: const ValueKey('field-treatment'),
            controller: _treatmentItems,
            decoration: _decoration('治疗项目'),
            onChanged: (_) => _changed(),
          ),
        ]),
      ],
    );
  }

  Future<void> _pickFirstVisit() async {
    final picked = await showPickerSheet<DateTime>(
      context: context,
      builder:
          (_) => ModernDatePickerDialog(
            accentColor: AppTheme.pagePatient,
            initialDate: _firstVisitDate,
            firstDate: DateTime(1900),
            lastDate: DateTime(2100),
          ),
    );
    if (picked != null && mounted) setState(() => _firstVisitDate = picked);
  }

  Widget _buildContact() {
    return _section('联系方式', trailing: '第一个为主要电话', [
      for (var i = 0; i < _phones.length; i++) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('field-phone-$i'),
                controller: _phones[i],
                keyboardType: TextInputType.phone,
                decoration: _decoration(i == 0 ? '主要电话' : '备用电话'),
                onChanged: (_) => _changed(),
                validator: (v) {
                  final t = v?.trim() ?? '';
                  return t.isEmpty || patientMobilePattern.hasMatch(t)
                      ? null
                      : '请输入正确的11位手机号码';
                },
              ),
            ),
            if (i > 0)
              IconButton(
                tooltip: '移除',
                icon: const Icon(
                  Icons.remove_circle_outline,
                  color: kDentalHint,
                ),
                onPressed:
                    () => setState(() {
                      _phones.removeAt(i).dispose();
                    }),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('add-phone'),
          onPressed: () => setState(() => _phones.add(TextEditingController())),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('添加备用电话'),
        ),
      ),
    ]);
  }
}
