import 'dart:convert';

import 'package:flutter/material.dart';

import '../ai_rules.dart';
import '../services/patient_draft_edit.dart';
import '../services/visit_revision.dart';
import '../../patients/models/dental_chart_data.dart';
import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../../theme/app_theme.dart';
import '../../appointments/widgets/time_picker_dialog.dart';
import '../../../models/database_models.dart';
import 'assistant_chrome.dart';
import 'assistant_visual.dart';
import 'compact_dental_chart.dart';
import 'draft_patient_search_sheet.dart';
import 'field_choice_tag.dart';
import 'tooth_adjust_sheet.dart';

/// 编辑表单里“+ 添加”的一条附加条目（暂存，保存后写入 patientEdits 的 extras）。
class _Extra {
  _Extra(this.id, this.kind, Map<String, Object?> values)
    : tooth = {
        for (final q in DentalQuadrant.values)
          q.name:
              values['tooth'] is Map
                  ? '${(values['tooth'] as Map)[q.name] ?? ''}'
                  : '',
      },
      payment = values['paymentMethod']?.toString() ?? '',
      inputs = {
        for (final key in patientExtraFields[kind]!)
          if (key != 'tooth' && key != 'paymentMethod')
            key: TextEditingController(text: values[key]?.toString() ?? ''),
      };

  final String id;
  final String kind;
  final Map<String, String> tooth;
  String payment;
  final Map<String, TextEditingController> inputs;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    if (kind == 'tooth') 'tooth': Map<String, String>.of(tooth),
    if (kind == 'charge') 'paymentMethod': blankToNull(payment),
    for (final entry in inputs.entries)
      entry.key: blankToNull(entry.value.text),
  };

  void dispose() {
    for (final input in inputs.values) {
      input.dispose();
    }
  }
}

class PatientEditSheet extends StatefulWidget {
  const PatientEditSheet({
    super.key,
    required this.rows,
    required this.edits,
    required this.locks,
    required this.scopes,
    required this.onSave,
    this.onOpenImage,
    this.patientLabel,
    this.rowLabel,
    this.existingPatient = false,
    this.medicalRecordNumber,
    this.dbAge,
    this.dbFields,
    this.conflicts = const [],
    this.fills = const [],
    this.historyCounts,
    this.boundPatientId,
    this.onSearchPatients,
    this.onBindExistingPatient,
    this.onResolveFields,
    this.onLoadHistoryDetails,
  });
  final List<PaperRow> rows;
  final Map<String, Map<String, Object?>> edits;
  final Map<String, Set<String>> locks;
  final Set<AiScope> scopes;
  final Future<String?> Function(Map<String, Map<String, Object?>>) onSave;
  final void Function(String imageId)? onOpenImage;

  /// 例如“患者 2”。
  final String? patientLabel;

  /// 纸面行标签，多图时带“图N ”前缀；默认“第X行”。
  final String Function(PaperRow row)? rowLabel;

  /// 已关联库中患者：病历号显示库中值，年龄留空时沿用库中年龄。
  final bool existingPatient;

  /// 只读显示；本表单从不写病历号。
  final String? medicalRecordNumber;

  /// 库中年龄（只作留空时的提示）。
  final Object? dbAge;

  /// 已关联时库中患者字段（姓名／性别／电话等），用于新旧对比。
  final Map<String, Object?>? dbFields;

  /// 纸面与库中冲突字段（key/label/db/paper）。
  final List<Map<String, Object?>> conflicts;

  /// 库中为空、可用纸上补的字段 key。
  final List<String> fills;

  /// 库中已有牙位行／收费笔／预约条：{dentalRows, charges, appointments}。
  final Map<String, int>? historyCounts;

  /// 已关联／打开编辑时的库中患者 id（详情加载用）。
  final int? boundPatientId;

  /// 拟新增时：按姓名／病历号／电话搜本地库。
  final Future<List<Patient>> Function(String query)? onSearchPatients;

  /// 点选老患者后绑定为更新；返回绑定结果字段。
  final Future<Map<String, Object?>?> Function(int patientId)?
  onBindExistingPatient;

  /// 保存时把新旧字段选择写回草稿（db=保留库中，paper=用纸上/补上）。
  final Future<void> Function(Map<String, String> picks)? onResolveFields;

  /// 加载库中牙位／收费／预约明细（不含基本信息）。
  final Future<Map<String, Object?>> Function(int patientId)?
  onLoadHistoryDetails;

  @override
  State<PatientEditSheet> createState() => _PatientEditSheetState();
}

class _PatientEditSheetState extends State<PatientEditSheet> {
  final _inputs = <String, Map<String, TextEditingController>>{};
  final _initial = <String, Map<String, String>>{};
  final _changes = <String, Map<String, Object?>>{};
  final _extras = <String, List<_Extra>>{};
  final _initialExtras = <String, String>{};
  final _visitGroups = <List<PaperRow>>[];
  final _selectedTeeth = <String, String>{};
  var _extraSeq = 0;
  bool _saving = false;
  bool _addressOpen = false;
  bool _binding = false;
  String? _error;

  /// 编辑页内搜到老患者后的本地绑定结果（覆盖 widget 初始的拟新增）。
  Map<String, Object?>? _bound;

  /// 绑定前纸面/表单快照，供新旧对比（表单会切到库中值）。
  Map<String, String>? _paperSnapshot;

  /// 绑定后覆盖传入的库中史摘要。
  Map<String, int>? _boundHistory;

  /// 新旧写入选择：字段 key → db|paper。冲突默认 db（保留库中）。
  final Map<String, String> _fieldPicks = {};

  List<Map<String, Object?>> get _activeConflicts {
    final bound = _bound?['conflicts'];
    if (bound is List) {
      return [
        for (final c in bound)
          if (c is Map) {for (final e in c.entries) e.key.toString(): e.value},
      ];
    }
    return widget.conflicts;
  }

  List<String> get _activeFills {
    final bound = _bound?['fills'];
    if (bound is List) {
      return [for (final f in bound) f.toString()];
    }
    return widget.fills;
  }

  Map<String, int>? get _activeHistory => _boundHistory ?? widget.historyCounts;

  int? get _activePatientId {
    final bound = _bound?['patientId'];
    if (bound is int) return bound;
    if (widget.boundPatientId != null) return widget.boundPatientId;
    final dbId = _dbFields?['id'];
    return dbId is int ? dbId : null;
  }

  void _ensureFieldPicks() {
    for (final c in _activeConflicts) {
      final key = c['key']?.toString();
      if (key == null || key.isEmpty) continue;
      _fieldPicks.putIfAbsent(key, () => 'db');
    }
    for (final key in _activeFills) {
      _fieldPicks.putIfAbsent(key, () => 'paper');
    }
  }

