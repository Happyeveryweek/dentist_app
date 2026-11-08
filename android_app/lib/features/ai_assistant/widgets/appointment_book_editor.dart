import 'package:flutter/material.dart';

import '../../../models/database_models.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../patients/models/dental_chart_data.dart';
import '../ai_rules.dart';
import 'appointment_patient_link.dart';
import 'assistant_chrome.dart';
import 'assistant_visual.dart';
import 'compact_dental_chart.dart';
import 'draft_patient_search_sheet.dart';
import 'tooth_adjust_sheet.dart';

/// 只编辑预约草稿的五个纸面字段；患者选择不改写任何患者资料。
class AppointmentBookEditor extends StatefulWidget {
  const AppointmentBookEditor({
    super.key,
    required this.row,
    required this.onSearch,
    required this.onSave,
    this.patientId,
    this.patientName,
    this.onOpenImage,
    this.patientFields,
    this.onViewPatient,
  });

  final PaperRow row;
  final int? patientId;
  final String? patientName;
  final Future<List<Patient>> Function(String) onSearch;
  final Future<String?> Function(PaperRow, int?) onSave;
  final VoidCallback? onOpenImage;
  final Map<String, Object?>? patientFields;
  final Future<void> Function(int)? onViewPatient;

  @override
  State<AppointmentBookEditor> createState() => _AppointmentBookEditorState();
}

