import 'dart:convert';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../models/database_models.dart';
import '../../../models/medical_record_template.dart';
import '../../../models/patient_medical_record.dart';
import '../../../providers/medical_record_provider.dart';
import '../../../providers/user_provider.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../utils/permission_utils.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../medical_records/utils/dental_condition_integration.dart';
import 'medical_record_editor_widgets.dart';

/// 安卓病历添加/编辑：对齐 Windows MedicalRecordFormDialog 能力
///（分步字段、疾病/过敏模板选择、牙齿状况关联、常用语模板、必填校验）。
class PatientMedicalRecordForm extends StatefulWidget {
  const PatientMedicalRecordForm({
    super.key,
    required this.patient,
    this.record,
  });

  final Patient patient;
  final PatientMedicalRecord? record;

  @override
  State<PatientMedicalRecordForm> createState() =>
      _PatientMedicalRecordFormState();
}

class _PatientMedicalRecordFormState extends State<PatientMedicalRecordForm>
    with ReplicaFormMixin<PatientMedicalRecordForm>, TickerProviderStateMixin {
  late final TabController _tabs;
  final Set<int> _completedSteps = {};
  int _previousStep = 0;
  String? _initialFingerprint;
  bool _allowPop = false;
  bool _confirmingLeave = false;
  final _recordNumberController = TextEditingController();
  final _chiefComplaintController = TextEditingController();
  final _presentIllnessController = TextEditingController();
  final _oralExaminationController = TextEditingController();
  final _diagnosisController = TextEditingController();
  final _treatmentPlanController = TextEditingController();
  final _notesController = TextEditingController();
  final _customSystemicDiseaseController = TextEditingController();
  final _customDentalDiseaseController = TextEditingController();
  final _customAllergyController = TextEditingController();

  late DateTime _date;
  String _doctorName = '';
  bool _busy = false;
  bool _templatesLoaded = false;

  Map<String, List<String>> _systemicDiseaseOptions = {};
  Map<String, List<String>> _dentalDiseaseOptions = {};
  Map<String, List<String>> _allergyOptions = {};

  Set<String> _selectedSystemicDiseases = {};
  Set<String> _selectedDentalDiseases = {};
  Set<String> _selectedAllergies = {};
  Set<String> _selectedDentalConditionDates = {};
  List<String> _availableDentalConditionDates = [];

  List<Map<String, Object?>> _treatmentTemplates = [];
  List<Map<String, Object?>> _notesTemplates = [];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _tabs.addListener(() {
      if (!mounted) return;
      if (_tabs.index != _previousStep) {
        if (_stepReady(_previousStep)) _completedSteps.add(_previousStep);
        _previousStep = _tabs.index;
      }
      setState(() {});
    });
    for (final controller in _textControllers) {
      controller.addListener(_fieldsChanged);
    }
    final record = widget.record;
    _date = record?.recordDate ?? DateTime.now();
    // Load local templates first, then capture edit snapshot (avoid cache_v1 lock)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrap();
    });
  }

  Future<void> _bootstrap() async {
    final user = context.read<UserProvider>().currentUser;
    _doctorName =
        widget.record?.doctorName.isNotEmpty == true
            ? widget.record!.doctorName
            : (user?.doctor ?? "");
    final record = widget.record;
    if (record == null) {
      _generateRecordNumber();
    } else {
      _recordNumberController.text = record.recordNumber;
      _chiefComplaintController.text = record.chiefComplaint;
      _presentIllnessController.text = record.presentIllness;
      _oralExaminationController.text = record.oralExamination;
      _diagnosisController.text = record.diagnosis;
      _treatmentPlanController.text = record.treatmentPlan;
      _notesController.text = record.notes;
      _doctorName =
          record.doctorName.isNotEmpty ? record.doctorName : _doctorName;
      _restoreDentalConditionDates(record.selectedDentalConditionDate);
    }
    _loadDentalConditionDates();

    // 1) local SQLite/cache templates first
    await _loadDiseaseTemplates();
    await _loadClinicalTemplates();
    if (record != null) {
      _parseExistingDiseaseSelections(record);
    }
    if (mounted) setState(() {});

    // 2) capture edit baseline after template reads
    if (!mounted) return;
    _initialFingerprint = _fingerprint();
    final editId = record?.id;
    initializeReplicaEdit(
      displayedRows: {
        if (editId != null) "patient_medical_records:$editId": record!.toMap(),
      },
    );
  }

  void _generateRecordNumber() {
    final now = DateTime.now();
    final dateStr = DateFormat('yyyyMMdd').format(now);
    final timeStr = DateFormat('HHmmss').format(now);
    _recordNumberController.text = 'MR$dateStr$timeStr';
  }

  void _loadDentalConditionDates() {
    try {
      final dentalCondition = widget.patient.dentalCondition;
      if (dentalCondition != null && dentalCondition.isNotEmpty) {
        final dentalData = DentalConditionIntegration.parseDentalCondition(
          dentalCondition,
        );
        _availableDentalConditionDates =
            DentalConditionIntegration.getAvailableDates(dentalData);
      }
    } catch (_) {
      _availableDentalConditionDates = [];
    }
  }

  void _restoreDentalConditionDates(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _selectedDentalConditionDates =
            decoded.map((e) => e.toString()).toSet();
      } else {
        _selectedDentalConditionDates = {raw};
      }
    } catch (_) {
      _selectedDentalConditionDates = {raw};
    }
  }

  Map<String, List<String>> _convertTemplatesToOptions(
    List<MedicalRecordTemplate> templates,
  ) {
    final options = <String, List<String>>{};
    for (final template in templates) {
      if (template.isMainType) {
        options.putIfAbsent(template.name, () => []);
      } else {
        final parentName = template.parentName;
        if (parentName == null) continue;
        options.putIfAbsent(parentName, () => []);
        options[parentName]!.add(template.name);
      }
    }
    return options;
  }

  Future<void> _loadDiseaseTemplates() async {
    try {
      final provider = context.read<MedicalRecordProvider>();
      final grouped = await provider.getPastHistoryTemplates();
      if (!mounted) return;
      setState(() {
        _dentalDiseaseOptions = _convertTemplatesToOptions(
          grouped[MedicalRecordTemplateCategory.dentalDisease] ?? const [],
        );
        _systemicDiseaseOptions = _convertTemplatesToOptions(
          grouped[MedicalRecordTemplateCategory.systemicDisease] ?? const [],
        );
        _allergyOptions = _convertTemplatesToOptions(
          grouped[MedicalRecordTemplateCategory.allergy] ?? const [],
        );
        _templatesLoaded = true;
      });
      if (_dentalDiseaseOptions.isEmpty &&
          _systemicDiseaseOptions.isEmpty &&
          _allergyOptions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("病历模板数据未初始化，请先在 Windows 病历管理中初始化模板")),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _templatesLoaded = true;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("加载病历模板失败: $e")));
    }
  }

  Future<void> _loadClinicalTemplates() async {
    try {
      final session = boundReplicaSession;
      if (session == null) return;
      final treatment = await session.cache.query(
        'clinical_text_templates',
        where: 'template_type = ?',
        whereArgs: ['treatment'],
        orderBy: 'sort_order, id',
      );
      final notes = await session.cache.query(
        'clinical_text_templates',
        where: 'template_type = ?',
        whereArgs: ['notes'],
        orderBy: 'sort_order, id',
      );
      if (!mounted) return;
      setState(() {
        _treatmentTemplates = treatment;
        _notesTemplates = notes;
      });
    } catch (_) {
      // 无副本会话时跳过常用语模板
    }
  }

  bool _isDiseaseInOptions(String disease, Map<String, List<String>> options) {
    if (options.containsKey(disease)) return true;
    for (final entry in options.entries) {
      if (disease == entry.key) return true;
      if (disease.startsWith('${entry.key} - ') &&
          entry.value.any((sub) => disease == '${entry.key} - $sub')) {
        return true;
      }
    }
    return false;
  }

  void _parseExistingDiseaseSelections(PatientMedicalRecord record) {
    if (!_templatesLoaded) {
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) _parseExistingDiseaseSelections(record);
      });
      return;
    }

    void parseField(
      String raw,
      Set<String> target,
      TextEditingController custom,
      Map<String, List<String>> options,
    ) {
      if (raw.isEmpty) return;
      final diseases = raw
          .split(';')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty);
      for (final disease in diseases) {
        if (disease.startsWith('其他:')) {
          custom.text = disease.substring(3).trim();
        } else if (_isDiseaseInOptions(disease, options)) {
          target.add(disease);
        } else {
          // 不在模板中的项保留到「其他」
          if (custom.text.isEmpty) {
            custom.text = disease;
          } else {
            custom.text = '${custom.text}; $disease';
          }
        }
      }
    }

    parseField(
      record.pastMedicalHistory,
      _selectedSystemicDiseases,
      _customSystemicDiseaseController,
      _systemicDiseaseOptions,
    );
    parseField(
      record.pastDentalHistory,
      _selectedDentalDiseases,
      _customDentalDiseaseController,
      _dentalDiseaseOptions,
    );
    parseField(
      record.allergyHistory,
      _selectedAllergies,
      _customAllergyController,
      _allergyOptions,
    );
    if (mounted) setState(() {});
  }

  String _joinSelection(Set<String> selected, TextEditingController custom) {
    final items = <String>[...selected];
    if (custom.text.trim().isNotEmpty) {
      items.add('其他: ${custom.text.trim()}');
    }
    return items.join('; ');
  }

  Future<void> _pickDate() async {
    final date = await showPickerSheet<DateTime>(
      context: context,
      builder:
          (_) => ModernDatePickerDialog(
            initialDate: _date,
            firstDate: DateTime(1900),
            lastDate: DateTime(2100),
            title: '选择病历日期',
            accentColor: AppTheme.pagePatient,
          ),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _save() async {
    if (!allowWriteEntry(context)) return;
    if (_busy) return;
    final allowed = await PermissionUtils.canEdit(context, 'medical_records');
    if (!mounted) return;
    final doctor = widget.record?.createdByDoctor ?? widget.patient.doctor;
    final doctorAllowed = await PermissionUtils.canEditDoctor(context, doctor);
    if (!mounted) return;
    if (!allowed || !doctorAllowed) {
      PermissionUtils.showPermissionDeniedMessage(context);
      return;
    }

    String? error;
    int errorTab = 0;
    if (_recordNumberController.text.trim().isEmpty) {
      error = '请输入病历编号';
      errorTab = 0;
    } else if (_chiefComplaintController.text.trim().isEmpty) {
      error = '请输入主诉';
      errorTab = 0;
    } else if (_presentIllnessController.text.trim().isEmpty) {
      error = '请输入现病史';
      errorTab = 0;
    } else if (_diagnosisController.text.trim().isEmpty) {
      error = '请输入诊断结论';
      errorTab = 3;
    } else if (_treatmentPlanController.text.trim().isEmpty) {
      error = '请输入治疗方案';
      errorTab = 3;
    }
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      _tabs.animateTo(errorTab);
      return;
    }

    final patientId = widget.patient.id;
    if (patientId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('患者信息无效，无法保存病历')));
      return;
    }

    final user = context.read<UserProvider>().currentUser;
    final stamp = DateTimeFormatter.toDbString(DateTime.now());
    final values = <String, dynamic>{
      ...?widget.record?.toMap(),
      'patient_id': patientId,
      'record_number': _recordNumberController.text.trim(),
      'record_date': DateTimeFormatter.toDbString(_date),
      'chief_complaint': _chiefComplaintController.text.trim(),
      'present_illness': _presentIllnessController.text.trim(),
      'past_medical_history': _joinSelection(
        _selectedSystemicDiseases,
        _customSystemicDiseaseController,
      ),
      'past_dental_history': _joinSelection(
        _selectedDentalDiseases,
        _customDentalDiseaseController,
      ),
      'allergy_history': _joinSelection(
        _selectedAllergies,
        _customAllergyController,
      ),
      'oral_examination': _oralExaminationController.text.trim(),
      'diagnosis': _diagnosisController.text.trim(),
      'treatment_plan': _treatmentPlanController.text.trim(),
      'notes': _notesController.text.trim(),
      'doctor_name': _doctorName,
      'selected_dental_condition_date':
          _selectedDentalConditionDates.isEmpty
              ? null
              : jsonEncode(_selectedDentalConditionDates.toList()),
      'updated_at': stamp,
      if (widget.record == null) ...{
        'created_at': stamp,
        'created_by_doctor': user?.doctor,
      },
    };

    setState(() => _busy = true);
    try {
      await runReplicaEdit(() async {
        await context.read<MedicalRecordProvider>().saveMedicalRecord(
          PatientMedicalRecord.fromMap(values),
        );
        if (mounted) Navigator.pop(context, true);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyTreatmentTemplate(Map<String, Object?> row) async {
    final content = (row['content'] as String?) ?? '';
    setState(() => _treatmentPlanController.text = content);
  }

  Future<void> _applyNotesTemplate(Map<String, Object?> row) async {
    final content = (row['content'] as String?) ?? '';
    final current = _notesController.text.trim();
    setState(() {
      _notesController.text =
          current.isEmpty ? content : '$current\n\n$content';
    });
  }

  List<TextEditingController> get _textControllers => [
    _recordNumberController,
    _chiefComplaintController,
    _presentIllnessController,
    _oralExaminationController,
    _diagnosisController,
    _treatmentPlanController,
    _notesController,
    _customSystemicDiseaseController,
    _customDentalDiseaseController,
    _customAllergyController,
  ];

  bool _stepReady(int index) => switch (index) {
    0 =>
      _chiefComplaintController.text.trim().isNotEmpty &&
          _presentIllnessController.text.trim().isNotEmpty,
    3 =>
      _diagnosisController.text.trim().isNotEmpty &&
          _treatmentPlanController.text.trim().isNotEmpty,
    _ => true,
  };

  void _fieldsChanged() {
    if (!mounted) return;
    setState(() => _completedSteps.removeWhere((step) => !_stepReady(step)));
  }

  String _fingerprint() {
    List<String> sorted(Set<String> values) => values.toList()..sort();
    return jsonEncode([
      for (final c in _textControllers) c.text,
      _date.toIso8601String(),
      _doctorName,
      sorted(_selectedSystemicDiseases),
      sorted(_selectedDentalDiseases),
      sorted(_selectedAllergies),
      sorted(_selectedDentalConditionDates),
    ]);
  }

  bool get _dirty =>
      _initialFingerprint != null && _initialFingerprint != _fingerprint();

  Future<void> _confirmLeave() async {
    if (_busy || _confirmingLeave) return;
    _confirmingLeave = true;
    final leave = await confirmMedicalRecordAction(
      context,
      title: '离开病历录入？',
      description: '尚有未保存的修改',
      confirmLabel: '放弃并离开',
    );
    _confirmingLeave = false;
    if (!mounted || !leave) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _requestSave() async {
    if (!_stepReady(0) || !_stepReady(3)) {
      _tabs.animateTo(!_stepReady(0) ? 0 : 3);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请补全主诉、现病史、诊断结论和治疗方案')));
      return;
    }
    final confirmed = await confirmMedicalRecordAction(
      context,
      title: '确认保存病历',
      description:
          '患者：${widget.patient.name} · ${DateFormat('yyyy-MM-dd').format(_date)}',
      confirmLabel: '确认保存',
    );
    if (confirmed && mounted) await _save();
  }

  Future<void> _pickClinicalTemplate({
    required String title,
    required List<Map<String, Object?>> rows,
    required void Function(Map<String, Object?>) onPick,
  }) async {
    final selected = await showPickerSheet<Map<String, Object?>>(
      context: context,
      builder:
          (_) => MedicalRecordTemplateSheet(
            title: title,
            rows: rows,
            append: title.contains('医嘱'),
          ),
    );
    if (selected != null && mounted) onPick(selected);
  }

  Future<void> _chooseConditions(
    String title,
    Map<String, List<String>> options,
    Set<String> selected,
    void Function(Set<String>) onSelected, {
    Map<String, String> labels = const {},
    bool allowNone = false,
  }) async {
    final result = await showPickerSheet<Set<String>>(
      context: context,
      builder:
          (_) => MedicalRecordChoiceSheet(
            title: title,
            options: options,
            selected: selected,
            labels: labels,
            allowNone: allowNone,
          ),
    );
    if (result != null && mounted) setState(() => onSelected(result));
  }

  Widget _heading(String title, String description) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          description,
          style: TextStyle(
            fontSize: 12,
            height: 1.7,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );

  Widget _page(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
    children: children,
  );

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    int maxLines = 4,
    int minLines = 3,
    bool requiredField = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '$label${requiredField ? ' *' : ''}',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        enabled: !_busy,
        minLines: maxLines == 1 ? 1 : minLines,
        maxLines: maxLines,
        decoration: InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: MedicalRecordUi.field,
          contentPadding: const EdgeInsets.all(12),
          hintStyle: TextStyle(
            fontSize: 13,
            color: Theme.of(context).hintColor,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: MedicalRecordUi.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: MedicalRecordUi.border),
          ),
        ),
        style: const TextStyle(fontSize: 14, height: 1.65),
      ),
    ],
  );

  Widget _meta(
    String label,
    String value, {
    IconData? icon,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: Text(value, style: const TextStyle(fontSize: 14)),
              ),
              if (icon != null)
                Icon(icon, color: MedicalRecordUi.accent, size: 18),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _basicInfoStep() => _page([
    _heading('基本信息', '记录本次就诊信息，带 * 的项目为必填'),
    MedicalRecordCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _meta(
                  '病历日期',
                  DateFormat('yyyy-MM-dd').format(_date),
                  icon: Icons.calendar_today_outlined,
                  onTap: _busy ? null : _pickDate,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _meta(
                  '接诊医生',
                  _doctorName.isEmpty ? '未设置' : _doctorName,
                  icon: Icons.person_outline,
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: MedicalRecordUi.border),
          Row(
            children: [
              const Expanded(
                child: Text('病历编号', style: TextStyle(fontSize: 12)),
              ),
              Icon(
                Icons.lock_outline,
                size: 12,
                color: Theme.of(context).hintColor,
              ),
              const SizedBox(width: 4),
              const Text('系统生成 · 只读', style: TextStyle(fontSize: 11)),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            _recordNumberController.text,
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    ),
    MedicalRecordCard(
      child: _field(
        controller: _chiefComplaintController,
        label: '主诉',
        hint: '患者主要不适或本次就诊原因',
        requiredField: true,
      ),
    ),
    MedicalRecordCard(
      child: _field(
        controller: _presentIllnessController,
        label: '现病史',
        hint: '本次发病经过、持续时间及相关处理',
        maxLines: 6,
        requiredField: true,
      ),
    ),
  ]);

  Widget _selectionCard({
    required String title,
    required Set<String> selected,
    required TextEditingController other,
    required VoidCallback onChoose,
    String empty = '尚未选择，可补充其他情况',
  }) => MedicalRecordCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: _busy || !_templatesLoaded ? null : onChoose,
              child: const Text(
                '选择',
                style: TextStyle(color: MedicalRecordUi.accent),
              ),
            ),
          ],
        ),
        if (selected.isEmpty)
          Text(
            empty,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in selected)
                Chip(
                  label: Text(value, style: const TextStyle(fontSize: 12)),
                  backgroundColor: MedicalRecordUi.soft,
                  side: const BorderSide(color: MedicalRecordUi.border),
                  deleteIcon: const Icon(Icons.close, size: 16),
                  onDeleted:
                      _busy
                          ? null
                          : () => setState(() => selected.remove(value)),
                ),
            ],
          ),
        const SizedBox(height: 14),
        _field(
          controller: other,
          label: '其他情况',
          hint: '模板中没有的情况可填写在这里',
          maxLines: 3,
          minLines: 1,
        ),
      ],
    ),
  );

  Widget _historyStep() => _page([
    _heading('既往史与过敏史', '选项支持多选；未填写不代表已确认无相关病史'),
    if (!_templatesLoaded) const LinearProgressIndicator(),
    _selectionCard(
      title: '全身疾病既往史',
      selected: _selectedSystemicDiseases,
      other: _customSystemicDiseaseController,
      onChoose:
          () => _chooseConditions(
            '选择全身疾病',
            _systemicDiseaseOptions,
            _selectedSystemicDiseases,
            (v) => _selectedSystemicDiseases = v,
          ),
    ),
    _selectionCard(
      title: '口腔疾病既往史',
      selected: _selectedDentalDiseases,
      other: _customDentalDiseaseController,
      onChoose:
          () => _chooseConditions(
            '选择口腔疾病',
            _dentalDiseaseOptions,
            _selectedDentalDiseases,
            (v) => _selectedDentalDiseases = v,
          ),
    ),
    _selectionCard(
      title: '过敏史',
      selected: _selectedAllergies,
      other: _customAllergyController,
      onChoose:
          () => _chooseConditions(
            '选择过敏史',
            _allergyOptions,
            _selectedAllergies,
            (v) => _selectedAllergies = v,
          ),
    ),
  ]);

  Widget _examStep() => _page([
    _heading('牙科检查', '记录口腔检查发现，可关联患者已有的牙齿记录'),
    _selectionCard(
      title: '牙科疾病',
      selected: _selectedDentalDiseases,
      other: _customDentalDiseaseController,
      onChoose:
          () => _chooseConditions(
            '选择牙科疾病',
            _dentalDiseaseOptions,
            _selectedDentalDiseases,
            (v) => _selectedDentalDiseases = v,
          ),
    ),
    MedicalRecordCard(
      child: _field(
        controller: _oralExaminationController,
        label: '口腔检查记录',
        hint: '记录牙体、牙周、黏膜等检查结果',
        maxLines: 6,
      ),
    ),
    MedicalRecordCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '关联牙齿记录',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed:
                    _busy
                        ? null
                        : () => _chooseConditions(
                          '关联牙齿记录',
                          {
                            for (final date in _availableDentalConditionDates)
                              date: <String>[],
                          },
                          _selectedDentalConditionDates,
                          (v) => _selectedDentalConditionDates = v,
                          labels: {
                            for (final date in _availableDentalConditionDates)
                              date:
                                  DentalConditionIntegration.formatDateForDisplay(
                                    date,
                                  ),
                          },
                          allowNone: true,
                        ),
                child: const Text(
                  '选择',
                  style: TextStyle(color: MedicalRecordUi.accent),
                ),
              ),
            ],
          ),
          Text(
            _selectedDentalConditionDates.isEmpty
                ? (_availableDentalConditionDates.isEmpty
                    ? '患者暂无牙齿记录，可稍后补充'
                    : '暂不关联牙齿记录')
                : _selectedDentalConditionDates
                    .map(DentalConditionIntegration.formatDateForDisplay)
                    .join('、'),
            style: const TextStyle(fontSize: 13, height: 1.7),
          ),
          const SizedBox(height: 8),
          const Text(
            '可关联多条，也可不关联；不会修改患者原有牙齿资料。',
            style: TextStyle(fontSize: 11),
          ),
        ],
      ),
    ),
  ]);

  Widget _templateAction(
    String label,
    List<Map<String, Object?>> rows,
    void Function(Map<String, Object?>) onPick,
  ) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        style: MedicalRecordUi.button(context),
        onPressed:
            _busy
                ? null
                : () => _pickClinicalTemplate(
                  title: label,
                  rows: rows,
                  onPick: onPick,
                ),
        icon: const Icon(Icons.library_books_outlined, size: 18),
        label: Text(label),
      ),
    ),
  );

  Widget _diagnosisStep() => _page([
    _heading('诊断与治疗', '结合检查结果填写诊断，并制定本次治疗方案'),
    MedicalRecordCard(
      child: _field(
        controller: _diagnosisController,
        label: '诊断结论',
        hint: '填写明确的诊断结论',
        requiredField: true,
      ),
    ),
    MedicalRecordCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(
            controller: _treatmentPlanController,
            label: '治疗方案',
            hint: '填写治疗计划、步骤及后续安排',
            maxLines: 7,
            requiredField: true,
          ),
          _templateAction(
            '选择治疗方案模板',
            _treatmentTemplates,
            _applyTreatmentTemplate,
          ),
          const SizedBox(height: 8),
          const Text('模板应用前可预览全文，应用后将替换当前方案。', style: TextStyle(fontSize: 11)),
        ],
      ),
    ),
  ]);

  Widget _notesStep() => _page([
    _heading('注意事项与医嘱', '补充用药、护理和复诊安排，保存前核对病历摘要'),
    MedicalRecordCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(
            controller: _notesController,
            label: '注意事项和医嘱',
            hint: '填写注意事项、用药指导或复诊时间',
            maxLines: 8,
          ),
          _templateAction('选择医嘱模板', _notesTemplates, _applyNotesTemplate),
          const SizedBox(height: 8),
          const Text('医嘱模板将追加到已有内容末尾。', style: TextStyle(fontSize: 11)),
        ],
      ),
    ),
    MedicalRecordCard(
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text(
          '保存前核对',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '患者：${widget.patient.name}',
          style: const TextStyle(fontSize: 12),
        ),
        children: [
          _summary('病历编号', _recordNumberController.text),
          _summary('日期', DateFormat('yyyy-MM-dd').format(_date)),
          _summary('医生', _doctorName),
          _summary('主诉', _chiefComplaintController.text),
          _summary('现病史', _presentIllnessController.text),
          _summary('诊断', _diagnosisController.text),
          _summary('治疗方案', _treatmentPlanController.text),
          _summary('口腔检查', _oralExaminationController.text),
          _summary('医嘱', _notesController.text),
          _summary(
            '牙齿记录',
            _selectedDentalConditionDates.isEmpty
                ? '未关联'
                : _selectedDentalConditionDates
                    .map(DentalConditionIntegration.formatDateForDisplay)
                    .join('、'),
          ),
          _summary(
            '全身既往史',
            _joinSelection(
              _selectedSystemicDiseases,
              _customSystemicDiseaseController,
            ),
          ),
          _summary(
            '口腔既往史',
            _joinSelection(
              _selectedDentalDiseases,
              _customDentalDiseaseController,
            ),
          ),
          _summary(
            '过敏史',
            _joinSelection(_selectedAllergies, _customAllergyController),
          ),
        ],
      ),
    ),
  ]);

  Widget _summary(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 76,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value.trim().isEmpty ? '未填写' : value.trim(),
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
        ),
      ],
    ),
  );

  Widget _steps() {
    const labels = ['基本信息', '既往史', '牙科检查', '诊断治疗', '注意事项'];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              selected: _tabs.index == i,
              label: '${labels[i]}${_completedSteps.contains(i) ? '，已完成' : ''}',
              child: InkWell(
                onTap: _busy ? null : () => _tabs.animateTo(i),
                child: Container(
                  key: ValueKey('record-step-$i'),
                  padding: const EdgeInsets.fromLTRB(1, 8, 1, 10),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color:
                            _tabs.index == i
                                ? MedicalRecordUi.accent
                                : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor:
                            _completedSteps.contains(i) || _tabs.index == i
                                ? MedicalRecordUi.soft
                                : MedicalRecordUi.field,
                        child:
                            _completedSteps.contains(i)
                                ? Icon(
                                  Icons.check,
                                  key: ValueKey('record-step-complete-$i'),
                                  size: 15,
                                  color: MedicalRecordUi.accent,
                                )
                                : Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color:
                                        _tabs.index == i
                                            ? MedicalRecordUi.accent
                                            : Theme.of(context).hintColor,
                                  ),
                                ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        labels[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              _tabs.index == i
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                          color:
                              _tabs.index == i || _completedSteps.contains(i)
                                  ? MedicalRecordUi.accent
                                  : Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final controller in _textControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.patientTheme(Theme.of(context)),
    child: PopScope(
      canPop: !_busy && (!_dirty || _allowPop),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        backgroundColor: MedicalRecordUi.background,
        appBar: AppBar(
          centerTitle: false,
          backgroundColor: MedicalRecordUi.surface(context),
          surfaceTintColor: Colors.transparent,
          title: Text(widget.record == null ? '添加病历' : '编辑病历'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text(
                  '${_tabs.index + 1} / 5',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).hintColor,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Material(
              color: MedicalRecordUi.surface(context),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: MedicalRecordUi.soft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.person_outline,
                            size: 20,
                            color: MedicalRecordUi.accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.patient.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${widget.patient.gender} · ${widget.patient.age} 岁',
                                style: TextStyle(
                                  fontSize: 12,
                                  color:
                                      Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: MedicalRecordUi.border),
                  _steps(),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                physics: _busy ? const NeverScrollableScrollPhysics() : null,
                children: [
                  _basicInfoStep(),
                  _historyStep(),
                  _examStep(),
                  _diagnosisStep(),
                  _notesStep(),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: Material(
          color: MedicalRecordUi.surface(context),
          child: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: MedicalRecordUi.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: MedicalRecordUi.button(context),
                      onPressed:
                          _busy
                              ? null
                              : () {
                                if (_tabs.index == 0) {
                                  if (_dirty) {
                                    _confirmLeave();
                                  } else {
                                    Navigator.maybePop(context);
                                  }
                                } else {
                                  _tabs.animateTo(_tabs.index - 1);
                                }
                              },
                      child: Text(_tabs.index == 0 ? '取消' : '上一步'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: MedicalRecordUi.button(context, primary: true),
                      onPressed:
                          _busy
                              ? null
                              : () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                if (_tabs.index == 4) {
                                  _requestSave();
                                  return;
                                }
                                if (!_stepReady(_tabs.index)) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('请先补全本步骤的必填信息'),
                                    ),
                                  );
                                  return;
                                }
                                _tabs.animateTo(_tabs.index + 1);
                              },
                      child: Text(
                        _busy
                            ? '保存中…'
                            : _tabs.index == 4
                            ? '保存病历'
                            : '下一步',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
