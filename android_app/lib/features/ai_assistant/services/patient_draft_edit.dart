import '../ai_rules.dart';
import 'record_workflow.dart';
import 'patient_phone_rules.dart';

const patientEditFields = {
  'name',
  'gender',
  'ageText',
  'phone',
  'address',
  'visitDate',
  'chargeDate',
  'visitItem',
  'tooth',
  'chargeItem',
  'receivableText',
  'receivedText',
  'paymentMethod',
  'appointmentDate',
  'appointmentTime',
  'appointmentItem',
  'extras',
  'removePatient',
  'removeCharge',
  'removeTooth',
  'removeAppointment',
};

const patientSectionFields = {
  'patient': {'name', 'gender', 'ageText', 'phone', 'address'},
  'charge': {
    'chargeDate',
    'chargeItem',
    'receivableText',
    'receivedText',
    'paymentMethod',
    'removeCharge',
  },
  'tooth': {'tooth', 'visitItem', 'removeTooth'},
  'appointment': {
    'appointmentDate',
    'appointmentTime',
    'appointmentItem',
    'removeAppointment',
  },
};

/// 编辑表单“+ 添加”的附加条目：每种条目可写的字段。
const patientExtraFields = {
  'tooth': {'tooth', 'visitItem'},
  'charge': {
    'chargeDate',
    'chargeItem',
    'receivableText',
    'receivedText',
    'paymentMethod',
  },
  'appointment': {'appointmentDate', 'appointmentTime', 'appointmentItem'},
};

/// 一行人工编辑里的附加条目（`extras`），格式不对的条目忽略。
List<Map<String, Object?>> patientExtrasOf(Map<String, Object?>? patch) {
  final raw = patch?['extras'];
  if (raw is! List) return const [];
  return [
    for (final entry in raw)
      if (entry is Map &&
          entry['id'] is String &&
          patientExtraFields.containsKey(entry['kind']))
        {
          'id': entry['id'],
          'kind': entry['kind'],
          for (final field in entry.entries)
            if (patientExtraFields[entry['kind']]!.contains(field.key) &&
                (field.value == null ||
                    field.value is String ||
                    field.key == 'tooth' && field.value is Map))
              field.key as String:
                  field.value is Map
                      ? {
                        for (final q in (field.value as Map).entries)
                          q.key.toString(): '${q.value ?? ''}',
                      }
                      : field.value,
        },
  ];
}

ToothCross? _extraTooth(Map<String, Object?> extra) {
  final raw = extra['tooth'];
  final note = blankToNull(extra['visitItem']?.toString()) ?? '';
  if (raw is! Map) return null;
  return ToothCross(
    topLeft: '${raw['topLeft'] ?? ''}',
    topRight: '${raw['topRight'] ?? ''}',
    bottomLeft: '${raw['bottomLeft'] ?? ''}',
    bottomRight: '${raw['bottomRight'] ?? ''}',
    note: note,
  );
}

/// 附加条目展开成紧跟所在纸面行的续行：沿用姓名和就诊日期，同属这位患者。
PaperRow _extraRow(PaperRow base, Map<String, Object?> extra) {
  String? text(String key) => blankToNull(extra[key]?.toString());
  final kind = extra['kind'];
  return PaperRow(
    imageId: base.imageId,
    rowIndex: base.rowIndex,
    name: base.name,
    recordNumber: base.recordNumber,
    visitDate: base.visitDate,
    chargeDate: kind == 'charge' ? text('chargeDate') ?? base.visitDate : null,
    tooth: kind == 'tooth' ? _extraTooth(extra) : null,
    visitItem: kind == 'tooth' ? text('visitItem') : null,
    chargeItem: kind == 'charge' ? text('chargeItem') : null,
    receivableText: kind == 'charge' ? text('receivableText') : null,
    receivedText: kind == 'charge' ? text('receivedText') : null,
    paymentMethod: kind == 'charge' ? text('paymentMethod') : null,
    appointmentDate: kind == 'appointment' ? text('appointmentDate') : null,
    appointmentTime: kind == 'appointment' ? text('appointmentTime') : null,
    appointmentItem: kind == 'appointment' ? text('appointmentItem') : null,
    continuesPrevious: true,
    strikeUncertain: base.strikeUncertain,
    strikeNote: base.strikeNote,
    extraId: extra['id'] as String,
  );
}

String patientRowRef(PaperRow row) => '${row.imageId}#${row.rowIndex}';

