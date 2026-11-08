import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient.dart';
import '../../../models/patient_medical_record.dart';
import '../../../models/medical_record_template.dart';
import '../../../providers/medical_record_provider.dart';
import '../../../providers/user_provider.dart';
import '../../../services/medical_template_service.dart';
import '../../../utils/dental_condition_integration.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';
import './medical_record_form_date_field.dart';
import './medical_record_summary_item.dart';
import './disease_selection_widget.dart';
import './allergy_selection_widget.dart';
import './dental_disease_selection_widget.dart';
import './template_selection_widget.dart';
import './info_display_widgets.dart';
import '../../../utils/log_manager.dart';

Future<PatientMedicalRecord?> showMedicalRecordFormDialog({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final userProvider = context.read<UserProvider>();
  final medicalRecordProvider = context.read<MedicalRecordProvider>();
  return showDialog<PatientMedicalRecord>(
    context: context,
    barrierDismissible: false,
    builder: (context) => MultiProvider(
      providers: [
        ChangeNotifierProvider<UserProvider>.value(value: userProvider),
        ChangeNotifierProvider<MedicalRecordProvider>.value(
            value: medicalRecordProvider),
      ],
      child: Builder(builder: builder),
    ),
  );
}

/// 病历表单对话框 - 分步骤表单
class MedicalRecordFormDialog extends StatefulWidget {
  final Patient patient;
  final PatientMedicalRecord? medicalRecord; // 编辑模式时传入
  final Future<void> Function(PatientMedicalRecord) onSave;

  const MedicalRecordFormDialog({
    Key? key,
    required this.patient,
    this.medicalRecord,
    required this.onSave,
  }) : super(key: key);

  @override
  State<MedicalRecordFormDialog> createState() =>
      _MedicalRecordFormDialogState();
}

class _MedicalRecordFormDialogState extends State<MedicalRecordFormDialog>
    with TickerProviderStateMixin, ReplicaFormMixin<MedicalRecordFormDialog> {
  late TabController _tabController;
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;

  // 表单控制器
  final TextEditingController _recordNumberController = TextEditingController();
  final TextEditingController _chiefComplaintController =
      TextEditingController();
  final TextEditingController _presentIllnessController =
      TextEditingController();
  final TextEditingController _pastMedicalHistoryController =
      TextEditingController();
  final TextEditingController _pastDentalHistoryController =
      TextEditingController();
  final TextEditingController _allergyHistoryController =
      TextEditingController();
  final TextEditingController _oralExaminationController =
      TextEditingController();
  final TextEditingController _diagnosisController = TextEditingController();
  final TextEditingController _treatmentPlanController =
      TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  // 表单数据
  DateTime _recordDate = DateTime.now();
  String _doctorName = '';
  Set<String> _selectedDentalConditionDates = {};

  // 疾病选择状态
  Set<String> _selectedSystemicDiseases = {};
  Set<String> _selectedDentalDiseases = {};
  Set<String> _selectedAllergies = {};

  // 模板数据缓存
  Map<String, List<String>> _dentalDiseaseOptions = {};
  Map<String, List<String>> _systemicDiseaseOptions = {};
  Map<String, List<String>> _allergyOptions = {};
  bool _templatesLoaded = false;

  // 自定义输入
  final TextEditingController _customSystemicDiseaseController =
      TextEditingController();
  final TextEditingController _customDentalDiseaseController =
      TextEditingController();
  final TextEditingController _customAllergyController =
      TextEditingController();

  // 牙齿状况相关
  List<String> _availableDentalConditionDates = [];

  // 模板选中状态追踪
  final Set<String> _selectedTreatmentTemplates = {};
  final Set<String> _selectedNotesTemplates = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _tabController.addListener(() {
      if (mounted && !_tabController.indexIsChanging) {
        setState(() {});
      }
    });
    _initializeForm();
    _loadDentalConditionDates();

    // Load local templates first, then capture edit baseline (avoid cache_v1 lock)
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadTemplateData();
      if (!mounted) return;
      final initialReplicaRow = widget.medicalRecord;
      initializeReplicaEdit(displayedRows: {
        if (initialReplicaRow != null && initialReplicaRow.id != null)
          "patient_medical_records:${initialReplicaRow.id}":
              initialReplicaRow.toMap(),
      });
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _recordNumberController.dispose();
    _chiefComplaintController.dispose();
    _presentIllnessController.dispose();
    _pastMedicalHistoryController.dispose();
    _pastDentalHistoryController.dispose();
    _allergyHistoryController.dispose();
    _oralExaminationController.dispose();
    _diagnosisController.dispose();
    _treatmentPlanController.dispose();
    _notesController.dispose();
    _customSystemicDiseaseController.dispose();
    _customDentalDiseaseController.dispose();
    _customAllergyController.dispose();
    super.dispose();
  }

  /// 检查当前用户是否有权限编辑病历
  bool _hasEditPermission() {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final currentUser = userProvider.currentUser;

    if (currentUser == null) return false;

    // 管理员拥有所有权限
    if (currentUser.role == 'admin') return true;

    // 新建病历时，所有医生都有权限
    final medicalRecord = widget.medicalRecord;
    if (medicalRecord == null) return true;

    // 编辑现有病历时，检查是否是自己创建的
    final createdByDoctor =
        medicalRecord.createdByDoctor ?? medicalRecord.doctorName;
    return createdByDoctor == currentUser.doctor;
  }

  void _initializeForm() {
    // 设置默认医生
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    _doctorName = userProvider.currentUser?.doctor ??
        userProvider.currentUser?.username ??
        '';

    final medicalRecord = widget.medicalRecord;
    if (medicalRecord != null) {
      // 编辑模式 - 填充现有数据
      _recordNumberController.text = medicalRecord.recordNumber;
      _recordDate = medicalRecord.recordDate;
      _chiefComplaintController.text = medicalRecord.chiefComplaint;
      _presentIllnessController.text = medicalRecord.presentIllness;
      _pastMedicalHistoryController.text = medicalRecord.pastMedicalHistory;
      _pastDentalHistoryController.text = medicalRecord.pastDentalHistory;
      _allergyHistoryController.text = medicalRecord.allergyHistory;

      // 解析现有的疾病选择（在模板数据加载完成后进行）
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _parseExistingDiseaseSelections(medicalRecord);
        _restoreTemplateSelections(medicalRecord);
      });
      _oralExaminationController.text = medicalRecord.oralExamination;
      _diagnosisController.text = medicalRecord.diagnosis;
      _treatmentPlanController.text = medicalRecord.treatmentPlan;
      _notesController.text = medicalRecord.notes;
      _doctorName = medicalRecord.doctorName;
      // 解析多选的牙齿状况日期
      final selectedDentalConditionDate =
          medicalRecord.selectedDentalConditionDate;
      if (selectedDentalConditionDate != null &&
          selectedDentalConditionDate.isNotEmpty) {
        try {
          // 尝试解析为JSON数组
          final List<dynamic> dates = jsonDecode(selectedDentalConditionDate);
          _selectedDentalConditionDates =
              dates.map((date) => date.toString()).toSet();
        } catch (e) {
          // 如果解析失败，可能是旧的单选格式，直接添加
          _selectedDentalConditionDates = {selectedDentalConditionDate};
        }
      }
    } else {
      // 新建模式 - 生成病历编号
      _generateRecordNumber();
    }

    // 注意：模板数据的加载移到了initState的postFrameCallback中
  }

  /// 加载模板数据
  Future<void> _loadTemplateData() async {
    try {
      final provider =
          Provider.of<MedicalRecordProvider>(context, listen: false);
      // Prefer local/memory cache; one full read then split by category
      final all = await provider.getAllTemplates();
      final futures = [
        all[MedicalRecordTemplateCategory.dentalDisease] ??
            const <MedicalRecordTemplate>[],
        all[MedicalRecordTemplateCategory.systemicDisease] ??
            const <MedicalRecordTemplate>[],
        all[MedicalRecordTemplateCategory.allergy] ??
            const <MedicalRecordTemplate>[],
      ];

      // 将模板数据转换为疾病选项格式
      final dentalOptions = _convertTemplatesToOptions(futures[0]);
      final systemicOptions = _convertTemplatesToOptions(futures[1]);
      final allergyOptions = _convertTemplatesToOptions(futures[2]);

      setState(() {
        _dentalDiseaseOptions = dentalOptions;
        _systemicDiseaseOptions = systemicOptions;
        _allergyOptions = allergyOptions;
        _templatesLoaded = true;
      });

      // 如果是编辑模式，解析现有的疾病选择
      final medicalRecord = widget.medicalRecord;
      if (medicalRecord != null) {
        _parseExistingDiseaseSelections(medicalRecord);
      }
    } catch (e) {
      LogManager.e('MedicalRecordFormDialog', '加载模板数据失败', error: e);
      // 如果加载失败，使用空数据，提示用户初始化模板数据
      setState(() {
        _dentalDiseaseOptions = {};
        _systemicDiseaseOptions = {};
        _allergyOptions = {};
        _templatesLoaded = true;
      });

      // 显示提示信息
      if (mounted) {
        AppToastManager.showError(
          context,
          message: '病历模板数据未初始化，请先在病历管理中初始化模板数据',
          duration: const Duration(seconds: 4),
        );
      }
    }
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
        final dentalData =
            DentalConditionIntegration.parseDentalCondition(dentalCondition);
        _availableDentalConditionDates =
            DentalConditionIntegration.getAvailableDates(dentalData);
      }
    } catch (e) {
      LogManager.e('MedicalRecordFormDialog', '加载牙齿状况日期失败', error: e);
    }
  }

  /// 将模板数据转换为疾病选项格式
  Map<String, List<String>> _convertTemplatesToOptions(
      List<MedicalRecordTemplate> templates) {
    final Map<String, List<String>> options = {};

    for (final template in templates) {
      if (template.isMainType) {
        // 主疾病类型
        if (!options.containsKey(template.name)) {
          options[template.name] = [];
        }
      } else {
        // 子类型
        final parentName = template.parentName;
        if (parentName == null) continue;
        if (!options.containsKey(parentName)) {
          options[parentName] = [];
        }
        options[parentName]?.add(template.name);
      }
    }

    return options;
  }

  /// 解析现有病历中的疾病选择
  void _parseExistingDiseaseSelections(PatientMedicalRecord record) {
    if (!_templatesLoaded) {
      // 如果模板数据还没加载完成，延迟执行
      Future.delayed(const Duration(milliseconds: 500), () {
        _parseExistingDiseaseSelections(record);
      });
      return;
    }

    // 解析全身疾病既往史
    if (record.pastMedicalHistory.isNotEmpty) {
      final diseases = record.pastMedicalHistory
          .split(';')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final validDiseases = <String>{};

      for (final disease in diseases) {
        if (disease.startsWith('其他:')) {
          // 处理自定义疾病
          final customDisease = disease.substring(3).trim();
          _customSystemicDiseaseController.text = customDisease;
        } else {
          // 检查是否在当前模板数据中存在
          if (_isDiseaseInOptions(disease, _systemicDiseaseOptions)) {
            validDiseases.add(disease);
          }
        }
      }

      setState(() {
        _selectedSystemicDiseases = validDiseases;
      });
    }

    // 解析口腔疾病既往史
    if (record.pastDentalHistory.isNotEmpty) {
      final diseases = record.pastDentalHistory
          .split(';')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final validDiseases = <String>{};

      for (final disease in diseases) {
        if (disease.startsWith('其他:')) {
          // 处理自定义疾病
          final customDisease = disease.substring(3).trim();
          _customDentalDiseaseController.text = customDisease;
        } else {
          // 检查是否在当前模板数据中存在
          if (_isDiseaseInOptions(disease, _dentalDiseaseOptions)) {
            validDiseases.add(disease);
          }
        }
      }

      setState(() {
        _selectedDentalDiseases = validDiseases;
      });
    }

    // 解析过敏史
    if (record.allergyHistory.isNotEmpty) {
      final allergies = record.allergyHistory
          .split(';')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final validAllergies = <String>{};

      for (final allergy in allergies) {
        if (allergy.startsWith('其他:')) {
          // 处理自定义过敏
          final customAllergy = allergy.substring(3).trim();
          _customAllergyController.text = customAllergy;
        } else {
          // 检查是否在当前模板数据中存在
          if (_isDiseaseInOptions(allergy, _allergyOptions)) {
            validAllergies.add(allergy);
          }
        }
      }

      setState(() {
        _selectedAllergies = validAllergies;
      });
    }
  }

  /// 检查疾病是否在选项中存在
  bool _isDiseaseInOptions(String disease, Map<String, List<String>> options) {
    // 检查是否是主类型
    if (options.containsKey(disease)) {
      return true;
    }

    // 检查是否是子类型（格式：主类型 - 子类型）
    for (final entry in options.entries) {
      final mainType = entry.key;
      final subTypes = entry.value;

      if (disease == mainType) {
        return true;
      }

      if (disease.startsWith('$mainType - ')) {
        final subType = disease.substring('$mainType - '.length);
        return subTypes.contains(subType);
      }
    }

    return false;
  }

  /// 恢复模板选中状态（编辑模式）
  Future<void> _restoreTemplateSelections(PatientMedicalRecord record) async {
    // 获取治疗方案模板
    final treatmentTemplates =
        await MedicalTemplateService.getTreatmentTemplates();
    final defaultTreatmentTemplates = [
      {'title': '洁牙治疗', 'content': '1. 超声波洁牙\n2. 抛光处理\n3. 氟化物涂布\n4. 口腔卫生指导'},
      {
        'title': '充填治疗',
        'content': '1. 局部麻醉\n2. 去除龋坏组织\n3. 窝洞预备\n4. 充填材料填充\n5. 形态调整和抛光'
      },
      {
        'title': '根管治疗',
        'content': '1. 开髓引流\n2. 根管预备\n3. 根管消毒\n4. 根管充填\n5. 冠部修复'
      },
      {
        'title': '牙周治疗',
        'content': '1. 龈上洁治\n2. 龈下刮治\n3. 根面平整\n4. 局部药物治疗\n5. 维护期治疗'
      },
      {
        'title': '拔牙术',
        'content': '1. 术前检查\n2. 局部麻醉\n3. 牙齿拔除\n4. 创口处理\n5. 术后护理指导'
      },
    ];

    final treatmentList = treatmentTemplates.isEmpty
        ? defaultTreatmentTemplates
        : treatmentTemplates
            .map((t) => {'title': t.title, 'content': t.content})
            .toList();

    // 比对治疗方案内容，恢复选中状态
    final treatmentPlan = record.treatmentPlan.trim();
    if (treatmentPlan.isNotEmpty) {
      for (final template in treatmentList) {
        final templateContent = template['content'];
        final templateTitle = template['title'];
        if (templateContent != null &&
            templateContent.trim() == treatmentPlan &&
            templateTitle != null) {
          setState(() {
            _selectedTreatmentTemplates.add(templateTitle);
          });
          break;
        }
      }
    }

    // 获取注意事项模板
    final notesTemplates = await MedicalTemplateService.getNotesTemplates();
    final defaultNotesTemplates = [
      {
        'title': '术后护理',
        'content': '1. 术后2小时内禁食\n2. 24小时内避免刷牙漱口\n3. 避免用患侧咀嚼\n4. 如有异常及时复诊'
      },
      {
        'title': '用药指导',
        'content': '1. 按时服用抗生素\n2. 疼痛时可服用止痛药\n3. 注意药物过敏反应\n4. 完成整个疗程'
      },
      {
        'title': '口腔卫生',
        'content': '1. 早晚刷牙，饭后漱口\n2. 使用软毛牙刷\n3. 配合使用牙线\n4. 定期口腔检查'
      },
      {
        'title': '复诊安排',
        'content': '1. 一周后复查\n2. 观察愈合情况\n3. 必要时调整治疗方案\n4. 长期随访观察'
      },
      {
        'title': '饮食建议',
        'content': '1. 避免过硬食物\n2. 减少甜食摄入\n3. 多吃富含维生素食物\n4. 充足饮水'
      },
    ];

    final notesList = notesTemplates.isEmpty
        ? defaultNotesTemplates
        : notesTemplates
            .map((t) => {'title': t.title, 'content': t.content})
            .toList();

    // 比对注意事项内容，恢复选中状态
    final notes = record.notes.trim();
    if (notes.isNotEmpty) {
      final noteSections = notes.split('\n\n');
      for (final template in notesList) {
        final templateContent = template['content'];
        final templateTitle = template['title'];
        if (templateContent == null || templateTitle == null) continue;
        // 检查是否包含该模板内容
        if (noteSections
            .any((section) => section.trim() == templateContent.trim())) {
          setState(() {
            _selectedNotesTemplates.add(templateTitle);
          });
        }
      }
    }
  }

  static const _stepLabels = ['主诉', '既往史', '检查', '诊治', '医嘱'];

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.medicalRecord != null;
    return ThemedDialogShell(
      width: 760,
      maxHeight: MediaQuery.of(context).size.height * 0.92,
      header: ThemedDialogHeader(
        icon: isEditing ? Icons.edit_rounded : Icons.description_outlined,
        title: isEditing ? '编辑病历' : '新建病历',
        subtitle: isEditing ? '患者详情进入 · 五步流程重设计' : '患者详情进入 · 五步流程重设计',
        badge: isEditing ? '编辑' : '新建',
        onClose: () => Navigator.of(context).pop(),
      ),
      body: Column(
        children: [
          Expanded(
            child: _buildTabBarView(),
          ),
        ],
      ),
      footer: _buildActionButtons(),
    );
  }

  void _handleNextOrSave() {
    if (_tabController.index == 4) {
      _saveMedicalRecord();
    } else {
      _tabController.animateTo(_tabController.index + 1);
    }
  }

  Future<void> _saveMedicalRecord() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    // 显式校验所有必填字段，避免跨 Tab 切换后 FormState 不可靠导致误判
    String? errorMessage;
    int? errorTabIndex;

    if (_recordNumberController.text.trim().isEmpty) {
      errorMessage = '请输入病历编号';
      errorTabIndex = 0;
    } else if (_chiefComplaintController.text.trim().isEmpty) {
      errorMessage = '请输入主诉';
      errorTabIndex = 0;
    } else if (_presentIllnessController.text.trim().isEmpty) {
      errorMessage = '请输入现病史';
      errorTabIndex = 0;
    } else if (_diagnosisController.text.trim().isEmpty) {
      errorMessage = '请输入诊断结论';
      errorTabIndex = 3;
    } else if (_treatmentPlanController.text.trim().isEmpty) {
      errorMessage = '请输入治疗方案';
      errorTabIndex = 3;
    }

    if (errorMessage != null) {
      LogManager.e('MedicalRecordFormDialog',
          '_saveMedicalRecord: 表单验证失败 - $errorMessage');
      AppToastManager.showError(
        context,
        message: errorMessage,
        duration: const Duration(seconds: 3),
      );
      _tabController.animateTo(errorTabIndex ?? 0);
      return;
    }

    // 验证患者ID
    final patientId = widget.patient.id;
    if (patientId == null ||
        patientId == 0 ||
        (patientId < 0 && boundReplicaSession == null)) {
      AppToastManager.showError(
        context,
        message: '患者信息无效，无法保存病历',
        duration: const Duration(seconds: 3),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final record = PatientMedicalRecord(
        id: widget.medicalRecord?.id,
        patientId: patientId,
        recordNumber: _recordNumberController.text,
        recordDate: _recordDate,
        createdAt: widget.medicalRecord?.createdAt,
        createdByDoctor: widget.medicalRecord?.createdByDoctor,
        chiefComplaint: _chiefComplaintController.text,
        presentIllness: _presentIllnessController.text,
        pastMedicalHistory: _buildPastMedicalHistoryText(),
        pastDentalHistory: _buildPastDentalHistoryText(),
        allergyHistory: _buildAllergyHistoryText(),
        oralExamination: _oralExaminationController.text,
        diagnosis: _diagnosisController.text,
        treatmentPlan: _treatmentPlanController.text,
        notes: _notesController.text,
        doctorName: _doctorName,
        selectedDentalConditionDate: _selectedDentalConditionDates.isEmpty
            ? null
            : jsonEncode(_selectedDentalConditionDates.toList()),
      );

      await widget.onSave(record);

      // 注意：不在这里关闭对话框，由onSave回调决定是否关闭
    } catch (e) {
      LogManager.e('MedicalRecordFormDialog', '_saveMedicalRecord: 保存失败',
          error: e);
      if (!mounted) return;
      AppToastManager.showError(
        context,
        message: '保存失败: $e',
        duration: const Duration(seconds: 4),
      );
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  String _buildPastMedicalHistoryText() {
    final List<String> items = [];
    items.addAll(_selectedSystemicDiseases);
    if (_customSystemicDiseaseController.text.isNotEmpty) {
      items.add('其他: ${_customSystemicDiseaseController.text}');
    }
    return items.join('; ');
  }

  String _buildPastDentalHistoryText() {
    final List<String> items = [];
    items.addAll(_selectedDentalDiseases);
    if (_customDentalDiseaseController.text.isNotEmpty) {
      items.add('其他: ${_customDentalDiseaseController.text}');
    }
    return items.join('; ');
  }

  String _buildAllergyHistoryText() {
    final List<String> items = [];
    items.addAll(_selectedAllergies);
    if (_customAllergyController.text.isNotEmpty) {
      items.add('其他: ${_customAllergyController.text}');
    }
    return items.join('; ');
  }

  // 辅助方法

  /// 构建输入字段（单层外框，对齐 proto）
  Widget _buildInputField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    int maxLines = 1,
    bool enabled = true,
    bool readOnly = false,
    String? Function(String?)? validator,
  }) {
    return ThemedDialogLabeledField(
      label: label,
      icon: icon,
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        enabled: enabled,
        readOnly: readOnly,
        validator: validator,
        style: TextStyle(
          fontSize: 13,
          height: 1.35,
          color: context.colors.onSurface,
        ),
        decoration: ThemedDialogLabeledField.decoration(
          context,
          hint: hint,
        ),
      ),
    );
  }

  /// 构建日期字段
  Widget _buildDateField({
    required String label,
    required DateTime value,
    required Function(DateTime) onChanged,
  }) {
    return MedicalRecordFormDateField(
      label: label,
      value: value,
      onChanged: onChanged,
      enabled: _hasEditPermission(),
    );
  }

  /// 构建摘要项
  Widget _buildSummaryItem(String label, String value) {
    return MedicalRecordSummaryItem(
      label: label,
      value: value,
    );
  }

  Widget _buildPatientIdentity() {
    final patient = widget.patient;
    final tokens = context.tokens;
    final phone = patient.mainPhone;
    final masked = phone.length >= 7
        ? '${phone.substring(0, 3)}****${phone.substring(phone.length - 4)}'
        : phone;
    final mrn = patient.medicalRecordNumber?.toString() ?? '';
    final firstVisit = DateFormat('yyyy-MM-dd').format(patient.firstVisitDate);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.10),
            tokens.secondaryAccent.withValues(alpha: 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
            ),
            child: Text(
              patient.name.isNotEmpty
                  ? String.fromCharCodes(patient.name.runes.take(1))
                  : '?',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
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
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (mrn.isNotEmpty) '病历号 $mrn',
                    if (masked.isNotEmpty) '电话 $masked',
                    if (widget.medicalRecord != null) '编辑既有记录',
                  ].join(' · '),
                  style: TextStyle(fontSize: 11, color: tokens.textMuted),
                ),
              ],
            ),
          ),
          if (widget.medicalRecord != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.primaryAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _hasEditPermission() ? '可编辑' : '只读',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.primaryAccent,
                ),
              ),
            )
          else
            Text(
              [
                if (firstVisit.isNotEmpty) '首诊 $firstVisit',
                if (_doctorName.isNotEmpty) '医生 $_doctorName',
              ].join('\n'),
              textAlign: TextAlign.right,
              style: TextStyle(
                  fontSize: 11, color: tokens.textMuted, height: 1.35),
            ),
        ],
      ),
    );
  }

  /// 构建标签视图（身份条 + 步骤轨 + 内容）
  Widget _buildTabBarView() {
    return Column(
      children: [
        if (!_hasEditPermission() && widget.medicalRecord != null)
          _buildPermissionWarning(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              children: [
                _buildPatientIdentity(),
                const SizedBox(height: 12),
                ThemedDialogStepper(
                  currentIndex: _tabController.index,
                  labels: _stepLabels,
                  onStepTap: (i) => _tabController.animateTo(i),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildBasicInfoStep(),
                      _buildMedicalHistoryStep(),
                      _buildDentalExaminationStep(),
                      _buildDiagnosisTreatmentStep(),
                      _buildNotesStep(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 构建权限警告
  Widget _buildPermissionWarning() {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.tokens.warningContainer,
        border:
            Border.all(color: context.tokens.warning.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_rounded,
            color: context.tokens.warning,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '您只能查看此病历记录，无法编辑。只有创建医生和管理员可以编辑病历。',
              style: TextStyle(
                color: context.tokens.warning,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 构建操作按钮（右对齐：上一步 / 取消 / 下一步|保存）
  Widget _buildActionButtons() {
    final tokens = context.tokens;
    final index = _tabController.index;
    final isLast = index == 4;
    final canSave = !(isLast && !_hasEditPermission());
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.divider)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.cardBackground,
            tokens.mutedBackground.withValues(alpha: 0.55),
          ],
        ),
      ),
      child: Row(
        children: [
          const Spacer(),
          if (index > 0) ...[
            TextButton(
              onPressed:
                  _isLoading ? null : () => _tabController.animateTo(index - 1),
              style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                minimumSize: const Size(0, 34),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: tokens.border),
                ),
                foregroundColor: context.colors.onSurface,
              ),
              child: const Text(
                '上一步',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
          ],
          TextButton(
            onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(0, 34),
              backgroundColor: tokens.primaryAccent.withValues(alpha: 0.12),
              foregroundColor: tokens.primaryAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              '取消',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: (_isLoading || !canSave) ? null : _handleNextOrSave,
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.primaryAccent,
              foregroundColor: tokens.cardBackground,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: _isLoading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        tokens.cardBackground,
                      ),
                    ),
                  )
                : Text(
                    isLast ? '保存' : '下一步',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDentalConditionSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.grid_view_rounded,
              size: 18,
              color: context.tokens.secondaryAccent,
            ),
            const SizedBox(width: 8),
            Text(
              '关联牙齿状况',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: context.colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '选择与此病历相关的牙齿状况记录日期',
          style: TextStyle(
            fontSize: 14,
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.tokens.secondaryAccent.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: context.tokens.secondaryAccent.withValues(alpha: 0.3),
              width: 1,
            ),
          ),
          child: Column(
            children: [
              _buildDentalConditionOption(
                title: '无关联牙齿状况',
                value: _selectedDentalConditionDates.isEmpty,
                onChanged: _hasEditPermission()
                    ? (value) {
                        setState(() {
                          if (value) {
                            _selectedDentalConditionDates.clear();
                          }
                        });
                      }
                    : null,
              ),
              if (_availableDentalConditionDates.isNotEmpty) ...[
                const Divider(),
                ..._availableDentalConditionDates.map(
                  (date) => _buildDentalConditionOption(
                    title: '牙齿状况记录 - $date',
                    value: _selectedDentalConditionDates.contains(date),
                    onChanged: _hasEditPermission()
                        ? (value) {
                            setState(() {
                              if (value) {
                                _selectedDentalConditionDates.add(date);
                              } else {
                                _selectedDentalConditionDates.remove(date);
                              }
                            });
                          }
                        : null,
                  ),
                ),
              ] else ...[
                const Divider(),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.tokens.warningContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: context.tokens.warning,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '该患者暂无牙齿状况记录',
                          style: TextStyle(
                            color: context.tokens.warning,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDentalConditionOption({
    required String title,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    final isEnabled = onChanged != null;

    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: isEnabled ? () => onChanged(!value) : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Checkbox(
              value: value,
              onChanged:
                  isEnabled ? (checked) => onChanged(checked ?? false) : null,
              activeColor: context.tokens.secondaryAccent,
            ),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  color: isEnabled
                      ? context.colors.onSurface
                      : context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建基本信息步骤
  Widget _buildBasicInfoStep() {
    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: ThemedDialogSection(
          icon: Icons.description_outlined,
          title: '主诉与现病史',
          hint: '步骤 1 / 5',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildInputField(
                controller: _chiefComplaintController,
                label: '主诉',
                hint: '患者主要症状和就诊原因',
                icon: Icons.record_voice_over_rounded,
                maxLines: 3,
                enabled: _hasEditPermission(),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return '请输入主诉';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              _buildInputField(
                controller: _presentIllnessController,
                label: '现病史',
                hint: '发生、发展过程 · 时间 / 性质 / 程度',
                enabled: _hasEditPermission(),
                icon: Icons.history_rounded,
                maxLines: 5,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return '请输入现病史';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _buildDateField(
                      label: '病历日期',
                      value: _recordDate,
                      onChanged: (date) {
                        setState(() => _recordDate = date);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildInputField(
                      controller: _recordNumberController,
                      label: '病历编号（自动生成）',
                      hint: '自动生成',
                      icon: Icons.tag_rounded,
                      enabled: _hasEditPermission(),
                      readOnly: true,
                    ),
                  ),
                ],
              ),
              const ThemedDialogTip(
                '主诉宜简明；现病史写清时间、性质与程度，便于后续诊治对照。',
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建既往史步骤
  Widget _buildMedicalHistoryStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: ThemedDialogSection(
        icon: Icons.history_edu_rounded,
        title: '既往史与过敏史',
        hint: '步骤 2 / 5',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 全身疾病既往史
            _templatesLoaded
                ? DiseaseSelectionWidget(
                    title: '全身疾病既往史',
                    icon: Icons.health_and_safety_rounded,
                    diseases: _systemicDiseaseOptions,
                    selectedDiseases: _selectedSystemicDiseases,
                    customController: _customSystemicDiseaseController,
                    onSelectionChanged: (selected) {
                      setState(() {
                        _selectedSystemicDiseases = selected;
                      });
                    },
                    hasEditPermission: _hasEditPermission(),
                    buildInputField: ({
                      required TextEditingController controller,
                      required String label,
                      required String hint,
                      required IconData icon,
                      int maxLines = 1,
                      bool enabled = true,
                      String? Function(String?)? validator,
                    }) {
                      return _buildInputField(
                        controller: controller,
                        label: label,
                        hint: hint,
                        icon: icon,
                        maxLines: maxLines,
                        enabled: enabled,
                        validator: validator,
                      );
                    },
                  )
                : const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 32),

            // 口腔疾病既往史
            _templatesLoaded
                ? DiseaseSelectionWidget(
                    title: '口腔疾病既往史',
                    icon: Icons.medical_services_rounded,
                    diseases: _dentalDiseaseOptions,
                    selectedDiseases: _selectedDentalDiseases,
                    customController: _customDentalDiseaseController,
                    onSelectionChanged: (selected) {
                      setState(() {
                        _selectedDentalDiseases = selected;
                      });
                    },
                    hasEditPermission: _hasEditPermission(),
                    buildInputField: ({
                      required TextEditingController controller,
                      required String label,
                      required String hint,
                      required IconData icon,
                      int maxLines = 1,
                      bool enabled = true,
                      String? Function(String?)? validator,
                    }) {
                      return _buildInputField(
                        controller: controller,
                        label: label,
                        hint: hint,
                        icon: icon,
                        maxLines: maxLines,
                        enabled: enabled,
                        validator: validator,
                      );
                    },
                  )
                : const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 32),

            // 过敏史
            AllergySelectionWidget(
              allergyOptions: _allergyOptions,
              selectedAllergies: _selectedAllergies,
              customController: _customAllergyController,
              templatesLoaded: _templatesLoaded,
              hasEditPermission: _hasEditPermission(),
              onAllergyChanged: (selected) {
                setState(() {
                  _selectedAllergies = selected;
                });
              },
              buildInputField: ({
                required TextEditingController controller,
                required String label,
                required String hint,
                required IconData icon,
                int maxLines = 1,
                bool enabled = true,
                String? Function(String?)? validator,
              }) {
                return _buildInputField(
                  controller: controller,
                  label: label,
                  hint: hint,
                  icon: icon,
                  maxLines: maxLines,
                  enabled: enabled,
                  validator: validator,
                );
              },
            ),
            const SizedBox(height: 32),

            const ThemedDialogTip(
              '请仔细询问患者的疾病史和过敏史，这对制定治疗方案非常重要。',
            ),
          ],
        ),
      ),
    );
  }

  /// 构建牙科检查步骤
  Widget _buildDentalExaminationStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: ThemedDialogSection(
        icon: Icons.medical_services_outlined,
        title: '牙科检查',
        hint: '步骤 3 / 5',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 牙科疾病选择
            DentalDiseaseSelectionWidget(
              dentalDiseaseOptions: _dentalDiseaseOptions,
              selectedDentalDiseases: _selectedDentalDiseases,
              customController: _customDentalDiseaseController,
              templatesLoaded: _templatesLoaded,
              hasEditPermission: _hasEditPermission(),
              onSelectionChanged: (selected) {
                setState(() {
                  _selectedDentalDiseases = selected;
                });
              },
              buildInputField: ({
                required TextEditingController controller,
                required String label,
                required String hint,
                required IconData icon,
                int maxLines = 1,
                bool enabled = true,
                String? Function(String?)? validator,
              }) {
                return _buildInputField(
                  controller: controller,
                  label: label,
                  hint: hint,
                  icon: icon,
                  maxLines: maxLines,
                  enabled: enabled,
                  validator: validator,
                );
              },
            ),
            const SizedBox(height: 32),

            // 口腔检查记录
            _buildInputField(
              controller: _oralExaminationController,
              label: '口腔检查记录',
              enabled: _hasEditPermission(),
              hint: '详细记录口腔检查发现的问题',
              icon: Icons.visibility_rounded,
              maxLines: 5,
            ),
            const SizedBox(height: 24),

            // 牙齿状况关联
            _buildDentalConditionSelector(),
            const SizedBox(height: 32),

            const ThemedDialogTip(
              '请根据实际检查情况选择相应的牙科疾病，并详细记录检查发现。',
            ),
          ],
        ),
      ),
    );
  }

  /// 构建诊断治疗步骤
  Widget _buildDiagnosisTreatmentStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: ThemedDialogSection(
        icon: Icons.check_rounded,
        iconColor: context.tokens.success,
        title: '诊断与治疗',
        hint: '步骤 4 / 5',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 诊断结论
            _buildInputField(
              controller: _diagnosisController,
              label: '诊断结论',
              enabled: _hasEditPermission(),
              hint: '根据检查结果给出明确的诊断',
              icon: Icons.assignment_turned_in_rounded,
              maxLines: 4,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return '请输入诊断结论';
                }
                return null;
              },
            ),
            const SizedBox(height: 24),

            // 治疗方案
            _buildInputField(
              controller: _treatmentPlanController,
              label: '治疗方案',
              enabled: _hasEditPermission(),
              hint: '详细描述治疗计划和步骤',
              icon: Icons.healing_rounded,
              maxLines: 5,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return '请输入治疗方案';
                }
                return null;
              },
            ),
            const SizedBox(height: 32),

            // 治疗方案建议模板
            TreatmentTemplateWidget(
              selectedTreatmentTemplates: _selectedTreatmentTemplates,
              treatmentPlanController: _treatmentPlanController,
              onTemplateChanged: (selectedTemplates, content) {
                setState(() {
                  if (selectedTemplates.contains(content)) {
                    // 已选中，移除内容
                    _selectedTreatmentTemplates.clear();
                    _treatmentPlanController.text = '';
                  } else {
                    // 未选中，替换内容（治疗方案只能选一个）
                    _selectedTreatmentTemplates.clear();
                    _selectedTreatmentTemplates.add(content);
                    _treatmentPlanController.text = content;
                  }
                });
              },
            ),
            const SizedBox(height: 32),

            const ThemedDialogTip(
              '诊断应准确明确，治疗方案应具体可行，便于后续治疗执行。',
            ),
          ],
        ),
      ),
    );
  }

  /// 构建注意事项步骤
  Widget _buildNotesStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: ThemedDialogSection(
        icon: Icons.sticky_note_2_outlined,
        title: '医嘱与注意事项',
        hint: '步骤 5 / 5',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 注意事项
            _buildInputField(
              controller: _notesController,
              label: '注意事项和医嘱',
              enabled: _hasEditPermission(),
              hint: '记录患者需要注意的事项、用药指导、复诊安排等',
              icon: Icons.note_rounded,
              maxLines: 6,
            ),
            const SizedBox(height: 24),

            // 常用医嘱模板
            NotesTemplateWidget(
              selectedNotesTemplates: _selectedNotesTemplates,
              notesController: _notesController,
              onTemplateChanged: (selectedTemplates, title, content) {
                setState(() {
                  if (selectedTemplates.contains(title)) {
                    // 已选中，移除内容
                    _selectedNotesTemplates.remove(title);
                    final currentText = _notesController.text;
                    // 移除该模板的内容
                    final lines = currentText.split('\n\n');
                    lines.removeWhere(
                        (section) => section.trim() == content.trim());
                    _notesController.text = lines.join('\n\n').trim();
                  } else {
                    // 未选中，追加内容
                    _selectedNotesTemplates.add(title);
                    final currentText = _notesController.text;
                    final newText = currentText.isEmpty
                        ? content
                        : '$currentText\n\n$content';
                    _notesController.text = newText;
                  }
                });
              },
            ),
            const SizedBox(height: 32),

            // 病历摘要
            RecordSummaryDisplayWidget(
              patient: widget.patient,
              recordNumber: _recordNumberController.text,
              recordDate: _recordDate,
              doctorName: _doctorName,
              chiefComplaint: _chiefComplaintController.text,
              diagnosis: _diagnosisController.text,
              selectedDentalConditionDates: _selectedDentalConditionDates,
              selectedSystemicDiseases: _selectedSystemicDiseases,
              selectedDentalDiseases: _selectedDentalDiseases,
              selectedAllergies: _selectedAllergies,
              buildSummaryItem: (label, value) {
                return _buildSummaryItem(label, value);
              },
            ),
            const SizedBox(height: 32),

            const ThemedDialogTip(
              '请检查所有信息是否准确完整，确认无误后点击保存病历。',
            ),
          ],
        ),
      ),
    );
  }
}