class _AppointmentBookEditorState extends State<AppointmentBookEditor> {
  late final _date = TextEditingController(text: widget.row.appointmentDate);
  late final _number = TextEditingController(text: widget.row.recordNumber);
  late final _name = TextEditingController(text: widget.row.name);
  late final _project = TextEditingController(text: widget.row.appointmentItem);
  late ToothCross _tooth = widget.row.tooth ?? const ToothCross();
  late int? _patientId = widget.patientId;
  late Map<String, Object?>? _patient =
      widget.patientFields ??
      (_patientId == null
          ? null
          : {
            'name': widget.patientName,
            'medicalRecordNumber': widget.row.recordNumber,
          });
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final input in [_date, _number, _name, _project]) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _selectPatient() async {
    final patient = await DraftPatientSearchSheet.show(
      context,
      onSearch: widget.onSearch,
      initialQuery: _number.text.trim().isEmpty ? _name.text : _number.text,
      helpText: '选择后仅关联本次新增预约，不修改患者基本资料和历史牙位。',
    );
    if (!mounted || patient == null) return;
    setState(() {
      _patientId = patient.id;
      _patient = {
        'name': patient.name,
        'medicalRecordNumber': patient.medicalRecordNumber,
        'gender': patient.gender,
        'age': patient.age,
        'phone': patient.phone,
        'address': patient.address,
      };
      _name.text = patient.name;
      _number.text = patient.medicalRecordNumber?.toString() ?? '';
    });
  }

  Future<void> _pickDate() async {
    final date = await showPickerSheet<DateTime>(
      context: context,
      builder:
          (_) => ModernDatePickerDialog(
            title: '预约日期',
            accentColor: AssistantVisual.primary,
            initialDate: parseDateOnly(_date.text) ?? DateTime.now(),
          ),
    );
    if (!mounted || date == null) return;
    setState(
      () =>
          _date.text =
              '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
    );
  }

  Future<void> _viewPatient() async {
    final id = _patientId;
    final view = widget.onViewPatient;
    if (id != null && view != null) await view(id);
  }

  Future<void> _editTooth() async {
    final ref = '${widget.row.imageId}#${widget.row.rowIndex}';
    final result = await ToothAdjustSheet.show(
      context,
      title: '核对预约牙位',
      draft: ToothAdjustDraft([
        ToothAdjustCross(
          ref: ref,
          rowLabel: '第 ${widget.row.rowIndex} 行',
          teeth: {
            DentalQuadrant.topLeft: _tooth.topLeft,
            DentalQuadrant.topRight: _tooth.topRight,
            DentalQuadrant.bottomLeft: _tooth.bottomLeft,
            DentalQuadrant.bottomRight: _tooth.bottomRight,
          },
        ),
      ]),
      onOpenImage:
          widget.onOpenImage == null ? null : (_) => widget.onOpenImage?.call(),
    );
    if (!mounted || result == null) return;
    final cross = result[ref];
    if (cross == null) return;
    setState(
      () =>
          _tooth = ToothCross(
            topLeft: cross['topLeft'] ?? '',
            topRight: cross['topRight'] ?? '',
            bottomLeft: cross['bottomLeft'] ?? '',
            bottomRight: cross['bottomRight'] ?? '',
          ),
    );
  }

  Future<void> _save() async {
    final date = parseDateOnly(_date.text);
    if (date == null || _project.text.trim().isEmpty || _patientId == null) {
      setState(() => _error = '请填写有效的预约日期、预约项目，并选择关联患者');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final row = PaperRow(
      imageId: widget.row.imageId,
      rowIndex: widget.row.rowIndex,
      rawText: widget.row.rawText,
      name: _name.text.trim(),
      recordNumber: _number.text.trim(),
      visitDate:
          '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      appointmentDate: _date.text.trim(),
      appointmentItem: _project.text.trim(),
      tooth: _tooth,
    );
    String? error;
    try {
      error = await widget.onSave(row, _patientId);
    } catch (_) {
      error = '保存预约草稿失败，请重试';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Widget _field(
    String label,
    TextEditingController input, {
    bool identity = false,
    VoidCallback? onPick,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: input,
      enabled: !_saving,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        suffixIcon:
            onPick == null
                ? null
                : IconButton(
                  onPressed: _saving ? null : onPick,
                  tooltip: '选择预约日期',
                  icon: const Icon(Icons.calendar_today_outlined),
                ),
      ),
      onChanged:
          identity
              ? (_) => setState(() {
                _patientId = null;
                _patient = null;
              })
              : (_) => setState(() {}),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ColoredBox(
          color: AssistantVisual.bg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('编辑预约草稿', style: AssistantVisual.detailTitle),
                    ),
                    IconButton(
                      tooltip: '关闭预约编辑',
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '第 ${widget.row.rowIndex} 行 · ${widget.row.name ?? '未识别姓名'}',
                      style: const TextStyle(
                        color: AssistantVisual.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (widget.onOpenImage != null)
                      TextButton(
                        onPressed: _saving ? null : widget.onOpenImage,
                        child: const Text('对照原图'),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AssistantVisual.line),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppointmentPatientLink(
                        recognizedName: _name.text,
                        patientId: _patientId,
                        patient: _patient,
                        onSelect: _saving ? null : _selectPatient,
                        onView:
                            _patientId == null || widget.onViewPatient == null
                                ? null
                                : _viewPatient,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '仅修改本次预约草稿，患者基本资料和历史牙位保持原样。',
                        style: TextStyle(
                          fontSize: 12,
                          color: AssistantVisual.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AssistantCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              '纸面识别信息',
                              style: AssistantVisual.detailTitle,
                            ),
                            _field('病历号', _number, identity: true),
                            _field('姓名', _name, identity: true),
                            _field('预约日期（年-月-日）', _date, onPick: _pickDate),
                            _field('预约项目', _project),
                          ],
                        ),
                      ),
                      AssistantCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '预约牙位',
                              style: AssistantVisual.detailTitle,
                            ),
                            const SizedBox(height: 10),
                            GestureDetector(
                              onTap: _saving ? null : _editTooth,
                              child: SizedBox(
                                width: 140,
                                child: CompactToothCross(
                                  cross: DentalCross(
                                    _tooth.topLeft,
                                    _tooth.topRight,
                                    _tooth.bottomLeft,
                                    _tooth.bottomRight,
                                    _project.text,
                                  ),
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _saving ? null : _editTooth,
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('调整预约牙位'),
                            ),
                          ],
                        ),
                      ),
                      if (_error case final String error)
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                color: AssistantVisual.surface,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cancel = AssistantSecondaryButton(
                      label: '取消',
                      expanded: true,
                      onPressed: _saving ? null : () => Navigator.pop(context),
                    );
                    final save = AssistantPrimaryButton(
                      label: _saving ? '正在保存…' : '保存预约草稿',
                      onPressed: _saving ? null : _save,
                    );
                    if (constraints.maxWidth <
                        MediaQuery.textScalerOf(context).scale(260)) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [save, const SizedBox(height: 8), cancel],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: cancel),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: save),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
