import '../../../utils/datetime_formatter.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../models/database_models.dart';
import '../../../models/patient_medical_record.dart';
import '../../../providers/medical_record_provider.dart';
import '../../../providers/user_provider.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../utils/permission_utils.dart';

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
    with ReplicaFormMixin<PatientMedicalRecordForm> {
  static const _labels = <String, String>{
    'record_number': '病历编号',
    'chief_complaint': '主诉',
    'present_illness': '现病史',
    'past_medical_history': '全身疾病既往史',
    'past_dental_history': '口腔疾病既往史',
    'allergy_history': '过敏史',
    'oral_examination': '口腔检查',
    'diagnosis': '诊断',
    'treatment_plan': '治疗方案',
    'notes': '注意事项',
  };
  final _fields = <String, TextEditingController>{};
  late DateTime _date;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    final record = widget.record;
    final values = record?.toMap() ?? <String, dynamic>{};
    _date = record?.recordDate ?? DateTime.now();
    for (final key in _labels.keys) {
      _fields[key] = TextEditingController(text: values[key]?.toString() ?? '');
    }
    initializeReplicaEdit(
      displayedRows: {
        if (record?.id != null) 'patient_medical_records:${record?.id}': values,
      },
    );
  }

  Future<void> _template(String field) async {
    try {
      final session = boundReplicaSession;
      if (session == null) throw StateError('模板选择需要 MySQL 主库会话或其离线副本');
      final rows = await session.cache.query(
        'clinical_text_templates',
        where: 'template_type = ?',
        whereArgs: [field == 'treatment_plan' ? 'treatment' : 'notes'],
        orderBy: 'sort_order, id',
      );
      if (!mounted) return;
      final selected = await showModalBottomSheet<Map<String, Object?>>(
        context: context,
        isScrollControlled: true,
        builder:
            (context) => SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * .7,
                child:
                    rows.isEmpty
                        ? const Center(
                          child: Text('当前没有文本模板，请先在 Windows 导入或维护'),
                        )
                        : ListView(
                          children: [
                            for (final row in rows)
                              ListTile(
                                title: Text(row['title'] as String),
                                subtitle: Text(
                                  row['content'] as String,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.pop(context, row),
                              ),
                          ],
                        ),
              ),
            ),
      );
      if (selected != null && mounted) {
        _fields[field]?.text = selected['content'] as String;
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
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
    if (_fields['record_number']?.text.trim().isEmpty != false) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请填写病历编号')));
      return;
    }
    final patientId = widget.patient.id;
    if (patientId == null) return;
    final user = context.read<UserProvider>().currentUser;
    final stamp = DateTimeFormatter.toDbString(DateTime.now());
    final values = <String, dynamic>{
      ...?widget.record?.toMap(),
      'patient_id': patientId,
      'record_date': DateTimeFormatter.toDbString(_date),
      'updated_at': stamp,
      if (widget.record == null) ...{
        'created_at': stamp,
        'doctor_name': user?.doctor ?? '',
        'created_by_doctor': user?.doctor,
      },
      for (final entry in _fields.entries) entry.key: entry.value.text,
    };
    setState(() => _busy = true);
    try {
      await runReplicaEdit(() async {
        await context.read<MedicalRecordProvider>().saveMedicalRecord(
          PatientMedicalRecord.fromMap(values),
        );
        if (mounted) Navigator.pop(context, true);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.record == null ? '添加病历' : '编辑病历')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            title: const Text('病历日期'),
            subtitle: Text(_date.toIso8601String().substring(0, 10)),
            onTap:
                _busy
                    ? null
                    : () async {
                      final date = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2100),
                      );
                      if (date != null && mounted) setState(() => _date = date);
                    },
          ),
          for (final entry in _labels.entries) ...[
            TextField(
              controller: _fields[entry.key],
              enabled: !_busy,
              minLines: 1,
              maxLines: 6,
              decoration: InputDecoration(labelText: entry.value),
            ),
            if (const {'treatment_plan', 'notes'}.contains(entry.key))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : () => _template(entry.key),
                  child: const Text('选择文本模板'),
                ),
              ),
          ],
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? '保存中…' : '保存'),
          ),
        ],
      ),
    ),
  );
}