  @override
  void initState() {
    super.initState();
    for (final row in widget.rows) {
      final ref = patientRowRef(row);
      final json = paperRowJson(row);
      _inputs[ref] = {};
      _initial[ref] = {};
      for (final key in patientEditFields.where(
        (key) => key != 'tooth' && key != 'extras' && !key.startsWith('remove'),
      )) {
        // 纸上没写的年龄留空（不显示 0）：已有患者沿用库中年龄，新患者按原规则。
        final value =
            key == 'appointmentTime'
                ? row.appointmentTime ?? ''
                : key == 'chargeDate'
                ? row.chargeDate ?? row.visitDate ?? ''
                : key == 'visitItem'
                ? blankToNull(row.visitItem) ?? row.tooth?.note ?? ''
                : json[key]?.toString() ?? '';
        _initial[ref]![key] = value;
        _inputs[ref]![key] = TextEditingController(text: value);
      }
      _extras[ref] = [
        for (final extra in patientExtrasOf(widget.edits[ref]))
          _Extra(extra['id'] as String, extra['kind'] as String, {
            ...extra,
            if (extra['kind'] == 'charge')
              'chargeDate': extra['chargeDate'] ?? row.visitDate,
          }),
      ];
      _initialExtras[ref] = _extrasJson(ref);
    }
    final dates = <String, List<PaperRow>>{};
    for (final row in widget.rows) {
      final date = parseDateOnly(row.visitDate);
      final key = date == null ? patientRowRef(row) : _dateText(date);
      dates.putIfAbsent(key, () => []).add(row);
    }
    _visitGroups.addAll(dates.values);
    for (final rows in _visitGroups) {
      final input = _inputs[patientRowRef(rows.first)]!['visitDate']!;
      var previous = input.text;
      input.addListener(() {
        if (input.text == previous) return;
        previous = input.text;
        for (final row in rows.skip(1)) {
          final ref = patientRowRef(row);
          if (!_locked(ref, 'visitDate')) {
            _inputs[ref]!['visitDate']!.text = input.text;
          }
        }
      });
    }
    final firstRef = patientRowRef(widget.rows.first);
    _addressOpen =
        (_inputs[firstRef]?['address']?.text.trim() ?? '').isNotEmpty;
  }

  @override
  void dispose() {
    for (final fields in _inputs.values) {
      for (final input in fields.values) {
        input.dispose();
      }
    }
    for (final extras in _extras.values) {
      for (final extra in extras) {
        extra.dispose();
      }
    }
    super.dispose();
  }

  String _extrasJson(String ref) =>
      jsonEncode([for (final extra in _extras[ref]!) extra.toJson()]);

  bool get _dirty {
    if (_changes.values.any((patch) => patch.isNotEmpty)) return true;
    for (final row in widget.rows) {
      final ref = patientRowRef(row);
      for (final field in _inputs[ref]!.entries) {
        if (field.value.text != _initial[ref]?[field.key]) return true;
      }
      if (_extrasJson(ref) != _initialExtras[ref]) return true;
    }
    return false;
  }

  String _rowLabel(PaperRow row) =>
      widget.rowLabel?.call(row) ?? '第${row.rowIndex}行';

  bool _locked(String ref, String field) =>
      widget.locks[ref]?.contains(field) == true;
  bool _extraLocked(String ref, _Extra extra) =>
      _locked(ref, 'extra:${extra.id}') ||
      extra.kind == 'tooth' && _locked(ref, 'tooth');
  bool _removed(String ref, String flag) =>
      (_changes[ref]?[flag] ?? widget.edits[ref]?[flag]) == true;
  void _change(String ref, String key, Object? value) {
    _changes.putIfAbsent(ref, () => {})[key] = value;
  }

