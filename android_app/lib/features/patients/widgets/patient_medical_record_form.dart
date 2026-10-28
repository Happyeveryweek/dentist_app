import 'dart:convert';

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
import '../../medical_records/widgets/allergy_selection_widget.dart';
import '../../medical_records/widgets/disease_selection_widget.dart';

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
      if (!_tabs.indexIsChanging && mounted) setState(() {});
    });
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

  Future<void> _pickClinicalTemplate({
    required String title,
    required List<Map<String, Object?>> rows,
    required void Function(Map<String, Object?>) onPick,
  }) async {
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前没有文本模板，请先在 Windows 导入或维护')),
      );
      return;
    }
    final selected = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      builder:
          (context) => SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final row in rows)
                          ListTile(
                            title: Text(row['title'] as String? ?? ''),
                            subtitle: Text(
                              row['content'] as String? ?? '',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(context, row),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
    if (selected != null && mounted) onPick(selected);
  }

  Widget _sectionHeader(String title, String subtitle, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.primaryColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    int maxLines = 3,
    bool enabled = true,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled && !_busy,
      minLines: 1,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        border: const OutlineInputBorder(),
        alignLabelWithHint: maxLines > 1,
      ),
    );
  }

  Widget _basicInfoStep() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionHeader('基本信息', '填写病历编号、日期与主诉现病史', Icons.info_outline),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('病历日期'),
          subtitle: Text(DateFormat('yyyy-MM-dd').format(_date)),
          trailing: const Icon(Icons.calendar_today_outlined),
          onTap: _busy ? null : _pickDate,
        ),
        const SizedBox(height: 8),
        _field(
          controller: _recordNumberController,
          label: '病历编号',
          hint: '自动生成，可修改',
          icon: Icons.tag,
          maxLines: 1,
        ),
        const SizedBox(height: 8),
        InputDecorator(
          decoration: const InputDecoration(
            labelText: '接诊医生',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.person_outline),
          ),
          child: Text(_doctorName.isEmpty ? '未设置' : _doctorName),
        ),
        const SizedBox(height: 12),
        _field(
          controller: _chiefComplaintController,
          label: '主诉',
          hint: '患者主要不适或就诊原因',
          icon: Icons.record_voice_over_outlined,
          maxLines: 3,
        ),
        const SizedBox(height: 12),
        _field(
          controller: _presentIllnessController,
          label: '现病史',
          hint: '本次发病经过与相关情况',
          icon: Icons.timeline,
          maxLines: 5,
        ),
      ],
    );
  }

  Widget _historyStep() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionHeader('既往史和过敏史', '请选择患者的疾病史和过敏史', Icons.history_edu_rounded),
        if (!_templatesLoaded)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          DiseaseSelectionWidget(
            title: '全身疾病既往史',
            icon: Icons.health_and_safety_rounded,
            diseases: _systemicDiseaseOptions,
            selectedDiseases: _selectedSystemicDiseases,
            customController: _customSystemicDiseaseController,
            onSelectionChanged:
                (v) => setState(() => _selectedSystemicDiseases = v),
            hasEditPermission: !_busy,
          ),
          const SizedBox(height: 24),
          DiseaseSelectionWidget(
            title: '口腔疾病既往史',
            icon: Icons.medical_services_rounded,
            diseases: _dentalDiseaseOptions,
            selectedDiseases: _selectedDentalDiseases,
            customController: _customDentalDiseaseController,
            onSelectionChanged:
                (v) => setState(() => _selectedDentalDiseases = v),
            hasEditPermission: !_busy,
          ),
          const SizedBox(height: 24),
          AllergySelectionWidget(
            allergyOptions: _allergyOptions,
            selectedAllergies: _selectedAllergies,
            customController: _customAllergyController,
            templatesLoaded: _templatesLoaded,
            hasEditPermission: !_busy,
            onAllergyChanged: (v) => setState(() => _selectedAllergies = v),
          ),
        ],
      ],
    );
  }

  Widget _examStep() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionHeader(
          '牙科专业检查',
          '记录口腔检查结果并关联牙齿状况',
          Icons.medical_services_rounded,
        ),
        if (!_templatesLoaded)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          DiseaseSelectionWidget(
            title: '牙科疾病',
            icon: Icons.healing_rounded,
            diseases: _dentalDiseaseOptions,
            selectedDiseases: _selectedDentalDiseases,
            customController: _customDentalDiseaseController,
            onSelectionChanged:
                (v) => setState(() => _selectedDentalDiseases = v),
            hasEditPermission: !_busy,
            accentColor: AppTheme.secondaryColor,
          ),
        const SizedBox(height: 16),
        _field(
          controller: _oralExaminationController,
          label: '口腔检查记录',
          hint: '详细记录口腔检查发现的问题',
          icon: Icons.visibility_rounded,
          maxLines: 5,
        ),
        const SizedBox(height: 16),
        Text(
          '关联牙齿状况',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('无关联牙齿状况'),
          value: _selectedDentalConditionDates.isEmpty,
          onChanged:
              _busy
                  ? null
                  : (v) {
                    if (v == true) {
                      setState(() => _selectedDentalConditionDates.clear());
                    }
                  },
        ),
        if (_availableDentalConditionDates.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.warningColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text('该患者暂无牙齿状况记录'),
          )
        else
          ..._availableDentalConditionDates.map(
            (date) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '牙齿状况记录 - ${DentalConditionIntegration.formatDateForDisplay(date)}',
              ),
              value: _selectedDentalConditionDates.contains(date),
              onChanged:
                  _busy
                      ? null
                      : (v) {
                        setState(() {
                          if (v == true) {
                            _selectedDentalConditionDates.add(date);
                          } else {
                            _selectedDentalConditionDates.remove(date);
                          }
                        });
                      },
            ),
          ),
      ],
    );
  }

  Widget _diagnosisStep() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionHeader('诊断和治疗', '记录诊断结论和治疗方案', Icons.assignment_rounded),
        _field(
          controller: _diagnosisController,
          label: '诊断结论',
          hint: '根据检查结果给出明确的诊断',
          icon: Icons.assignment_turned_in_rounded,
          maxLines: 4,
        ),
        const SizedBox(height: 12),
        _field(
          controller: _treatmentPlanController,
          label: '治疗方案',
          hint: '详细描述治疗计划和步骤',
          icon: Icons.healing_rounded,
          maxLines: 5,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed:
                _busy
                    ? null
                    : () => _pickClinicalTemplate(
                      title: '选择治疗方案模板',
                      rows: _treatmentTemplates,
                      onPick: _applyTreatmentTemplate,
                    ),
            icon: const Icon(Icons.playlist_add_check),
            label: const Text('选择治疗方案模板'),
          ),
        ),
      ],
    );
  }

  Widget _notesStep() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionHeader('注意事项和医嘱', '记录特殊注意事项和医嘱', Icons.note_add_rounded),
        _field(
          controller: _notesController,
          label: '注意事项和医嘱',
          hint: '记录患者需要注意的事项、用药指导、复诊安排等',
          icon: Icons.note_rounded,
          maxLines: 6,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed:
                _busy
                    ? null
                    : () => _pickClinicalTemplate(
                      title: '选择医嘱模板',
                      rows: _notesTemplates,
                      onPick: _applyNotesTemplate,
                    ),
            icon: const Icon(Icons.playlist_add),
            label: const Text('选择医嘱模板'),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '病历摘要',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 8),
                _summary('病历编号', _recordNumberController.text),
                _summary('日期', DateFormat('yyyy-MM-dd').format(_date)),
                _summary('医生', _doctorName),
                _summary('主诉', _chiefComplaintController.text),
                _summary('诊断', _diagnosisController.text),
                _summary(
                  '牙齿状况',
                  _selectedDentalConditionDates.isEmpty
                      ? '无'
                      : _selectedDentalConditionDates.join(', '),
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
        ),
      ],
    );
  }

  Widget _summary(String label, String value) {
    final text = value.trim().isEmpty ? '—' : value.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    _recordNumberController.dispose();
    _chiefComplaintController.dispose();
    _presentIllnessController.dispose();
    _oralExaminationController.dispose();
    _diagnosisController.dispose();
    _treatmentPlanController.dispose();
    _notesController.dispose();
    _customSystemicDiseaseController.dispose();
    _customDentalDiseaseController.dispose();
    _customAllergyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.record == null ? '添加病历' : '编辑病历'),
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabs: const [
              Tab(text: '基本信息'),
              Tab(text: '既往史'),
              Tab(text: '牙科检查'),
              Tab(text: '诊断治疗'),
              Tab(text: '注意事项'),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _basicInfoStep(),
            _historyStep(),
            _examStep(),
            _diagnosisStep(),
            _notesStep(),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                if (_tabs.index > 0)
                  OutlinedButton(
                    onPressed:
                        _busy ? null : () => _tabs.animateTo(_tabs.index - 1),
                    child: const Text('上一步'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed:
                      _busy
                          ? null
                          : () {
                            if (_tabs.index < 4) {
                              _tabs.animateTo(_tabs.index + 1);
                            } else {
                              _save();
                            }
                          },
                  child: Text(
                    _busy ? '保存中…' : (_tabs.index < 4 ? '下一步' : '保存'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