/// 人工覆盖按图片和原始行号保存；模型修订不能覆盖已确认的字段或恢复移除项。
/// [includeExtras] 为 true 时，把“+ 添加”的条目展开成紧跟其后的附加行；
/// 要写回识别行（current.rows）或给编辑表单用时传 false。
List<PaperRow> applyPatientEdits(
  List<PaperRow> rows,
  Map<String, Map<String, Object?>> edits, {
  bool showRemoved = false,
  bool includeExtras = true,
}) => [
  for (final row in rows) ...[
    _apply(row, edits[patientRowRef(row)] ?? const {}, showRemoved),
    if (includeExtras && !row.voided && row.extraId == null)
      for (final extra in patientExtrasOf(edits[patientRowRef(row)]))
        _extraRow(
          _apply(row, edits[patientRowRef(row)] ?? const {}, showRemoved),
          extra,
        ),
  ],
];

PaperRow _apply(PaperRow row, Map<String, Object?> patch, bool showRemoved) {
  String? value(String key, String? original) =>
      patch.containsKey(key) ? blankToNull(patch[key]?.toString()) : original;
  final removeCharge = !showRemoved && patch['removeCharge'] == true;
  final removeTooth = !showRemoved && patch['removeTooth'] == true;
  final removeAppointment = !showRemoved && patch['removeAppointment'] == true;
  var tooth = row.tooth;
  if (patch.containsKey('tooth')) {
    final raw = patch['tooth'];
    tooth =
        raw is Map
            ? ToothCross(
              topLeft: '${raw['topLeft'] ?? ''}',
              topRight: '${raw['topRight'] ?? ''}',
              bottomLeft: '${raw['bottomLeft'] ?? ''}',
              bottomRight: '${raw['bottomRight'] ?? ''}',
              note: value('visitItem', row.visitItem) ?? '',
            )
            : null;
  } else if (patch.containsKey('visitItem') && tooth != null) {
    tooth = ToothCross(
      topLeft: tooth.topLeft,
      topRight: tooth.topRight,
      bottomLeft: tooth.bottomLeft,
      bottomRight: tooth.bottomRight,
      note: value('visitItem', row.visitItem) ?? '',
      uncertain: tooth.uncertain,
      checkReason: tooth.checkReason,
    );
  }
  return PaperRow(
    imageId: row.imageId,
    rowIndex: row.rowIndex,
    rawText: row.rawText,
    name: value('name', row.name),
    recordNumber: row.recordNumber,
    gender: value('gender', row.gender),
    ageText: value('ageText', row.ageText),
    phone: value('phone', row.phone),
    address: value('address', row.address),
    visitDate: value('visitDate', row.visitDate),
    chargeDate: value('chargeDate', row.chargeDate),
    tooth: removeTooth ? null : tooth,
    visitItem: removeTooth ? null : value('visitItem', row.visitItem),
    chargeItem: removeCharge ? null : value('chargeItem', row.chargeItem),
    receivableText:
        removeCharge ? null : value('receivableText', row.receivableText),
    receivedText: removeCharge ? null : value('receivedText', row.receivedText),
    paymentMethod:
        removeCharge ? null : value('paymentMethod', row.paymentMethod),
    appointmentDate:
        removeAppointment
            ? null
            : value('appointmentDate', row.appointmentDate),
    appointmentItem:
        removeAppointment
            ? null
            : value('appointmentItem', row.appointmentItem),
    appointmentTime:
        removeAppointment
            ? null
            : value('appointmentTime', row.appointmentTime),
    continuesPrevious: row.continuesPrevious,
    uncertainFields: [
      for (final field in row.uncertainFields)
        if (!patch.containsKey(field)) field,
    ],
    voided: row.voided,
    strikeUncertain: row.strikeUncertain,
    strikeNote: row.strikeNote,
    materialName: row.materialName,
    specification: row.specification,
    quantityText: row.quantityText,
    unit: row.unit,
    unitPriceText: row.unitPriceText,
    materialType: row.materialType,
    extraId: row.extraId,
  );
}

Map<String, Map<String, Object?>> parsePatientEdits(Object? raw) => {
  if (raw is Map)
    for (final entry in raw.entries)
      if (entry.key is String && entry.value is Map)
        entry.key as String: {
          for (final field in (entry.value as Map).entries)
            if (patientEditFields.contains(field.key) &&
                field.key != 'extras' &&
                (field.value == null ||
                    field.value is String ||
                    field.value is bool ||
                    field.key == 'tooth' && field.value is Map))
              field.key as String: field.value,
          if ((entry.value as Map)['extras'] is List)
            'extras': patientExtrasOf({
              'extras': (entry.value as Map)['extras'],
            }),
        },
};