  InputDecoration _decoration(
    String label, {
    String? hint,
    Widget? suffix,
    bool locked = false,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    isDense: true,
    filled: locked,
    fillColor: locked ? AssistantVisual.soft : Colors.white,
    suffixIcon: suffix,
    suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    contentPadding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
    labelStyle: const TextStyle(fontSize: 12, color: AssistantVisual.muted),
    floatingLabelStyle: const TextStyle(
      fontSize: 12,
      color: AssistantVisual.muted,
    ),
    hintStyle: const TextStyle(fontSize: 14, color: AssistantVisual.quiet),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: AssistantVisual.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: AssistantVisual.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: AssistantVisual.primary, width: 1.4),
    ),
    disabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: AssistantVisual.line),
    ),
  );

  ButtonStyle get _outlineBlue => OutlinedButton.styleFrom(
    foregroundColor: AssistantVisual.primary,
    backgroundColor: Colors.white,
    disabledForegroundColor: AssistantVisual.quiet,
    disabledBackgroundColor: Colors.white,
    side: const BorderSide(color: AssistantVisual.primary, width: 1.2),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    minimumSize: const Size(0, 40),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );

  ButtonStyle get _outlineNeutral => OutlinedButton.styleFrom(
    foregroundColor: AssistantVisual.ink,
    backgroundColor: Colors.white,
    disabledForegroundColor: AssistantVisual.quiet,
    disabledBackgroundColor: Colors.white,
    side: const BorderSide(color: AssistantVisual.borderStrong),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    minimumSize: const Size(0, 44),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );

  Widget _input(
    TextEditingController controller, {
    required Key key,
    required String label,
    required bool locked,
    TextInputType? keyboard,
    String? hint,
    Widget? suffix,
    bool readOnly = false,
    VoidCallback? onTap,
  }) => TextField(
    key: key,
    controller: controller,
    enabled: !_saving && !locked,
    readOnly: readOnly,
    onTap: onTap,
    keyboardType: keyboard,
    minLines: 1,
    maxLines: keyboard == TextInputType.multiline ? 3 : 1,
    onChanged: (_) => setState(() {}),
    decoration: _decoration(label, hint: hint, suffix: suffix, locked: locked),
  );

  Widget _field(
    PaperRow row,
    String key,
    String label, {
    TextInputType? keyboard,
    String? hint,
  }) {
    final ref = patientRowRef(row);
    return _input(
      _inputs[ref]![key]!,
      key: ValueKey('edit-$ref-$key'),
      label: label,
      locked: _locked(ref, key),
      keyboard: keyboard,
      hint: hint,
    );
  }

  Widget _gender(PaperRow row) {
    final ref = patientRowRef(row);
    final input = _inputs[ref]!['gender']!;
    const values = ['', '男', '女', '未填'];
    final locked = _locked(ref, 'gender');
    return DropdownButtonFormField<String>(
      key: ValueKey('edit-$ref-gender-${_bound?['patientId'] ?? 'new'}'),
      isExpanded: true,
      initialValue: values.contains(input.text) ? input.text : '',
      decoration: _decoration('性别', locked: locked),
      items: [
        for (final value in values)
          DropdownMenuItem(
            value: value,
            child: Text(
              value.isEmpty ? '未填写' : value,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged:
          _saving || locked
              ? null
              : (value) => setState(() {
                input.text = value ?? '';
                _change(ref, 'gender', blankToNull(value));
              }),
    );
  }

  String _dateText(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate(
    TextEditingController input,
    String label,
    Color accent,
  ) async {
    final date = await showPickerSheet<DateTime>(
      context: context,
      builder:
          (_) => ModernDatePickerDialog(
            accentColor: accent,
            initialDate: parseDateOnly(input.text) ?? DateTime.now(),
            title: label,
          ),
    );
    if (date != null && mounted) {
      setState(() => input.text = _dateText(date));
    }
  }

  Future<void> _pickTime(TextEditingController input) async {
    final current =
        parseAppointmentTime(input.text) ??
        (appointmentDefaultHour, appointmentDefaultMinute);
    final time = await showPickerSheet<TimeOfDay>(
      context: context,
      builder:
          (_) => CustomTimePickerDialog(
            initialTime: TimeOfDay(hour: current.$1, minute: current.$2),
          ),
    );
    if (time != null && mounted) {
      setState(
        () =>
            input.text =
                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
      );
    }
  }

  Widget _dateInput(
    TextEditingController input, {
    required Key key,
    required String label,
    required bool locked,
    Color accent = AppTheme.pagePatient,
  }) => _input(
    input,
    key: key,
    label: label,
    locked: locked,
    keyboard: TextInputType.datetime,
    hint: 'YYYY-MM-DD',
    suffix: IconButton(
      tooltip: '选择$label',
      onPressed:
          _saving || locked ? null : () => _pickDate(input, label, accent),
      icon: const Icon(Icons.calendar_month_outlined, size: 20),
    ),
  );

  Widget _timeInput(
    TextEditingController input, {
    required Key key,
    required bool locked,
  }) => _input(
    input,
    key: key,
    label: '时间',
    locked: locked,
    hint: '默认 $appointmentDefaultTime',
    readOnly: true,
    onTap: _saving || locked ? null : () => _pickTime(input),
    suffix:
        input.text.isEmpty || _saving || locked
            ? const Icon(Icons.schedule, size: 20)
            : IconButton(
              tooltip: '清除预约时间',
              onPressed: () => setState(input.clear),
              icon: const Icon(Icons.close, size: 18),
            ),
  );

  Widget _paymentChips({
    required Key key,
    required String value,
    required bool locked,
    required void Function(String value) onChanged,
  }) => Wrap(
    key: key,
    spacing: 8,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text(
        '支付方式',
        style: TextStyle(fontSize: 13, color: AssistantVisual.muted),
      ),
      for (final method in const ['支付宝', '微信', '现金'])
        ChoiceChip(
          label: Text(method),
          selected: value == method,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          selectedColor: AssistantVisual.blueLight,
          side: BorderSide(
            color:
                value == method
                    ? AssistantVisual.primary
                    : AssistantVisual.borderStrong,
          ),
          // 再点一次已选的方式 = 清空（留空）。
          onSelected:
              _saving || locked
                  ? null
                  : (_) =>
                      setState(() => onChanged(value == method ? '' : method)),
        ),
    ],
  );

  Widget _cross(
    Map<String, Object?> teeth, {
    required Key key,
    required bool locked,
    required VoidCallback onTap,
  }) => InkWell(
    key: key,
    borderRadius: BorderRadius.circular(12),
    onTap: _saving || locked ? null : onTap,
    child: Container(
      width: 118,
      height: 118,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF2FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: CompactToothCross(
        showNote: false,
        size: 102,
        digitStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
        cross: DentalCross(
          '${teeth['topLeft'] ?? ''}',
          '${teeth['topRight'] ?? ''}',
          '${teeth['bottomLeft'] ?? ''}',
          '${teeth['bottomRight'] ?? ''}',
          '',
        ),
      ),
    ),
  );

  /// 一张小卡片：标题 + 右上角移除，下面是内容。
  Widget _card({
    required String title,
    required Widget action,
    required List<Widget> children,
  }) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF7F9FC),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AssistantVisual.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            action,
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    ),
  );

  Widget _gap() => const SizedBox(height: 8, width: 8);

  /// 原条目：移除可撤销，撤销时恢复移除前的人工内容。
  Widget _section(
    PaperRow row,
    String title,
    String flag,
    List<Widget> children,
  ) {
    final ref = patientRowRef(row);
    final removed = _removed(ref, flag);
    return _card(
      title: title,
      action: TextButton(
        key: ValueKey('$flag-$ref'),
        style: TextButton.styleFrom(
          foregroundColor:
              removed ? AssistantVisual.primary : const Color(0xFFE5484D),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed:
            _saving || _locked(ref, flag)
                ? null
                : () => setState(() {
                  if (!removed) {
                    for (final field
                        in patientSectionFields[flag
                                .substring(6)
                                .toLowerCase()] ??
                            const <String>{}) {
                      if (field == 'tooth') {
                        _change(ref, field, _toothMap(row));
                      } else if (!field.startsWith('remove')) {
                        _change(
                          ref,
                          field,
                          blankToNull(_inputs[ref]?[field]?.text),
                        );
                      }
                    }
                  }
                  _change(ref, flag, !removed);
                }),
        child: Text(removed ? '撤销移除' : '移除'),
      ),
      children:
          removed
              ? const [
                Text(
                  '已从本次草稿移除，保存后不录入这一项。',
                  style: TextStyle(color: AssistantVisual.muted),
                ),
              ]
              : children,
    );
  }

  Widget _extraCard(PaperRow row, _Extra extra, String title) {
    final ref = patientRowRef(row);
    final locked = _extraLocked(ref, extra);
    return _card(
      title: '$title（新增）',
      action: TextButton(
        key: ValueKey('removeExtra-${extra.id}'),
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xFFE5484D),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed:
            _saving || locked
                ? null
                : () => setState(() {
                  _extras[ref]!.remove(extra);
                  extra.dispose();
                }),
        child: const Text('移除'),
      ),
      children: switch (extra.kind) {
        'tooth' => _toothBody(
          crossKey: ValueKey('extra-${extra.id}-cross'),
          teeth: extra.tooth,
          locked: locked,
          onAdjust: () => _adjustExtraTooth(row, extra),
          item: _input(
            extra.inputs['visitItem']!,
            key: ValueKey('extra-${extra.id}-visitItem'),
            label: '就诊项目',
            locked: locked,
            keyboard: TextInputType.multiline,
          ),
        ),
        'charge' => _chargeBody(
          date: extra.inputs['chargeDate']!,
          item: extra.inputs['chargeItem']!,
          receivable: extra.inputs['receivableText']!,
          received: extra.inputs['receivedText']!,
          payment: extra.payment,
          onPayment: (value) => extra.payment = value,
          keyPrefix: 'extra-${extra.id}',
          locked: (_) => locked,
          itemHint: '空白为$defaultChargeItemName',
        ),
        _ => _appointmentBody(
          date: extra.inputs['appointmentDate']!,
          time: extra.inputs['appointmentTime']!,
          item: extra.inputs['appointmentItem']!,
          keyPrefix: 'extra-${extra.id}',
          locked: (_) => locked,
        ),
      },
    );
  }

  List<Widget> _toothBody({
    required Key crossKey,
    required Map<String, Object?> teeth,
    required bool locked,
    required VoidCallback onAdjust,
    required Widget item,
  }) => [
    const SizedBox(height: 4),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _cross(teeth, key: crossKey, locked: locked, onTap: onAdjust),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              item,
              const SizedBox(height: 6),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AssistantVisual.primary,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _saving || locked ? null : onAdjust,
                child: const Text('点十字调整 ›', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
      ],
    ),
  ];

  List<Widget> _chargeBody({
    required TextEditingController date,
    required TextEditingController item,
    required TextEditingController receivable,
    required TextEditingController received,
    required String payment,
    required void Function(String value) onPayment,
    required String keyPrefix,
    required bool Function(String field) locked,
    String? itemHint,
  }) => [
    const SizedBox(height: 4),
    _dateInput(
      date,
      key: ValueKey('$keyPrefix-chargeDate'),
      label: '收费日期',
      locked: locked('chargeDate'),
      accent: AppTheme.financeAccent,
    ),
    const SizedBox(height: 8),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: _input(
            item,
            key: ValueKey('$keyPrefix-chargeItem'),
            label: '项目',
            hint: itemHint,
            locked: locked('chargeItem'),
          ),
        ),
        _gap(),
        Expanded(
          flex: 3,
          child: _input(
            receivable,
            key: ValueKey('$keyPrefix-receivableText'),
            label: '应收',
            locked: locked('receivableText'),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        ),
        _gap(),
        Expanded(
          flex: 3,
          child: _input(
            received,
            key: ValueKey('$keyPrefix-receivedText'),
            label: '实收',
            locked: locked('receivedText'),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        ),
      ],
    ),
    const SizedBox(height: 6),
    _paymentChips(
      key: ValueKey('$keyPrefix-paymentMethod'),
      value: payment,
      locked: locked('paymentMethod'),
      onChanged: onPayment,
    ),
    const Text(
      '应收、实收都为空时不生成收费。',
      style: TextStyle(fontSize: 12, color: AssistantVisual.quiet),
    ),
  ];

  List<Widget> _appointmentBody({
    required TextEditingController date,
    required TextEditingController time,
    required TextEditingController item,
    required String keyPrefix,
    required bool Function(String field) locked,
  }) => [
    const SizedBox(height: 4),
    Row(
      children: [
        Expanded(
          flex: 3,
          child: _dateInput(
            date,
            key: ValueKey('$keyPrefix-appointmentDate'),
            accent: AppTheme.pageAppointment,
            label: '日期',
            locked: locked('appointmentDate'),
          ),
        ),
        _gap(),
        Expanded(
          flex: 2,
          child: _timeInput(
            time,
            key: ValueKey('$keyPrefix-appointmentTime'),
            locked: locked('appointmentTime'),
          ),
        ),
      ],
    ),
    _gap(),
    _input(
      item,
      key: ValueKey('$keyPrefix-appointmentItem'),
      label: '项目',
      locked: locked('appointmentItem'),
      keyboard: TextInputType.multiline,
    ),
  ];

  Widget _addButton(String label, Key key, VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        key: key,
        onPressed: _saving ? null : onPressed,
        style: _outlineBlue,
        child: Text('+ $label'),
      ),
    ),
  );

  void _addExtra(PaperRow row, String kind) {
    final ref = patientRowRef(row);
    setState(() {
      _extraSeq += 1;
      final extra = _Extra(
        'x${DateTime.now().microsecondsSinceEpoch}-$_extraSeq',
        kind,
        kind == 'charge'
            ? {'chargeDate': _inputs[ref]!['visitDate']!.text}
            : const {},
      );
      _extras[ref]!.add(extra);
      if (kind == 'tooth') {
        final group = _visitGroups.firstWhere((rows) => rows.contains(row));
        _selectedTeeth[patientRowRef(group.first)] = 'extra:${extra.id}';
      }
    });
  }

  Map<String, Object?> _toothMap(PaperRow row) {
    final changed = _changes[patientRowRef(row)]?['tooth'];
    if (changed is Map<String, Object?>) return changed;
    return {
      'topLeft': row.tooth?.topLeft ?? '',
      'topRight': row.tooth?.topRight ?? '',
      'bottomLeft': row.tooth?.bottomLeft ?? '',
      'bottomRight': row.tooth?.bottomRight ?? '',
    };
  }

  String get _name {
    final first = widget.rows.first;
    return _inputs[patientRowRef(first)]!['name']!.text.trim();
  }

  bool get _isExisting => _bound != null || widget.existingPatient;

  Map<String, Object?>? get _dbFields {
    final bound = _bound?['db'];
    if (bound is Map<String, Object?>) return bound;
    if (bound is Map) {
      return bound.map((k, v) => MapEntry(k.toString(), v));
    }
    return widget.dbFields;
  }

  String? get _mrnDisplay {
    // 已绑定老患者后绝不再回落拟新增预分配号。
    if (_bound != null) {
      final bound = blankToNull(_bound?['medicalRecordNumber']?.toString());
      if (bound == null || bound == '未填写') return null;
      return bound;
    }
    return blankToNull(widget.medicalRecordNumber);
  }

  Object? get _dbAgeValue => _bound?['dbAge'] ?? widget.dbAge;

  bool get _canSearchExisting =>
      !_isExisting &&
      widget.onSearchPatients != null &&
      widget.onBindExistingPatient != null &&
      !_saving &&
      !_binding;

  Future<void> _searchExistingPatient() async {
    final search = widget.onSearchPatients;
    final bind = widget.onBindExistingPatient;
    if (search == null || bind == null || _binding) return;
    Map<String, Object?>? bindResult;
    // 点选后在搜索页内显示「正在关联患者…」，绑定完成再关闭。
    final picked = await DraftPatientSearchSheet.show(
      context,
      onSearch: search,
      initialQuery: _name,
      onConfirm: (patient) async {
        final id = patient.id;
        if (id == null) return false;
        final result = await bind(id);
        if (result == null || result['patientId'] != id) return false;
        bindResult = result;
        return true;
      },
    );
    if (picked == null || !mounted) return;
    final result = bindResult;
    if (result == null) {
      setState(() => _error = '关联失败：未找到该患者，请重试或保持新增');
      return;
    }
    setState(() {
      _binding = true;
      _error = null;
    });
    try {
      final dbRaw = result['db'];
      final db =
          dbRaw is Map
              ? {for (final e in dbRaw.entries) e.key.toString(): e.value}
              : const <String, Object?>{};
      // 病历号必须跟库中走（可为空显示未填写），绝不能再留拟新增预分配号。
      final mrnRaw =
          blankToNull(result['medicalRecordNumber']?.toString()) ??
          blankToNull(db['medicalRecordNumber']?.toString());
      final mrn = (mrnRaw == null || mrnRaw == '未填写') ? null : mrnRaw;
      // 先记下纸面值，再把表单切到库中老患者资料（含病历号）。
      final first = widget.rows.first;
      final ref = patientRowRef(first);
      final snapshot = <String, String>{
        'name': _inputs[ref]!['name']!.text.trim(),
        'gender': _inputs[ref]!['gender']!.text.trim(),
        'age': _inputs[ref]!['ageText']!.text.trim(),
        'phone': _inputs[ref]!['phone']!.text.trim(),
        'address': _inputs[ref]!['address']!.text.trim(),
        'medicalRecordNumber':
            blankToNull(widget.medicalRecordNumber) ?? '（拟新增）',
      };
      _applyDbPatientToForm(ref, db);
      if (!mounted) return;
      setState(() {
        final histRaw = result['history'];
        _bound = {
          ...result,
          'medicalRecordNumber': mrn,
          'db': {
            ...db,
            if (mrn != null) 'medicalRecordNumber': mrn,
            if (mrn == null) 'medicalRecordNumber': null,
          },
        };
        _boundHistory =
            histRaw is Map
                ? {
                  for (final e in histRaw.entries)
                    e.key.toString(): (e.value as num?)?.toInt() ?? 0,
                }
                : null;
        _paperSnapshot = snapshot;
        _binding = false;
        _error = null;
        _fieldPicks.clear();
        _ensureFieldPicks();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _binding = false;
        _error = '关联失败，请稍后重试';
      });
    }
  }

  /// 绑定老患者后：姓名／性别／年龄／电话／地址切到库中值；病历号走 _mrnDisplay。
  void _applyDbPatientToForm(String ref, Map<String, Object?> db) {
    String textOf(Object? value) {
      final raw = value?.toString().trim() ?? '';
      if (raw.isEmpty || raw == '未填写') return '';
      return raw;
    }

    final name = textOf(db['name']);
    final gender = textOf(db['gender']);
    final ageRaw = textOf(db['age']);
    final age = ageRaw == '0' ? '' : ageRaw;
    final phone = textOf(db['phone']);
    final address = textOf(db['address']);

    // 同组多行姓名一并改成库中名，避免保存时只改了首行。
    for (final row in widget.rows) {
      final rowRef = patientRowRef(row);
      final inputs = _inputs[rowRef];
      if (inputs == null) continue;
      if (row.name == widget.rows.first.name || rowRef == ref) {
        inputs['name']?.text = name;
        _initial[rowRef]?['name'] = name;
      }
    }
    final inputs = _inputs[ref]!;
    inputs['gender']!.text = gender;
    inputs['ageText']!.text = age;
    inputs['phone']!.text = phone;
    inputs['address']!.text = address;
    _initial[ref]?['gender'] = gender;
    _initial[ref]?['ageText'] = age;
    _initial[ref]?['phone'] = phone;
    _initial[ref]?['address'] = address;
    if (address.isNotEmpty) _addressOpen = true;

    // 清掉这些字段上未保存的补丁，避免仍按拟新增内容写入。
    final patch = _changes[ref];
    if (patch != null) {
      for (final key in ['name', 'gender', 'ageText', 'phone', 'address']) {
        patch.remove(key);
      }
    }
  }

  Future<Map<String, String>?> _adjust(
    PaperRow row,
    String ref,
    Map<String, Object?> values, {
    String? note,
  }) async {
    final label = _rowLabel(row);
    final result = await ToothAdjustSheet.show(
      context,
      title: [
        if (widget.patientLabel != null) widget.patientLabel!,
        label,
        if (_name.isNotEmpty) _name,
      ].join(' · '),
      draft: ToothAdjustDraft([
        ToothAdjustCross(
          ref: ref,
          rowLabel: label,
          note: note,
          teeth: {
            for (final q in DentalQuadrant.values)
              q: values[q.name]?.toString() ?? '',
          },
        ),
      ]),
      onOpenImage: (_) => widget.onOpenImage?.call(row.imageId),
    );
    return result?[ref];
  }

  Future<void> _tooth(PaperRow row) async {
    final ref = patientRowRef(row);
    final result = await _adjust(
      row,
      ref,
      _toothMap(row),
      note: _locked(ref, 'visitItem') ? null : _inputs[ref]!['visitItem']!.text,
    );
    if (result != null && mounted) {
      setState(() {
        _change(ref, 'tooth', {
          for (final q in DentalQuadrant.values) q.name: result[q.name] ?? '',
        });
        if (result['note'] case final note?) {
          _inputs[ref]!['visitItem']!.text = note;
          _change(ref, 'visitItem', blankToNull(note));
        }
      });
    }
  }

  Future<void> _adjustExtraTooth(PaperRow row, _Extra extra) async {
    final result = await _adjust(
      row,
      'extra:${extra.id}',
      extra.tooth,
      note: extra.inputs['visitItem']!.text,
    );
    if (result != null && mounted) {
      setState(() {
        extra.tooth.addAll({
          for (final q in DentalQuadrant.values) q.name: result[q.name] ?? '',
        });
        if (result['note'] case final note?) {
          extra.inputs['visitItem']!.text = note;
        }
      });
    }
  }

  Future<void> _cancel() async {
    if (_saving) return;
    if (_dirty) {
      final ok = await ModernDeleteDialogManager.show(
        context,
        title: '放弃修改',
        message: '本次修改还没有保存，确定放弃吗？',
        confirmText: '放弃',
        cancelText: '继续编辑',
        icon: Icons.edit_off_outlined,
      );
      if (!ok || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _removePatient() async {
    final ok = await ModernDeleteDialogManager.show(
      context,
      title: '移除整位患者',
      message: '保存后本次草稿不再录入「${_name.isEmpty ? '这位患者' : _name}」及本次关联的牙位、收费和预约。',
      confirmText: '移除',
    );
    if (ok && mounted) await _save(removePatient: true);
  }

  Future<void> _save({bool removePatient = false}) async {
    final patches = {
      for (final entry in _changes.entries)
        entry.key: Map<String, Object?>.of(entry.value),
    };
    for (final row in widget.rows) {
      final ref = patientRowRef(row);
      final patch = patches.putIfAbsent(ref, () => {});
      if (removePatient) {
        patch.clear();
        patch['removePatient'] = true;
        continue;
      }
      for (final field in _inputs[ref]!.entries) {
        if (field.value.text != _initial[ref]?[field.key]) {
          patch[field.key] = blankToNull(field.value.text);
        }
      }
      final dateChanged =
          _inputs[ref]!['visitDate']!.text != _initial[ref]?['visitDate'];
      if (dateChanged &&
          widget.scopes.contains(AiScope.finance) &&
          (_inputs[ref]!['receivableText']!.text.trim().isNotEmpty ||
              _inputs[ref]!['receivedText']!.text.trim().isNotEmpty)) {
        patch['chargeDate'] = blankToNull(_inputs[ref]!['chargeDate']!.text);
      }
      if (_extrasJson(ref) != _initialExtras[ref] ||
          dateChanged && _extras[ref]!.any((extra) => extra.kind == 'charge')) {
        patch['extras'] = [for (final extra in _extras[ref]!) extra.toJson()];
      }
    }
    // 同一患者跨多行的姓名必须一起更新，空白续行保持空白。
    final first = widget.rows.first;
    final name = patches[patientRowRef(first)]?['name'];
    if (name is String) {
      for (final row in widget.rows.skip(1)) {
        if (row.name == first.name) patches[patientRowRef(row)]!['name'] = name;
      }
    }
    for (final patch in patches.values) {
      final error = validatePatientPatch(patch);
      if (error != null) {
        setState(() => _error = error);
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(patches);
    if (!mounted) return;
    if (error == null) {
      _ensureFieldPicks();
      final picks = <String, String>{
        for (final c in _activeConflicts)
          if (c['key'] != null)
            c['key'].toString(): _fieldPicks[c['key'].toString()] ?? 'db',
        for (final key in _activeFills) key: _fieldPicks[key] ?? 'paper',
      };
      if (picks.isNotEmpty && widget.onResolveFields != null) {
        await widget.onResolveFields!(picks);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Widget _block(String title, List<Widget> children, {Widget? trailing}) =>
      Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: AssistantVisual.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AssistantVisual.line),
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
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );

  Widget _header() {
    final first = widget.rows.first;
    final rows = widget.rows.map(_rowLabel).toSet().join('、');
    return Material(
      color: AssistantVisual.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '编辑患者草稿',
                    style: AssistantVisual.detailTitle,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: '取消编辑',
                  onPressed: (_saving || _binding) ? null : _cancel,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      key: const ValueKey('edit-header-label'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AssistantVisual.blueLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        [
                          if (widget.patientLabel != null) widget.patientLabel!,
                          rows,
                          if (_name.isNotEmpty) _name,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AssistantVisual.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed:
                        widget.onOpenImage == null
                            ? null
                            : () => widget.onOpenImage?.call(first.imageId),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AssistantVisual.primary,
                      backgroundColor: Colors.white,
                      side: const BorderSide(
                        color: AssistantVisual.primary,
                        width: 1.2,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 36),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text('查看原图 ›'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _ageHint() {
    if (!_isExisting) return null;
    final text = blankToNull(_dbAgeValue?.toString());
    final age = text == null ? null : parsePaperAge(text);
    return age == null || age == 0 ? null : '留空沿用 $age';
  }

  List<Widget> _patientBlock(PaperRow first) {
    final ref = patientRowRef(first);
    final mrn = _mrnDisplay;
    final address = _inputs[ref]!['address']!;
    final nameLocked = _locked(ref, 'name');
    return [
      _block('患者信息', [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            key: ValueKey('edit-mode-${_isExisting ? 'update' : 'create'}'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color:
                  _isExisting
                      ? AssistantVisual.blueLight
                      : const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _isExisting ? '更新患者（已关联库中记录）' : '拟新增患者',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color:
                    _isExisting
                        ? AssistantVisual.primary
                        : const Color(0xFFEF6C00),
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: _input(
                _inputs[ref]!['name']!,
                key: ValueKey('edit-$ref-name'),
                label: '姓名',
                locked: nameLocked,
                suffix:
                    _canSearchExisting
                        ? IconButton(
                          key: const ValueKey('edit-search-existing'),
                          tooltip: '搜索已有患者',
                          onPressed: _binding ? null : _searchExistingPatient,
                          icon: Icon(
                            _binding
                                ? Icons.hourglass_top
                                : Icons.person_search_outlined,
                            size: 20,
                            color: AssistantVisual.primary,
                          ),
                        )
                        : null,
              ),
            ),
            _gap(),
            Expanded(flex: 3, child: _gender(first)),
            _gap(),
            Expanded(
              flex: 3,
              child: _field(
                first,
                'ageText',
                '年龄',
                keyboard: TextInputType.number,
                hint: _ageHint(),
              ),
            ),
          ],
        ),
        _gap(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: _field(
                first,
                'phone',
                '电话',
                keyboard: TextInputType.phone,
              ),
            ),
            _gap(),
            Expanded(
              flex: 4,
              // 病历号只读：已有患者显示库中号；新患者显示按 max+1 预分配的号。
              child: InputDecorator(
                key: const ValueKey('edit-medicalRecordNumber'),
                decoration: _decoration('病历号', locked: true),
                child: Text(
                  mrn ?? (_isExisting ? '未填写' : '生成中…'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        mrn == null
                            ? AssistantVisual.quiet
                            : AssistantVisual.muted,
                  ),
                ),
              ),
            ),
          ],
        ),
        _gap(),
        if (_addressOpen || address.text.trim().isNotEmpty)
          _field(first, 'address', '地址', keyboard: TextInputType.multiline)
        else
          InkWell(
            key: const ValueKey('edit-address-expand'),
            onTap:
                _saving || _locked(ref, 'address')
                    ? null
                    : () => setState(() => _addressOpen = true),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '地址',
                      style: TextStyle(
                        fontSize: 12,
                        color: AssistantVisual.muted,
                      ),
                    ),
                    TextSpan(
                      text: ' —— 展开填写（选填）',
                      style: TextStyle(
                        fontSize: 14,
                        color: AssistantVisual.quiet,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_isExisting && _dbFields != null) ...[
          _gap(),
          _compareCard(first),
          _gap(),
          _appendHistoryBanner(),
        ],
        if (nameLocked)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '已发起保存，仅可查看',
              style: TextStyle(fontSize: 12, color: AssistantVisual.muted),
            ),
          ),
      ]),
    ];
  }

  Widget _appendHistoryBanner() {
    final hist = _activeHistory;
    final dental = hist?['dentalRows'] ?? 0;
    final charges = hist?['charges'] ?? 0;
    final appts = hist?['appointments'] ?? 0;
    final canOpenDetails =
        _activePatientId != null && widget.onLoadHistoryDetails != null;
    String line(String label, int count, String unit) =>
        count > 0
            ? '$label：库中已有 $count $unit，本次将追加到后面'
            : '$label：库中暂无，本次将写入该患者';
    return Container(
      key: const ValueKey('edit-append-history-hint'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFA5D6A7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.merge_type, size: 16, color: Color(0xFF2E7D32)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '追加到库中患者（更新合并，不覆盖旧史）',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF2E7D32),
                  ),
                ),
              ),
              if (canOpenDetails)
                TextButton(
                  key: const ValueKey('edit-history-details'),
                  onPressed: _openHistoryDetails,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: const Color(0xFF2E7D32),
                  ),
                  child: const Text(
                    '详情',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            line('牙位', dental, '行'),
            style: const TextStyle(
              fontSize: 11,
              height: 1.45,
              color: AssistantVisual.ink,
            ),
          ),
          Text(
            line('收费', charges, '笔'),
            style: const TextStyle(
              fontSize: 11,
              height: 1.45,
              color: AssistantVisual.ink,
            ),
          ),
          Text(
            line('预约', appts, '条'),
            style: const TextStyle(
              fontSize: 11,
              height: 1.45,
              color: AssistantVisual.ink,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openHistoryDetails() async {
    final id = _activePatientId;
    final load = widget.onLoadHistoryDetails;
    if (id == null || load == null) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder:
          (_) => const Center(
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ),
    );
    Map<String, Object?>? details;
    String? error;
    try {
      details = await load(id);
    } catch (_) {
      error = '加载失败，请稍后重试';
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (!mounted) return;
    await showAssistantSheet<void>(
      context: context,
      title: '库中病史详情',
      body:
          (_) =>
              error != null
                  ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      error,
                      style: const TextStyle(color: Color(0xFFC62828)),
                    ),
                  )
                  : _historyDetailsBody(details ?? const {}),
    );
  }

  Widget _historyDetailsBody(Map<String, Object?> details) {
    final dental = details['dental'];
    final charges = details['charges'];
    final appts = details['appointments'];
    List<Map<String, Object?>> asMaps(Object? raw) {
      if (raw is! List) return const [];
      return [
        for (final e in raw)
          if (e is Map)
            {for (final entry in e.entries) entry.key.toString(): entry.value},
      ];
    }

    final dentalRows = asMaps(dental);
    final chargeRows = asMaps(charges);
    final apptRows = asMaps(appts);

    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AssistantVisual.ink,
            ),
          ),
          const SizedBox(height: 6),
          if (children.isEmpty)
            const Text(
              '暂无记录',
              style: TextStyle(fontSize: 11, color: AssistantVisual.muted),
            )
          else
            ...children,
        ],
      ),
    );

    Widget bullet(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          height: 1.45,
          color: AssistantVisual.ink,
        ),
      ),
    );

    final dentalWidgets = <Widget>[];
    for (final row in dentalRows) {
      final date = row['date']?.toString() ?? '';
      final crosses = row['crosses'];
      final list = asMaps(crosses);
      dentalWidgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                date.isEmpty ? '日期未填' : date,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AssistantVisual.ink,
                ),
              ),
              if (list.isEmpty)
                bullet('（该行无十字）')
              else
                for (final c in list)
                  bullet('第 ${c['slot'] ?? '?'} 个：${c['text'] ?? ''}'),
            ],
          ),
        ),
      );
    }

    String yuan(Object? v) {
      if (v is num) {
        final n = v.toDouble();
        return n == n.roundToDouble()
            ? n.toStringAsFixed(0)
            : n.toStringAsFixed(2);
      }
      return v?.toString() ?? '0';
    }

    return Column(
      key: const ValueKey('edit-history-details-body'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '仅库中已有牙位／收费／预约，不含上方基本信息。本次纸上内容仍追加到这些记录后面。',
          style: TextStyle(
            fontSize: 10,
            height: 1.4,
            color: AssistantVisual.muted,
          ),
        ),
        const SizedBox(height: 10),
        section('牙位（${dentalRows.length} 行）', dentalWidgets),
        section('收费（${chargeRows.length} 笔）', [
          for (final c in chargeRows)
            bullet(
              '${c['date'] ?? ''} · ${c['item'] ?? '未填项目'} · '
              '应收 ${yuan(c['itemPrice'])} / 实收 ${yuan(c['totalPrice'])}',
            ),
        ]),
        section('预约（${apptRows.length} 条）', [
          for (final a in apptRows)
            bullet(
              '${a['date'] ?? ''} ${a['time'] ?? ''} · '
              '${(a['treatment']?.toString().trim().isEmpty ?? true) ? '未填项目' : a['treatment']}',
            ),
        ]),
      ],
    );
  }

  Widget _compareCard(PaperRow first) {
    _ensureFieldPicks();
    final db = _dbFields ?? const <String, Object?>{};
    final conflictKeys = {
      for (final c in _activeConflicts)
        if (c['key'] != null) c['key'].toString(): c,
    };
    final fillKeys = _activeFills.toSet();

    String paperOf(String key) {
      final snap = _paperSnapshot;
      if (snap != null) {
        if (key == 'medicalRecordNumber') {
          return blankToNull(snap['medicalRecordNumber']) ?? '未填写';
        }
        final mapped = switch (key) {
          'name' => snap['name'],
          'gender' => snap['gender'],
          'age' => snap['age'],
          'phone' => snap['phone'],
          'address' => snap['address'],
          _ => null,
        };
        final text = mapped?.trim() ?? '';
        return text.isEmpty ? '未填写' : text;
      }
      final c = conflictKeys[key];
      if (c != null) {
        final p = blankToNull(c['paper']?.toString());
        if (p != null) return p;
      }
      final ref = patientRowRef(first);
      if (key == 'name') return _name.isEmpty ? '未填写' : _name;
      if (key == 'gender') {
        final g = _inputs[ref]!['gender']!.text.trim();
        return g.isEmpty ? '未填写' : g;
      }
      if (key == 'age') {
        final a = _inputs[ref]!['ageText']!.text.trim();
        return a.isEmpty ? '未填写' : a;
      }
      if (key == 'phone') {
        final p = _inputs[ref]!['phone']!.text.trim();
        return p.isEmpty ? '未填写' : p;
      }
      if (key == 'address') {
        final a = _inputs[ref]!['address']!.text.trim();
        return a.isEmpty ? '未填写' : a;
      }
      return '未填写';
    }

    String dbOf(String key) {
      final c = conflictKeys[key];
      if (c != null) {
        final d = blankToNull(c['db']?.toString());
        if (d != null) return d;
      }
      if (key == 'medicalRecordNumber') {
        return blankToNull(db['medicalRecordNumber']?.toString()) ?? '未填写';
      }
      if (key == 'age') {
        final raw = db['age']?.toString().trim() ?? '';
        if (raw.isEmpty || raw == '0') return '未填写';
        return raw;
      }
      return blankToNull(db[key]?.toString()) ?? '未填写';
    }

    String statusOf(String? key) {
      if (key == null) return 'same';
      // 绑定后病历号永远保留库中号码，不可改用纸上/新算号。
      if (key == 'medicalRecordNumber') return 'keep';
      final pick = _fieldPicks[key];
      if (conflictKeys.containsKey(key)) {
        return pick == 'paper' ? 'update' : 'keep';
      }
      if (fillKeys.contains(key)) {
        return pick == 'db' ? 'nofill' : 'fill';
      }
      return 'same';
    }

    final rows = <(String, String?, String, String)>[
      ('姓名', 'name', dbOf('name'), paperOf('name')),
      ('性别', 'gender', dbOf('gender'), paperOf('gender')),
      ('年龄', 'age', dbOf('age'), paperOf('age')),
      ('电话', 'phone', dbOf('phone'), paperOf('phone')),
      ('地址', 'address', dbOf('address'), paperOf('address')),
      (
        '病历号',
        'medicalRecordNumber',
        dbOf('medicalRecordNumber'),
        paperOf('medicalRecordNumber'),
      ),
    ];

    const legend = TextStyle(fontSize: 10, color: AssistantVisual.muted);
    const valueStyle = TextStyle(
      fontSize: 11,
      height: 1.35,
      color: AssistantVisual.ink,
    );

    Widget side(String? key, String text, String status, {required bool old}) {
      final choosable =
          key != null &&
          key != 'medicalRecordNumber' &&
          (conflictKeys.containsKey(key) || fillKeys.contains(key));
      final (Color? tint, String? tag) = switch (status) {
        'keep' when old => (fieldChoiceTint('keep'), 'keep'),
        'nofill' when old => (fieldChoiceTint('nofill'), 'nofill'),
        'update' when !old => (fieldChoiceTint('update'), 'update'),
        'fill' when !old => (fieldChoiceTint('fill'), 'fill'),
        'same' when old && key != null && text.isNotEmpty && text != '未填写' => (
          fieldChoiceTint('keep'),
          'keep',
        ),
        _ => (null, null),
      };
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Material(
            color: tint ?? Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap:
                  choosable
                      ? () => setState(
                        () => _fieldPicks[key] = old ? 'db' : 'paper',
                      )
                      : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, softWrap: true, style: valueStyle),
                    if (tag != null) FieldChoiceTag(tag, dense: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey('edit-old-new-compare'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: AssistantVisual.soft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AssistantVisual.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '新旧对比 · 将写入库中',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AssistantVisual.ink,
            ),
          ),
          const SizedBox(height: 4),
          const Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FieldChoiceTag('keep', dense: true),
              Text('保留库中', style: legend),
              FieldChoiceTag('update', dense: true),
              Text('改用纸上', style: legend),
              FieldChoiceTag('fill', dense: true),
              Text('补上', style: legend),
              FieldChoiceTag('nofill', dense: true),
              Text('不补', style: legend),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '姓名等差异默认保留库中；点两侧或右侧按钮可改用纸上。保存后与卡片「新旧资料对比」一致。',
            style: TextStyle(
              fontSize: 10,
              height: 1.4,
              color: AssistantVisual.muted,
            ),
          ),
          const SizedBox(height: 8),
          const Row(
            children: [
              SizedBox(width: 40, child: Text('字段', style: legend)),
              Expanded(child: Text('库中（旧）', style: legend)),
              Expanded(child: Text('纸上（新）', style: legend)),
              SizedBox(width: 52, child: Text('将写入', style: legend)),
            ],
          ),
          const Divider(height: 10, color: AssistantVisual.line),
          for (final (label, key, old, paper) in rows) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AssistantVisual.ink,
                    ),
                  ),
                ),
                side(key, old, statusOf(key), old: true),
                side(key, paper, statusOf(key), old: false),
                SizedBox(
                  width: 52,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child:
                        key != null &&
                                key != 'medicalRecordNumber' &&
                                (conflictKeys.containsKey(key) ||
                                    fillKeys.contains(key))
                            ? FieldChoiceSwitch(
                              key: ValueKey('edit-compare-switch-$key'),
                              conflict: conflictKeys.containsKey(key),
                              usePaper:
                                  (_fieldPicks[key] ??
                                      (conflictKeys.containsKey(key)
                                          ? 'db'
                                          : 'paper')) ==
                                  'paper',
                              primary: AssistantVisual.primary,
                              onToggle:
                                  () => setState(() {
                                    final cur =
                                        _fieldPicks[key] ??
                                        (conflictKeys.containsKey(key)
                                            ? 'db'
                                            : 'paper');
                                    _fieldPicks[key] =
                                        cur == 'paper' ? 'db' : 'paper';
                                  }),
                            )
                            : Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child:
                                  key == 'medicalRecordNumber' ||
                                          key == null ||
                                          label == '病历号' ||
                                          old == paper
                                      ? const FieldChoiceTag(
                                        'keep',
                                        dense: true,
                                      )
                                      : const Text(
                                        '—',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF8A8F98),
                                        ),
                                      ),
                            ),
                  ),
                ),
              ],
            ),
            const Divider(height: 12, color: AssistantVisual.line),
          ],
        ],
      ),
    );
  }

  Widget _visitDate(List<PaperRow> rows) {
    final ref = patientRowRef(rows.first);
    return _dateInput(
      _inputs[ref]!['visitDate']!,
      key: ValueKey('edit-$ref-visitDate'),
      label: '就诊日期',
      locked: rows.any((row) => _locked(patientRowRef(row), 'visitDate')),
    );
  }

  Widget _teethBlock(List<PaperRow> rows) {
    final groupKey = patientRowRef(rows.first);
    final entries = <(PaperRow, _Extra?)>[
      for (final row in rows) ...[
        if (row.tooth?.hasMark == true ||
            row.tooth?.needsCheck == true ||
            blankToNull(row.visitItem) != null ||
            _changes[patientRowRef(row)]?.containsKey('tooth') == true)
          (row, null),
        for (final extra in _extras[patientRowRef(row)]!)
          if (extra.kind == 'tooth') (row, extra),
      ],
    ];
    if (entries.isEmpty) entries.add((rows.first, null));
    String entryKey((PaperRow, _Extra?) entry) => switch (entry.$2) {
      final extra? => 'extra:${extra.id}',
      null => patientRowRef(entry.$1),
    };
    final index = entries.indexWhere(
      (entry) => entryKey(entry) == _selectedTeeth[groupKey],
    );
    final selected = entries[index < 0 ? 0 : index];
    final row = selected.$1;
    final extra = selected.$2;
    final ref = patientRowRef(row);
    return KeyedSubtree(
      key: ValueKey('edit-teeth-group-$groupKey'),
      child: _block('牙位／治疗', [
        _visitDate(rows),
        if (rows.length > 1)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '此日期用于本组牙位；每笔收费日期可在收费区单独调整。',
              style: TextStyle(fontSize: 11, color: AssistantVisual.muted),
            ),
          ),
        if (entries.length > 1) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (i, entry) in entries.indexed)
                ChoiceChip(
                  key: ValueKey('edit-tooth-tab-${entryKey(entry)}'),
                  label: Text('十字 ${i + 1}'),
                  selected: entry == selected,
                  onSelected:
                      _saving
                          ? null
                          : (_) => setState(
                            () => _selectedTeeth[groupKey] = entryKey(entry),
                          ),
                ),
            ],
          ),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                '当前十字 · ${_rowLabel(row)}',
                style: AssistantVisual.detailLabel,
              ),
            ),
            if (widget.onOpenImage != null)
              TextButton(
                onPressed: () => widget.onOpenImage?.call(row.imageId),
                child: const Text('查看原图 ›'),
              ),
          ],
        ),
        if (extra == null)
          _section(
            row,
            '牙位／治疗',
            'removeTooth',
            _toothBody(
              crossKey: ValueKey('edit-$ref-cross'),
              teeth: _toothMap(row),
              locked: _locked(ref, 'tooth'),
              onAdjust: () => _tooth(row),
              item: _field(
                row,
                'visitItem',
                '就诊项目',
                keyboard: TextInputType.multiline,
              ),
            ),
          )
        else
          _extraCard(row, extra, '牙位／治疗'),
        _addButton(
          '添加牙位',
          ValueKey('addTooth-$ref'),
          _locked(ref, 'tooth') ? null : () => _addExtra(row, 'tooth'),
        ),
      ]),
    );
  }

  Widget _chargesBlock() => KeyedSubtree(
    key: const ValueKey('edit-charge-group'),
    child: _block('收费', [
      for (final row in widget.rows) ...[
        Text('收费 · ${_rowLabel(row)}', style: AssistantVisual.detailLabel),
        _section(
          row,
          '收费',
          'removeCharge',
          _chargeBody(
            date: _inputs[patientRowRef(row)]!['chargeDate']!,
            item: _inputs[patientRowRef(row)]!['chargeItem']!,
            receivable: _inputs[patientRowRef(row)]!['receivableText']!,
            received: _inputs[patientRowRef(row)]!['receivedText']!,
            payment: _inputs[patientRowRef(row)]!['paymentMethod']!.text,
            onPayment: (value) {
              _inputs[patientRowRef(row)]!['paymentMethod']!.text = value;
              _change(patientRowRef(row), 'paymentMethod', blankToNull(value));
            },
            keyPrefix: 'edit-${patientRowRef(row)}',
            locked: (field) => _locked(patientRowRef(row), field),
            itemHint: '空白时沿用就诊项目',
          ),
        ),
        for (final extra in _extras[patientRowRef(row)]!.where(
          (e) => e.kind == 'charge',
        ))
          _extraCard(row, extra, '收费'),
        _addButton(
          '添加收费',
          ValueKey('addCharge-${patientRowRef(row)}'),
          () => _addExtra(row, 'charge'),
        ),
      ],
    ]),
  );

  Widget _appointmentsBlock() => _block('预约', [
    for (final row in widget.rows) ...[
      Text(_rowLabel(row), style: AssistantVisual.detailLabel),
      _section(
        row,
        '预约',
        'removeAppointment',
        _appointmentBody(
          date: _inputs[patientRowRef(row)]!['appointmentDate']!,
          time: _inputs[patientRowRef(row)]!['appointmentTime']!,
          item: _inputs[patientRowRef(row)]!['appointmentItem']!,
          keyPrefix: 'edit-${patientRowRef(row)}',
          locked: (field) => _locked(patientRowRef(row), field),
        ),
      ),
      for (final extra in _extras[patientRowRef(row)]!.where(
        (e) => e.kind == 'appointment',
      ))
        _extraCard(row, extra, '预约'),
      _addButton(
        '添加预约',
        ValueKey('addAppointment-${patientRowRef(row)}'),
        () => _addExtra(row, 'appointment'),
      ),
    ],
  ]);

  @override
  Widget build(BuildContext context) {
    final first = widget.rows.first;
    return PopScope(
      canPop: !_saving && !_binding && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .9,
            ),
            child: ColoredBox(
              color: AssistantVisual.bg,
              child: Stack(
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _header(),
                      const Divider(height: 1, color: AssistantVisual.line),
                      Flexible(
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 12),
                          children: [
                            if (widget.scopes.contains(AiScope.patient))
                              ..._patientBlock(first),
                            if (widget.scopes.contains(AiScope.patient))
                              for (final rows in _visitGroups)
                                _teethBlock(rows),
                            if (widget.scopes.contains(AiScope.finance))
                              _chargesBlock(),
                            if (widget.scopes.contains(AiScope.appointment))
                              _appointmentsBlock(),
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Center(
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.red,
                                  ),
                                  onPressed:
                                      _saving ||
                                              widget.locks.values.any(
                                                (fields) => fields.contains(
                                                  'removePatient',
                                                ),
                                              )
                                          ? null
                                          : _removePatient,
                                  icon: const Icon(Icons.delete_outline),
                                  label: const Text('移除整位患者及本次关联项目'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_error != null)
                        Container(
                          width: double.infinity,
                          color: AssistantVisual.redLight,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      Material(
                        color: AssistantVisual.surface,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: OutlinedButton(
                                  key: const ValueKey('edit-cancel'),
                                  onPressed:
                                      (_saving || _binding) ? null : _cancel,
                                  style: _outlineNeutral,
                                  child: const Text('取消'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 3,
                                child: FilledButton(
                                  onPressed:
                                      (_saving || _binding) ? null : _save,
                                  child: Text(
                                    _binding
                                        ? '关联中…'
                                        : (_saving ? '保存中…' : '保存草稿'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_binding)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.22),
                        child: const Center(
                          child: Card(
                            elevation: 3,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(28, 22, 28, 22),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  ),
                                  SizedBox(height: 14),
                                  Text(
                                    '正在关联患者…',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AssistantVisual.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