/// 已发起保存的部分保留原输入，避免改变原操作号对应的载荷。
Map<String, Set<String>> patientEditLocks(EntryDraft draft, DraftItem head) {
  final refs = sourceRowRefs(head.source);
  final locks = {for (final ref in refs) ref: <String>{}};
  for (final item in recordItems(draft, head.groupKey ?? head.id)) {
    if (item.operationId == null && !isSubmittedItem(item)) continue;
    for (final ref in refs) {
      final fields = locks[ref];
      if (fields == null) continue;
      fields.add('removePatient');
      // 姓名／身份变化会改变所有子项归属，患者资料在已有操作后锁定。
      fields.addAll(patientSectionFields['patient']!);
      fields.add('visitDate');
      final extra = item.fields['extraId'];
      if (extra is String) {
        // 附加条目只锁它自己，不影响同一行的原条目。
        if (sourceRowRefs(item.source).contains(ref)) {
          fields.add('extra:$extra');
        }
        continue;
      }
      if (sourceRowRefs(item.source).contains(ref)) {
        fields.addAll(patientSectionFields[item.kind] ?? const <String>{});
        if (item.kind == 'charge') fields.addAll({'visitItem', 'removeTooth'});
        if (item.kind == 'appointment') {
          fields.addAll({'tooth', 'visitItem', 'removeTooth'});
        }
      }
    }
  }
  return locks;
}

String formatDraftAge(Object? raw) {
  final text = blankToNull(raw?.toString());
  final age = text == null ? 0 : parsePaperAge(text);
  return age == 0
      ? '0（未填写）'
      : age == null
      ? text ?? '0（未填写）'
      : '$age 岁';
}

String patientDraftAge(DraftItem item) {
  return patientFieldWillWriteShown(
    item,
    'age',
    format: formatDraftAge,
    empty: '0（未填写）',
  );
}

String? validatePatientPatch(Map<String, Object?> patch) {
  for (final entry in patch.entries) {
    final key = entry.key;
    final value = entry.value;
    if (!patientEditFields.contains(key)) return '不支持修改字段 $key';
    if (key == 'extras') {
      final error = _validateExtras(value);
      if (error != null) return error;
      continue;
    }
    if (key.startsWith('remove')) {
      if (value is! bool) return '移除标记无效';
      continue;
    }
    // 移除本身不要求先修好该项的识别错误；快照仅用于撤销。
    if (patientSectionFields.entries.any(
      (section) =>
          section.value.contains(key) &&
          section.value.any(
            (flag) => flag.startsWith('remove') && patch[flag] == true,
          ),
    )) {
      continue;
    }
    if (key == 'tooth') {
      if (value != null &&
          (value is! Map ||
              value.entries.any(
                (entry) =>
                    !{
                      'topLeft',
                      'topRight',
                      'bottomLeft',
                      'bottomRight',
                    }.contains(entry.key) ||
                    entry.value is! String,
              ))) {
        return '牙位格式无效';
      }
      continue;
    }
    if (value != null && value is! String) return '字段 $key 格式无效';
    final text = blankToNull(value as String?);
    if (key == 'name' && text == null) return '姓名不能为空';
    if (key == 'gender' &&
        text != null &&
        !patientGenderValues.contains(text)) {
      return '请选择性别';
    }
    if (key == 'ageText' && text != null && parsePaperAge(text) == null) {
      return '年龄必须是非负整数，未填写可留空';
    }
    if (key == 'phone' && text != null) {
      final error = invalidPatientPhoneMessage(text);
      if (error != null) return error;
    }
    if ((key == 'visitDate' ||
            key == 'appointmentDate' ||
            key == 'chargeDate') &&
        text != null &&
        parseDateOnly(text) == null) {
      return '日期格式应为 YYYY-MM-DD';
    }
    if (key == 'visitDate' && text == null) return '就诊日期不能为空';
    if (key == 'chargeDate' && text == null) return '收费日期不能为空';
    if (key == 'appointmentTime' &&
        text != null &&
        parseAppointmentTime(text) == null) {
      return '预约时间格式应为 HH:mm';
    }
    if ((key == 'receivableText' || key == 'receivedText') && text != null) {
      final amount = parseMoney(text);
      if (amount == null || !amount.isFinite || amount < 0) return '金额必须是非负数字';
    }
    if (key == 'paymentMethod' &&
        text != null &&
        !paymentMethodChoices.contains(text)) {
      return '请选择支付方式';
    }
  }
  return null;
}

String? _validateExtras(Object? value) {
  if (value is! List) return '新增条目格式无效';
  final ids = <String>{};
  for (final raw in value) {
    if (raw is! Map || raw['id'] is! String || !ids.add(raw['id'] as String)) {
      return '新增条目格式无效';
    }
    final kind = raw['kind'];
    final allowed = patientExtraFields[kind];
    if (allowed == null) return '新增条目格式无效';
    final fields = <String, Object?>{};
    for (final entry in raw.entries) {
      if (entry.key == 'id' || entry.key == 'kind') continue;
      if (!allowed.contains(entry.key)) return '新增条目格式无效';
      fields[entry.key as String] = entry.value;
    }
    final error = validatePatientPatch(fields);
    if (error != null) return error;
    String? text(String key) => blankToNull(fields[key]?.toString());
    switch (kind) {
      case 'tooth':
        final tooth = fields['tooth'];
        final hasCross =
            tooth is Map &&
            tooth.values.any((v) => blankToNull(v?.toString()) != null);
        if (!hasCross && text('visitItem') == null) {
          return '新增的牙位／治疗还没填写，请点十字选牙位或填写就诊项目';
        }
      case 'charge':
        if (text('receivableText') == null && text('receivedText') == null) {
          return '新增的收费请填写应收或实收';
        }
      case 'appointment':
        if (text('appointmentDate') == null) return '新增的预约请填写预约日期';
    }
  }
  return null;
}

/// 已发起保存的附加条目不能改动或删除；牙位已发起保存时不能再增改附加牙位。
String? extrasLockError(
  Map<String, Object?>? previous,
  Map<String, Object?> patch,
  Set<String>? locks,
) {
  if (!patch.containsKey('extras') || locks == null || locks.isEmpty) {
    return null;
  }
  final before = {for (final e in patientExtrasOf(previous)) e['id']: e};
  final after = {for (final e in patientExtrasOf(patch)) e['id']: e};
  bool same(Map<String, Object?>? a, Map<String, Object?>? b) =>
      a != null && b != null && _sameJson(a, b);
  for (final id in {...before.keys, ...after.keys}) {
    final old = before[id];
    final next = after[id];
    if (same(old, next)) continue;
    final kind = (old ?? next)!['kind'];
    if (locks.contains('extra:$id') ||
        kind == 'tooth' && locks.contains('tooth')) {
      return '已保存、待同步或待核实的字段不可更改，请先核对原操作';
    }
  }
  return null;
}

bool _sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    final keys = {...a.keys, ...b.keys};
    return keys.every((key) => _sameJson(a[key], b[key]));
  }
  return (blankToNull(a?.toString()) ?? '') ==
      (blankToNull(b?.toString()) ?? '');
}

/// 固定句式修改（“收费 3 实收 300”）落在附加收费上时，写回对应的附加条目。
Map<String, Map<String, Object?>> bakeExtraEdits(
  Map<String, Map<String, Object?>> edits,
  Iterable<DraftItem> changed,
) {
  var out = edits;
  for (final item in changed) {
    final id = item.fields['extraId'];
    if (id is! String || item.kind != 'charge') continue;
    for (final ref in sourceRowRefs(item.source)) {
      final patch = out[ref];
      final extras = patientExtrasOf(patch);
      final index = extras.indexWhere((e) => e['id'] == id);
      if (patch == null || index < 0) continue;
      String? amount(String key, String blank) {
        final value = item.fields[key];
        if (item.fields[blank] == true || value is! num) return null;
        return value == value.roundToDouble()
            ? value.toInt().toString()
            : value.toString();
      }

      final extra = Map<String, Object?>.of(extras[index]);
      extra['receivableText'] =
          amount('itemPrice', 'receivableBlank') ?? extra['receivableText'];
      extra['receivedText'] =
          amount('totalPrice', 'receivedBlank') ?? extra['receivedText'];
      out = {
        ...out,
        ref: {
          ...patch,
          'extras': [...extras]..[index] = extra,
        },
      };
    }
  }
  return out;
}

/// 附加条目对应的人工字段（用于沿用支付方式等人工选择）。
Map<String, Object?>? patientExtraOf(
  Map<String, Map<String, Object?>> edits,
  DraftItem item,
) {
  final id = item.fields['extraId'];
  if (id is! String) return null;
  for (final ref in sourceRowRefs(item.source)) {
    for (final extra in patientExtrasOf(edits[ref])) {
      if (extra['id'] == id) return extra;
    }
  }
  return null;
}
