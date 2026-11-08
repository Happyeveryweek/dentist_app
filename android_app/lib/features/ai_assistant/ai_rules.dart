import 'dart:convert';

import 'services/patient_phone_rules.dart';

part 'purchase_rules.dart';

enum AiSessionMode { query, patient, purchase }

enum AiScope { patient, appointment, finance }

bool isAppointmentBook(Set<AiScope> scopes) =>
    scopes.length == 1 && scopes.contains(AiScope.appointment);

bool validEntryScopes(Set<AiScope> scopes) =>
    scopes.isNotEmpty &&
    (!scopes.contains(AiScope.appointment) || isAppointmentBook(scopes));

Set<AiScope> toggleEntryScope(Set<AiScope> current, AiScope scope) {
  final next = {...current};
  if (next.remove(scope)) return next;
  if (scope == AiScope.appointment) {
    next.clear();
  } else {
    next.remove(AiScope.appointment);
  }
  return next..add(scope);
}

String entryBookLabel(AiSessionMode mode, Set<AiScope> scopes) {
  if (mode == AiSessionMode.query) return '只读查询';
  if (mode == AiSessionMode.purchase) return '采购录入';
  if (isAppointmentBook(scopes)) return '预约录入';
  if (scopes.contains(AiScope.patient) && scopes.contains(AiScope.finance)) {
    return '患者＋财务录入';
  }
  return scopes.contains(AiScope.finance) ? '财务录入' : '患者录入';
}

enum DraftAction { create, update, append, exists, choose, incomplete, skip }

enum QueryKind { query, clarify, writeRefused, unresolved }

/// 去掉象限字符串里的空格、逗号等分隔符，不改变数字／字母顺序。
String compactToothQuadrant(String? text) =>
    (text ?? '').replaceAll(RegExp(r'[\s,，。.、:：;；/|·\-]'), '');

/// 象限内合法 Palmer 字符：恒牙 1–8、乳牙 A–E；同一字符只保留首次出现（一象限不能重复同一牙号）。
String sanitizeToothQuadrant(String? text) {
  final compact = compactToothQuadrant(text);
  if (compact.isEmpty) return '';
  final out = StringBuffer();
  final seen = <String>{};
  for (final unit in compact.runes) {
    final ch = String.fromCharCode(unit);
    if (!RegExp(r'[1-8A-Ea-e]').hasMatch(ch)) continue;
    final key = ch.toUpperCase();
    if (!seen.add(key)) continue;
    out.write(ch);
  }
  return out.toString();
}

ToothCross sanitizeToothCross(ToothCross tooth) => ToothCross(
  topLeft: sanitizeToothQuadrant(tooth.topLeft),
  topRight: sanitizeToothQuadrant(tooth.topRight),
  bottomLeft: sanitizeToothQuadrant(tooth.bottomLeft),
  bottomRight: sanitizeToothQuadrant(tooth.bottomRight),
  note: tooth.note,
  uncertain: tooth.uncertain,
  checkReason: tooth.checkReason,
);

/// 象限数字串过长或含 0/9：多半是电话等邻列渗进牙位（如 13592573034）。
bool toothLooksLikeColumnBleed(ToothCross tooth) {
  final parts = [
    compactToothQuadrant(tooth.topLeft),
    compactToothQuadrant(tooth.topRight),
    compactToothQuadrant(tooth.bottomLeft),
    compactToothQuadrant(tooth.bottomRight),
  ];
  // 合法一象限最多 8 个牙号；0/9 不是 Palmer 恒牙号，常见于电话渗入。
  // 注意：多象限合计可以很长（如 21|1234567|765431），不能只靠总位数误杀。
  for (final part in parts) {
    final d = part.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.length > 8) return true;
    if (d.length >= 2 && RegExp(r'[09]').hasMatch(d)) return true;
  }
  final digits = parts.join().replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length >= 11) return true;
  if (digits.length >= 10 && RegExp(r'[09]').hasMatch(digits)) return true;
  return false;
}

/// 去重合法字符；若像邻列渗入则清空象限并标不确定（留给人工对照）。
ToothCross normalizeToothCross(ToothCross tooth) {
  final compact = ToothCross(
    topLeft: compactToothQuadrant(tooth.topLeft),
    topRight: compactToothQuadrant(tooth.topRight),
    bottomLeft: compactToothQuadrant(tooth.bottomLeft),
    bottomRight: compactToothQuadrant(tooth.bottomRight),
    note: tooth.note,
    uncertain: tooth.uncertain,
    checkReason: tooth.checkReason,
  );
  if (toothLooksLikeColumnBleed(compact)) {
    return ToothCross(
      note: compact.note,
      uncertain: true,
      checkReason: compact.checkReason ?? '牙位象限像读到邻列数字，请对照原图',
    );
  }
  return sanitizeToothCross(compact);
}

class ToothCross {
  const ToothCross({
    this.topLeft = '',
    this.topRight = '',
    this.bottomLeft = '',
    this.bottomRight = '',
    this.note = '',
    this.uncertain = false,
    this.checkReason,
  });

  final String topLeft;
  final String topRight;
  final String bottomLeft;
  final String bottomRight;
  final String note;
  final bool uncertain;

  /// 需要用户对照原图确认牙位的原因（如只有一个象限有数字）。
  /// 非空时同 [uncertain] 一样拦住这一行的牙位写入。
  final String? checkReason;

  bool get needsCheck => uncertain || checkReason != null;

  ToothCross copyWith({
    String? topLeft,
    String? topRight,
    String? bottomLeft,
    String? bottomRight,
    String? note,
    String? checkReason,
    bool? uncertain,
    bool clearCheck = false,
    bool clearNote = false,
  }) {
    return ToothCross(
      topLeft: topLeft ?? this.topLeft,
      topRight: topRight ?? this.topRight,
      bottomLeft: bottomLeft ?? this.bottomLeft,
      bottomRight: bottomRight ?? this.bottomRight,
      note: clearNote ? '' : note ?? this.note,
      uncertain: uncertain ?? this.uncertain,
      checkReason: clearCheck ? null : checkReason ?? this.checkReason,
    );
  }

  bool get hasMark =>
      topLeft.trim().isNotEmpty ||
      topRight.trim().isNotEmpty ||
      bottomLeft.trim().isNotEmpty ||
      bottomRight.trim().isNotEmpty ||
      note.trim().isNotEmpty;
}

class PaperRow {
  const PaperRow({
    required this.imageId,
    required this.rowIndex,
    this.rawText = '',
    this.name,
    this.gender,
    this.ageText,
    this.address,
    this.phone,
    this.visitDate,
    this.chargeDate,
    this.tooth,
    this.visitItem,
    this.receivableText,
    this.receivedText,
    this.chargeItem,
    this.paymentMethod,
    this.appointmentDate,
    this.appointmentItem,
    this.materialName,
    this.specification,
    this.quantityText,
    this.unit,
    this.unitPriceText,
    this.continuesPrevious = false,
    this.uncertainFields = const [],
    this.voided = false,
    this.strikeUncertain = false,
    this.strikeNote,
    this.materialType,
    this.appointmentTime,
    this.extraId,
    this.recordNumber,
  });

  final String imageId;
  final int rowIndex;
  final String rawText;
  final String? name;
  final String? gender;
  final String? ageText;
  final String? address;
  final String? phone;
  final String? visitDate;

  /// 人工指定的本笔收费日期；未指定时沿用就诊日期。
  final String? chargeDate;
  final ToothCross? tooth;
  final String? visitItem;
  final String? receivableText;
  final String? receivedText;

  /// 纸面“收费项目”列（窄格换行时已合并成一行）。
  final String? chargeItem;

  /// 写在“收费”金额下方的支付方式，只认 支付宝／微信／现金。
  final String? paymentMethod;
  final String? appointmentDate;
  final String? appointmentItem;
  final String? materialName;
  final String? specification;
  final String? quantityText;
  final String? unit;
  final String? unitPriceText;
  final bool continuesPrevious;
  final List<String> uncertainFields;

  /// 整行被一条长横线划掉（作废）：不导入，也不作为待处理项。
  final bool voided;

  /// 拿不准是整行作废还是单格改写（或改后的值看不清）：须用户选“保留／忽略”。
  final bool strikeUncertain;

  /// 模型对划线情况的简短说明（只用于提示）。
  final String? strikeNote;

  /// 采购单：模型建议的材料分类（只作新增材料时的默认值）。
  final String? materialType;

  /// 人工编辑填写的预约时间 HH:mm；为空时按 [appointmentDefaultTime]。
  final String? appointmentTime;

  /// 编辑表单“+ 添加牙位/收费/预约”生成的附加行标识（同一纸面行的额外条目）；
  /// 只在 applyPatientEdits 展开时出现，不写回识别行。
  final String? extraId;
  final String? recordNumber;

  PaperRow copyWith({
    bool? strikeUncertain,
    bool? continuesPrevious,
    String? strikeNote,
    String? name,
    String? visitDate,
    String? chargeDate,
    String? phone,
    String? address,
    String? receivableText,
    String? receivedText,
    String? paymentMethod,
    String? visitItem,
    ToothCross? tooth,
    List<String>? uncertainFields,
    bool clearName = false,
    bool clearReceivable = false,
    bool clearReceived = false,
    bool clearVisitItem = false,
    bool clearTooth = false,
  }) {
    return PaperRow(
      imageId: imageId,
      rowIndex: rowIndex,
      rawText: rawText,
      name: clearName ? null : name ?? this.name,
      recordNumber: recordNumber,
      gender: gender,
      ageText: ageText,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      visitDate: visitDate ?? this.visitDate,
      chargeDate: chargeDate ?? this.chargeDate,
      tooth: clearTooth ? null : tooth ?? this.tooth,
      visitItem: clearVisitItem ? null : visitItem ?? this.visitItem,
      receivableText:
          clearReceivable ? null : receivableText ?? this.receivableText,
      receivedText: clearReceived ? null : receivedText ?? this.receivedText,
      chargeItem: chargeItem,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      appointmentDate: appointmentDate,
      appointmentItem: appointmentItem,
      materialName: materialName,
      specification: specification,
      quantityText: quantityText,
      unit: unit,
      unitPriceText: unitPriceText,
      continuesPrevious: continuesPrevious ?? this.continuesPrevious,
      uncertainFields: uncertainFields ?? this.uncertainFields,
      voided: voided,
      strikeUncertain: strikeUncertain ?? this.strikeUncertain,
      strikeNote: strikeNote ?? this.strikeNote,
      materialType: materialType,
      appointmentTime: appointmentTime,
      extraId: extraId,
    );
  }
}

const _paymentWord = r'(支付宝|微信|现金|alipay|wechat|cash|zfb|wx)';
final _paymentSuffixPattern = RegExp(
  '$_paymentWord\\s*\$',
  caseSensitive: false,
);
final _paymentPrefixPattern = RegExp(
  '^\\s*$_paymentWord',
  caseSensitive: false,
);
final _moneyOnlyPattern = RegExp(r'^[0-9０-９.,，．¥￥元\s]+$');

/// 金额格里的“金额 + 支付方式”：两者上下（或左右）顺序不固定。
/// 返回拆开的金额（可能为空串＝只写了支付方式）和规整后的支付方式；
/// 不是这种写法返回 null。
({String amount, String method})? splitMoneyAndPayment(String raw) {
  for (final pattern in [_paymentSuffixPattern, _paymentPrefixPattern]) {
    final match = pattern.firstMatch(raw);
    if (match == null) continue;
    final method = normalizePaperPaymentMethod(match.group(1));
    if (method == null) continue;
    final amount =
        (raw.substring(0, match.start) + raw.substring(match.end)).trim();
    if (amount.isNotEmpty && !_moneyOnlyPattern.hasMatch(amount)) continue;
    return (amount: amount, method: method);
  }
  return null;
}

/// “收费”格（有时是“应收费”格）里同时写了金额和支付方式，上下顺序不固定。
/// 模型若把两者一起塞进 receivedText／receivableText（如“100\n微信”
/// “微信\n100”“100微信”），拆回金额和 paymentMethod；只写了支付方式时金额留空。
/// 已有 paymentMethod 时保留模型给的值。
/// 收费列常见的「补交／欠费」字样（不是当日诊疗项目）。
final _feeDebtWording = RegExp(r'补交|欠费|欠款|补缴');

/// 常见诊疗用词：出现在 rawText／收费项目里时，认为就诊项目有纸面依据。
final _treatmentEvidence = RegExp(
  r'补牙|嵌体|钢冠|钛冠|义齿|胶托|排牙|洁牙|拔牙|根管|充填|修复|粘冠|卡环|种植|烤瓷|全瓷|洗牙|补洞|消炎|拆线|换药|试戴|重衬|调合|调咬',
);

/// 模型常把「补交」编成「补牙」等空就诊格幻觉。
bool looksLikeHallucinatedVisitItem(PaperRow row) {
  final visit = blankToNull(row.visitItem);
  if (visit == null) return false;
  final charge = mergeChargeItemLines(row.chargeItem) ?? '';
  final raw = row.rawText.trim();
  final blob = '$raw\n$charge';
  final hasDebtFee = _feeDebtWording.hasMatch(blob);
  if (!hasDebtFee) return false;
  // 收费／原文里已出现该就诊原文 → 有依据，保留。
  if (blob.contains(visit)) return false;
  // 「补交」常被误读成「补牙／补洞」。
  if (visit == '补牙' || visit == '补洞') return true;
  // rawText 有内容却不含就诊项、也无其它诊疗词 → 幻觉。
  if (raw.isNotEmpty &&
      !raw.contains(visit) &&
      !_treatmentEvidence.hasMatch(raw)) {
    return true;
  }
  // raw 空、收费是补交欠费类、就诊有值但收费里没有该值 → 幻觉。
  if (raw.isEmpty && !charge.contains(visit)) return true;
  return false;
}

/// 清掉无纸面依据的 visitItem，并去掉由其写入的 tooth.note；标 uncertain 供确认。
PaperRow clearHallucinatedVisitItem(PaperRow row) {
  if (!looksLikeHallucinatedVisitItem(row)) return row;
  final visit = blankToNull(row.visitItem)!;
  ToothCross? tooth = row.tooth;
  if (tooth != null) {
    final note = tooth.note.trim();
    final clearNote = note.isEmpty || note == visit || note == '补牙';
    if (clearNote) {
      tooth = tooth.copyWith(clearNote: true);
      // 清备注后若四象限也空，整颗 tooth 去掉，避免空十字草稿。
      if (!tooth.hasMark && !tooth.needsCheck) {
        tooth = null;
      }
    }
  }
  final uncertain = {...row.uncertainFields, 'visitItem'}.toList();
  return row.copyWith(
    clearVisitItem: true,
    tooth: tooth,
    clearTooth: tooth == null,
    uncertainFields: uncertain,
  );
}

PaperRow normalizeReceivedCell(PaperRow row) {
  var next = row;
  final received = blankToNull(row.receivedText);
  final fromReceived = received == null ? null : splitMoneyAndPayment(received);
  if (fromReceived != null) {
    next = next.copyWith(
      receivedText: fromReceived.amount.isEmpty ? null : fromReceived.amount,
      clearReceived: fromReceived.amount.isEmpty,
      paymentMethod: blankToNull(next.paymentMethod) ?? fromReceived.method,
    );
  }
  final receivable = blankToNull(row.receivableText);
  final fromReceivable =
      receivable == null ? null : splitMoneyAndPayment(receivable);
  if (fromReceivable != null) {
    next = next.copyWith(
      receivableText:
          fromReceivable.amount.isEmpty ? null : fromReceivable.amount,
      clearReceivable: fromReceivable.amount.isEmpty,
      paymentMethod: blankToNull(next.paymentMethod) ?? fromReceivable.method,
    );
  }
  return next;
}

/// 这一“行”其实只有一个支付方式词（收费格第 2 行被误拆成单独一行，
/// 或误填进 chargeItem／receivedText）。它属于上一行的收费格，不是新记录，
/// 也不是收费项目换行。
String? paymentOnlyRowMethod(PaperRow row, PaperRow? prior) {
  final words = <String>[
    for (final value in [row.paymentMethod, row.chargeItem, row.receivedText])
      if (blankToNull(value) != null) value!.trim(),
  ];
  if (words.isEmpty) return null;
  final methods = words.map(normalizePaperPaymentMethod).toSet();
  if (methods.length != 1 || methods.single == null) return null;
  // 每个非空格子都必须“只是”支付方式词。
  if (words.any(
    (w) =>
        !RegExp(
          r'^(支付宝|微信|现金|alipay|wechat|cash|zfb|wx)$',
          caseSensitive: false,
        ).hasMatch(w.replaceAll(RegExp(r'\s+'), '')),
  )) {
    return null;
  }
  final others = [
    row.receivableText,
    row.visitItem,
    row.appointmentDate,
    row.appointmentItem,
    row.gender,
    row.ageText,
    row.phone,
    row.address,
    row.materialName,
    row.quantityText,
    row.unitPriceText,
  ];
  if (others.any((value) => blankToNull(value) != null)) return null;
  final tooth = row.tooth;
  if (tooth != null && (tooth.hasMark || tooth.needsCheck)) return null;
  final name = blankToNull(row.name);
  if (name != null && (prior == null || name != blankToNull(prior.name))) {
    return null;
  }
  return methods.single;
}

class VisitScope {
  const VisitScope({
    required this.anchorDate,
    this.allDates = false,
    this.explicitStart,
    this.explicitEnd,
    this.startImageId,
    this.startRowIndex,
    this.strikeChoices = const {},
  });

  /// 划线拿不准的行，用户的选择：行引用（imageId#rowIndex）→ keep／ignore。
  final Map<String, String> strikeChoices;

  final DateTime anchorDate;
  final bool allDates;
  final DateTime? explicitStart;
  final DateTime? explicitEnd;
  final String? startImageId;
  final int? startRowIndex;

  String get label {
    if (allDates) return '全部日期';
    final start = explicitStart;
    final end = explicitEnd;
    if (start != null && end != null && !_sameDay(start, end)) {
      return '${_dateText(start)} 至 ${_dateText(end)}';
    }
    if (start != null) return _dateText(start);
    return _dateText(anchorDate);
  }
}

class ScopedRows {
  const ScopedRows({
    required this.included,
    required this.missingDate,
    required this.startChoices,
    this.outOfScope = 0,
    this.orphans = const [],
    this.voided = const [],
    this.startError,
  });

  /// 被整行划掉（或用户选了忽略）而没有导入的行。
  final List<PaperRow> voided;

  /// 只有“收费项目”文字、没有金额等其它内容的行（疑似上一行收费项目换行）。
  final List<OrphanChargeLine> orphans;

  /// 有日期但不在识别范围（默认今天）内、被忽略的行数。
  final int outOfScope;
  final List<PaperRow> included;
  final List<PaperRow> missingDate;
  final List<PaperRow> startChoices;
  final String? startError;
}

/// 只写了收费项目的孤立行；previous 是纸面上紧挨的上一条（在范围内的）记录行，
/// 为空表示它是范围内第一行，没有可并入的上一条。
class OrphanChargeLine {
  const OrphanChargeLine({required this.row, this.previous});
  final PaperRow row;
  final PaperRow? previous;
}

/// 判断是否是只有收费项目文字的孤立行（除收费项目外，最多重复了上一行的日期／姓名）。
bool isOrphanChargeRow(PaperRow row, PaperRow? prior, {int? defaultYear}) {
  if (mergeChargeItemLines(row.chargeItem) == null) return false;
  // 收费格下方的支付方式不是收费项目换行。
  if (paymentOnlyRowMethod(row, prior) != null) return false;
  final others = [
    row.receivableText,
    row.receivedText,
    row.visitItem,
    row.appointmentDate,
    row.appointmentItem,
    row.gender,
    row.ageText,
    row.phone,
    row.address,
    row.paymentMethod,
    row.materialName,
    row.quantityText,
    row.unitPriceText,
  ];
  if (others.any((value) => blankToNull(value) != null)) return false;
  final tooth = row.tooth;
  if (tooth != null && (tooth.hasMark || tooth.needsCheck)) return false;
  final name = blankToNull(row.name);
  if (name != null && (prior == null || name != blankToNull(prior.name))) {
    return false;
  }
  final dateText = blankToNull(row.visitDate);
  if (dateText != null) {
    if (prior == null) return false;
    final date = parseDateOnly(dateText, defaultYear: defaultYear);
    final priorDate = parseDateOnly(prior.visitDate, defaultYear: defaultYear);
    if (date == null || priorDate == null || !_sameDay(date, priorDate)) {
      return false;
    }
  }
  return true;
}

class PatientCandidate {
  const PatientCandidate({
    required this.id,
    required this.name,
    required this.gender,
    required this.age,
    this.phone,
    this.address,
    this.medicalRecordNumber,
    this.lastVisitDate,
    this.firstVisitDate,
    this.revision,
  });

  final int id;
  final String name;
  final String gender;
  final int age;
  final String? phone;
  final String? address;
  final String? medicalRecordNumber;
  final String? lastVisitDate;

  /// 库里的初诊日期；已有患者只展示，录入时永不改写。
  final String? firstVisitDate;
  final int? revision;

  String display(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? '未填写' : text;
  }
}

enum MatchKind { none, unique, conflict, many }

class PatientMatch {
  const PatientMatch(this.kind, this.candidates, this.reason);

  final MatchKind kind;
  final List<PatientCandidate> candidates;
  final String reason;
}

class MaterialCandidate {
  const MaterialCandidate({
    required this.id,
    required this.name,
    required this.type,
    required this.unit,
    this.specification,
    this.code,
  });

  final int id;
  final String name;
  final String type;
  final String unit;
  final String? specification;
  final String? code;
}

enum MaterialLink { linked, recommend, ambiguous, create }

class MaterialDecision {
  const MaterialDecision({
    required this.kind,
    required this.normalizedName,
    this.candidate,
    this.candidates = const [],
    this.type = '其他',
    this.reason = '',
  });

  final MaterialLink kind;
  final String normalizedName;
  final MaterialCandidate? candidate;
  final List<MaterialCandidate> candidates;
  final String type;
  final String reason;
}

class ExistingCharge {
  const ExistingCharge({
    required this.patientId,
    required this.itemName,
    required this.itemPrice,
    required this.totalPrice,
    required this.chargeDate,
  });

  final int patientId;
  final String itemName;
  final double itemPrice;
  final double totalPrice;
  final DateTime chargeDate;
}

class ExistingAppointment {
  const ExistingAppointment({
    required this.patientId,
    required this.when,
    required this.treatmentText,
  });

  final int patientId;
  final DateTime when;
  final String treatmentText;
}

/// 预约可能分列存储时间；独立时间优先，旧记录保留日期中的时刻。
DateTime? appointmentWhen(Map<String, Object?> row) {
  final date = DateTime.tryParse(
    '${row['appointment_date'] ?? ''}'.replaceFirst(' ', 'T'),
  );
  if (date == null) return null;
  final time = row['appointment_time']?.toString().trim() ?? '';
  if (time.isEmpty) return date;
  final match = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?$').firstMatch(time);
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2]!);
  if (hour > 23 || minute > 59) return null;
  return DateTime(date.year, date.month, date.day, hour, minute);
}

String appointmentContentKey(String raw) {
  Object? value;
  try {
    value = jsonDecode(raw);
  } on FormatException {
    value = null;
  }
  final treatments =
      value is Map && value['treatments'] is List
          ? ([for (final item in value['treatments'] as List) '$item'.trim()]
            ..sort())
          : [if (raw.trim().isNotEmpty) raw.trim()];
  final teeth =
      <String>[
          if (value is Map && value['teethData'] is List)
            for (final chart in value['teethData'] as List)
              if (chart is Map)
                [
                  for (final key in [
                    'topLeft',
                    'topRight',
                    'bottomLeft',
                    'bottomRight',
                  ])
                    '${chart[key] ?? ''}'.trim(),
                ].join('|'),
        ]
        ..removeWhere((chart) => chart.replaceAll('|', '').isEmpty)
        ..sort();
  return jsonEncode([treatments, teeth]);
}

String draftAppointmentContentKey(DraftItem item) => appointmentContentKey(
  jsonEncode({
    'treatments': [
      if ('${item.fields['item'] ?? ''}'.trim().isNotEmpty)
        '${item.fields['item']}'.trim(),
    ],
    'teethData': [if (item.fields['tooth'] is Map) item.fields['tooth']],
  }),
);

bool hasUnconfirmedDuplicate(DraftItem item) =>
    item.fields['duplicateMatches'] is List &&
    (item.fields['duplicateMatches'] as List).isNotEmpty &&
    item.fields['duplicateApproval'] != item.fields['duplicateSignature'];

class DraftItem {
  DraftItem({
    required this.id,
    required this.label,
    required this.kind,
    required this.action,
    required this.source,
    required this.fields,
    this.groupKey,
    this.linkId,
    this.blockReason,
    this.baseRevision,
    this.operationId,
  });

  final String id;
  final String label;
  final String kind;
  DraftAction action;
  final String source;
  final Map<String, Object?> fields;
  final String? groupKey;
  final String? linkId;
  String? blockReason;
  int? baseRevision;
  String? operationId;
  bool skipped = false;

  bool get blocksSubmit =>
      !skipped &&
      (hasUnconfirmedDuplicate(this) ||
          action == DraftAction.choose ||
          action == DraftAction.incomplete ||
          (action == DraftAction.exists &&
              kind != 'patient' &&
              kind != 'material'));
}

class EntryDraft {
  EntryDraft({
    required this.version,
    required this.mode,
    required this.scopes,
    required this.items,
    this.displayed = true,
    this.rangeLabel = '',
  });

  int version;
  final AiSessionMode mode;
  final Set<AiScope> scopes;
  final List<DraftItem> items;
  bool displayed;
  String rangeLabel;

  DraftItem? byLabel(String label) {
    for (final item in items) {
      if (item.label == label) return item;
    }
    return null;
  }
}

class CommandOutcome {
  const CommandOutcome({
    required this.draft,
    required this.changed,
    required this.asksSubmit,
    required this.partialOnly,
    required this.message,
  });

  final EntryDraft draft;
  final bool changed;
  final bool asksSubmit;
  final bool partialOnly;
  final String message;
}

class SubmitPlan {
  const SubmitPlan({
    required this.allowed,
    required this.ready,
    required this.held,
    this.reason,
  });

  final bool allowed;
  final List<DraftItem> ready;
  final List<DraftItem> held;
  final String? reason;
}

class QuerySpec {
  const QuerySpec({
    required this.kind,
    required this.subject,
    this.message,
    this.amount,
    this.patientName,
    this.materialName,
    this.start,
    this.end,
    this.latestDayTies = false,
    this.orderBy,
    this.direction = 'desc',
    this.limit = maxQueryRows,
    this.offset = 0,
    this.view = 'records',
    this.phone,
    this.recordNumber,
    this.status,
    this.supplier,
    this.lowStock = false,
    this.highestOnly = false,
  });

  final QueryKind kind;
  final String subject;
  final String? message;
  final double? amount;
  final String? patientName;
  final String? materialName;
  final DateTime? start;
  final DateTime? end;
  final bool latestDayTies;
  final String? orderBy;
  final String direction;
  final int limit;
  final int offset;
  final String view;
  final String? phone;
  final String? recordNumber;
  final String? status;
  final String? supplier;
  final bool lowStock;
  final bool highestOnly;

  bool get valid =>
      querySortFields.containsKey(subject) &&
      ['records', 'summary', 'debt'].contains(view) &&
      (view != 'summary' || subject == 'charge' || subject == 'purchase') &&
      (view != 'debt' ||
          subject == 'patient' && start == null && orderBy == null) &&
      (view == 'records' || orderBy == null && !latestDayTies) &&
      (!highestOnly || view == 'debt') &&
      (phone == null && recordNumber == null ||
          subject == 'patient' ||
          subject == 'charge' ||
          subject == 'appointment') &&
      (status == null ||
          subject == 'appointment' &&
              queryAppointmentStatuses.contains(status)) &&
      (supplier == null || subject == 'purchase') &&
      (!lowStock || subject == 'material');
}

const maxQueryRows = 20;
const maxPurchaseDetailRows = 50;
const queryAppointmentStatuses = {'已预约', '已完成', '已取消', '未到诊'};
const maxQueryOffset = 10000;
const querySortFields = <String, Set<String>>{
  'patient': {'name', 'created_at', 'updated_at', 'first_visit_date'},
  'charge': {'charge_date', 'total_price'},
  'appointment': {'appointment_date'},
  'purchase': {'purchase_date', 'total_amount'},
  'material': {'material_name', 'stock_quantity', 'created_at', 'updated_at'},
};

class ChargeHit {
  const ChargeHit({
    required this.patientName,
    required this.recordNumber,
    required this.amount,
    required this.chargeDate,
    required this.itemName,
    this.hasTime = false,
  });

  final String patientName;
  final String recordNumber;
  final double amount;
  final DateTime chargeDate;
  final String itemName;
  final bool hasTime;
}

const confirmPhrases = {
  '确认录入',
  '确认提交',
  '确认录入系统',
  '确认提交系统',
  '确认提交到系统',
  '确认录入到系统',
  '提交到系统',
  '录入系统',
  '没问题提交到系统',
};

const materialTypes = [
  '药品',
  '局部麻醉药',
  '消毒用品',
  '一次性用品',
  '牙科材料',
  '牙科器械',
  '根管治疗器械',
  '牙科耗材',
  '正畸材料',
  '口腔护理用品',
  '防护用品',
  '办公用品',
  '其他',
];

String? blankToNull(String? value) {
  final text = value?.trim() ?? '';
  return text.isEmpty ? null : text;
}

/// 解析日期，兼容 2026-10-20、2026/10/20、2026.10.20、2026年10月20日，
/// 以及手写的 10.20、10/20、10-20、10月20日（缺年份用 [defaultYear]，默认今年）。
DateTime? parseDateOnly(String? value, {int? defaultYear}) {
  final text = blankToNull(value)?.replaceAll('，', ',').replaceAll('、', ',');
  if (text == null) return null;
  // 年份后接 MMDD：2026,1011／2026 1011；只有 3 位（2026,111）有歧义，返回 null 交给用户。
  final yearMd = RegExp(r'^(\d{4})\s*[,\s]\s*(\d{3,4})$').firstMatch(text);
  if (yearMd != null) {
    final md = yearMd.group(2)!;
    if (md.length == 3) return null;
    return _checkedDate(
      int.parse(yearMd.group(1)!),
      int.parse(md.substring(0, 2)),
      int.parse(md.substring(2)),
    );
  }
  final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(text);
  if (compact != null) {
    return _checkedDate(
      int.parse(compact.group(1)!),
      int.parse(compact.group(2)!),
      int.parse(compact.group(3)!),
    );
  }
  final head = text.split(RegExp(r'[ T]')).first;
  for (final candidate in {text, head}) {
    final full = RegExp(
      r'^(\d{4})\s*[年./\-,]\s*(\d{1,2})\s*[月./\-,]\s*(\d{1,2})\s*[日号]?$',
    ).firstMatch(candidate);
    if (full != null) {
      return _checkedDate(
        int.parse(full.group(1)!),
        int.parse(full.group(2)!),
        int.parse(full.group(3)!),
      );
    }
    final short = RegExp(
      r'^(\d{1,2})\s*[月./\-,]\s*(\d{1,2})\s*[日号]?$',
    ).firstMatch(candidate);
    if (short != null) {
      return _checkedDate(
        defaultYear ?? DateTime.now().year,
        int.parse(short.group(1)!),
        int.parse(short.group(2)!),
      );
    }
  }
  return null;
}

/// 预约日期早于就诊日期（没有就诊日期时按今天）：可能写错或年份不对，需要用户确认。
bool appointmentDateBeforeVisit(
  DateTime date,
  String? visitDate, {
  DateTime? today,
}) {
  final now = today ?? DateTime.now();
  final base =
      parseDateOnly(visitDate, defaultYear: now.year) ??
      DateTime(now.year, now.month, now.day);
  return date.isBefore(base);
}

DateTime? _checkedDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

double? parseMoney(String? value) {
  final text = blankToNull(value)?.replaceAll(',', '').replaceAll('￥', '');
  if (text == null || text == '元') return null;
  final cleaned =
      text.endsWith('元') ? text.substring(0, text.length - 1) : text;
  return double.tryParse(cleaned.trim());
}

bool sameMoney(double left, double right) => (left - right).abs() < 0.001;

/// 预约纸面只写日期，统一按 09:10 录入。
const appointmentDefaultHour = 9;
const appointmentDefaultMinute = 10;
const appointmentDefaultTime = '09:10';

/// 收费项目兜底：收费项目 → 就诊项目 → 综合收费。
const defaultChargeItemName = '综合收费';

const paymentMethodChoices = ['支付宝', '微信', '现金'];

/// 把纸面支付方式规整成 支付宝／微信／现金；其他写法返回 null（视为未写）。
String? normalizePaperPaymentMethod(String? raw) {
  final text = blankToNull(raw)?.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (text == null) return null;
  if (text.contains('支付宝') || text.contains('alipay') || text == 'zfb') {
    return '支付宝';
  }
  if (text.contains('微信') || text.contains('wechat') || text == 'wx') {
    return '微信';
  }
  if (text.contains('现金') || text.contains('cash')) return '现金';
  return null;
}

/// 某个字段被模型标为看不清。兼容 receivable／receivableText 两种写法。
bool isUncertainField(PaperRow row, String field) {
  final names = {field, '${field}Text'};
  if (field.endsWith('Text')) names.add(field.substring(0, field.length - 4));
  return row.uncertainFields.any(names.contains);
}

/// 收费项目格很窄会换行（如“补缴日期”换行写“2023,11,12”）：同一格的多行
/// 原样拼成一条收费项目，不解析其中的日期，日期标点保持原样。
String? mergeChargeItemLines(String? raw) {
  if (raw == null) return null;
  final lines = [
    for (final line in raw.split(RegExp(r'[\r\n]+')))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lines.isEmpty) return null;
  return lines.join();
}

/// 去掉医生为区分同名患者加的编号、字母和括号，例如 王测试1 → 王测试。
String patientBaseName(String name) {
  return name.replaceAll(
    RegExp(r'[\s0-9０-９A-Za-zＡ-Ｚａ-ｚ()（）\[\]【】#＃\-_.·、,，]'),
    '',
  );
}

/// 名字相近：库里的名字是纸面名字加编号，例如 王测试 → 王测试1、王测试（2）、2王测试。
/// 只从纸面名字向外扩展，不反向：写的是 测试1 时不会匹配 测试2。
bool isSimilarPatientName(String paper, String stored) {
  final a = paper.trim();
  final b = stored.trim();
  if (a.isEmpty || b.isEmpty || a == b) return false;
  final x = RegExp.escape(a);
  const d = r'[0-9０-９]+';
  return RegExp('^$x\\s*$d\$').hasMatch(b) ||
      RegExp('^$x\\s*[(（]\\s*$d\\s*[)）]\$').hasMatch(b) ||
      RegExp('^$d\\s*$x\$').hasMatch(b);
}

/// 姓名编辑距离（按 Dart 字符串码元；汉字 BMP 下一字一码元）。
int patientNameEditDistance(String left, String right) {
  final a = left.trim();
  final b = right.trim();
  if (a == b) return 0;
  final m = a.length;
  final n = b.length;
  if (m == 0) return n;
  if (n == 0) return m;
  var prev = List<int>.generate(n + 1, (j) => j);
  for (var i = 1; i <= m; i++) {
    final cur = List<int>.filled(n + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= n; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final del = prev[j] + 1;
      final ins = cur[j - 1] + 1;
      final sub = prev[j - 1] + cost;
      cur[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
    }
    prev = cur;
  }
  return prev[n];
}

bool samePatientSurname(String paper, String stored) {
  final a = patientBaseName(paper);
  final b = patientBaseName(stored);
  if (a.isEmpty || b.isEmpty) return false;
  return a[0] == b[0];
}

/// OCR 连笔/形近错字：同姓、去编号后长度接近且编辑距离为 1（如 樊挖斗 ↔ 樊拽斗）。
/// 不含「加编号」那种相近（仍走 [isSimilarPatientName]）。
bool isOcrConfusedPatientName(String paper, String stored) {
  final a = paper.trim();
  final b = stored.trim();
  if (a.isEmpty || b.isEmpty || a == b) return false;
  if (isSimilarPatientName(a, b)) return false;
  final aCore = patientBaseName(a);
  final bCore = patientBaseName(b);
  if (aCore.length < 2 || bCore.length < 2) return false;
  if (aCore[0] != bCore[0]) return false;
  // 只认等长错一字（挖↔拽）；少字/多字不算 OCR 纠偏，避免 王测试↔王测。
  if (aCore.length != bCore.length) return false;
  return patientNameEditDistance(aCore, bCore) == 1;
}

/// 纸面与库中地址是否足够像（相等或一方包含另一方）；占位地址不算。
bool addressesLikelySame(String? paper, String? stored, {String? patientName}) {
  final a = blankToNull(paper);
  final b = blankToNull(stored);
  if (a == null || b == null) return false;
  if (isPlaceholderPatientField(b, patientName: patientName)) return false;
  if (a == b) return true;
  return a.contains(b) || b.contains(a);
}

/// 高置信 OCR 纠偏：三字及以上错一字，且电话或地址能对上，才自动关联。
bool isOcrHighConfidenceMatch({
  required String paperName,
  required PatientCandidate candidate,
  String? phone,
  String? address,
}) {
  if (!isOcrConfusedPatientName(paperName, candidate.name)) return false;
  if (patientBaseName(paperName).length < 3) return false;
  final paperPhone = blankToNull(phone);
  if (paperPhone != null &&
      !isPlaceholderPatientField(
        candidate.phone,
        patientName: candidate.name,
      )) {
    final stored = patientPhoneValues(candidate.phone);
    if (stored.contains(paperPhone)) return true;
  }
  return addressesLikelySame(
    address,
    candidate.address,
    patientName: candidate.name,
  );
}

/// 电话是否对得上（纸面号码出现在库中电话列表里）。
bool phonesLikelySame(String? paper, String? stored, {String? patientName}) {
  final paperPhone = blankToNull(paper);
  if (paperPhone == null) return false;
  if (isPlaceholderPatientField(stored, patientName: patientName)) return false;
  return patientPhoneValues(stored).contains(paperPhone);
}

/// 性别是否对得上（纸面写了男/女且与库中一致）。
bool gendersLikelySame(String? paper, String stored) {
  final g = paperGender(paper);
  if (g == null || g == '未填') return false;
  final s = stored.trim();
  if (s.isEmpty || s == '未填') return false;
  return g == s;
}

/// 多维相似度打分：姓名（编辑距离/同姓）+ 性别 + 地址 + 电话。
/// 匹配维度越多分越高，供候选排序；不单独决定是否自动关联。
int patientSimilarityScore({
  required String paperName,
  required PatientCandidate candidate,
  String? phone,
  String? address,
  String? gender,
}) {
  var score = 0;
  final paper = paperName.trim();
  final stored = candidate.name.trim();
  if (paper.isEmpty || stored.isEmpty) return 0;

  if (paper == stored) {
    score += 100;
  } else if (isOcrConfusedPatientName(paper, stored)) {
    score += 40;
    final a = patientBaseName(paper);
    final b = patientBaseName(stored);
    if (a.length >= 2 &&
        b.length >= 2 &&
        a.substring(0, 2) == b.substring(0, 2)) {
      score += 10;
    }
  } else if (isSimilarPatientName(paper, stored)) {
    score += 30;
  } else if (samePatientSurname(paper, stored)) {
    score += 5;
  }

  if (gendersLikelySame(gender, candidate.gender)) score += 15;
  if (addressesLikelySame(
    address,
    candidate.address,
    patientName: candidate.name,
  )) {
    score += 35;
  }
  if (phonesLikelySame(phone, candidate.phone, patientName: candidate.name)) {
    score += 35;
  }
  return score;
}

/// 按 [patientSimilarityScore] 降序排列；同分按 id 稳定排序。
List<PatientCandidate> rankPatientCandidates({
  required String paperName,
  required List<PatientCandidate> candidates,
  String? phone,
  String? address,
  String? gender,
}) {
  final scored = [
    for (final item in candidates)
      (
        patientSimilarityScore(
          paperName: paperName,
          candidate: item,
          phone: phone,
          address: address,
          gender: gender,
        ),
        item,
      ),
  ]..sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    if (byScore != 0) return byScore;
    return a.$2.id.compareTo(b.$2.id);
  });
  return [for (final row in scored) row.$2];
}

/// 库里空着或只是占位的字段（如 “-”“无”，或地址就填了姓名）不算冲突。
bool isPlaceholderPatientField(String? value, {String? patientName}) {
  final text = blankToNull(value);
  if (text == null) return true;
  const placeholders = {
    '-',
    '--',
    '—',
    '/',
    '无',
    '暂无',
    '未填',
    '未填写',
    '未知',
    'null',
    'NULL',
    '0',
  };
  if (placeholders.contains(text)) return true;
  final name = blankToNull(patientName);
  return name != null && text == name;
}

String normalizeMaterialName(String raw) {
  return raw.replaceAll(RegExp(r'\s+'), '').trim();
}

ScopedRows applyVisitScope({
  required List<PaperRow> rows,
  required VisitScope scope,
  String? startName,
  bool appointmentBook = false,
}) {
  final imageOrder = rows.map((row) => row.imageId).toSet().toList();
  final ordered = [...rows]..sort((a, b) {
    final image = imageOrder
        .indexOf(a.imageId)
        .compareTo(imageOrder.indexOf(b.imageId));
    if (image != 0) return image;
    return a.rowIndex.compareTo(b.rowIndex);
  });
  final (kept, voided) = dropVoidedRows(ordered, scope.strikeChoices);
  final inherited =
      appointmentBook
          ? kept
          : inheritPatientContinuations([
            for (final row in kept)
              clearHallucinatedVisitItem(normalizeReceivedCell(row)),
          ]);
  final start = blankToNull(startName);
  var working = inherited;
  ScopedRows invalidStart(String message) => ScopedRows(
    included: const [],
    missingDate: const [],
    startChoices: const [],
    startError: message,
  );
  if (start != null && scope.startImageId == null) {
    final hits =
        working
            .where(
              (row) =>
                  row.name == start &&
                  (scope.startRowIndex == null ||
                      row.rowIndex == scope.startRowIndex),
            )
            .toList();
    if (hits.length > 1) {
      return ScopedRows(
        included: const [],
        missingDate: const [],
        startChoices: hits,
      );
    }
    if (hits.length == 1) {
      working = _fromRow(working, hits.single);
    } else if (hits.isEmpty) {
      return invalidStart(
        scope.startRowIndex == null
            ? '未找到起始患者“$start”，本次未生成录入清单。请核对识别姓名，或改用“从第几行往下录入”。'
            : '第 ${scope.startRowIndex} 行与姓名“$start”未同时匹配，本次未生成录入清单。请核对原图的行号和识别姓名。',
      );
    }
  } else if (scope.startRowIndex != null) {
    final hits =
        working
            .where(
              (row) =>
                  (scope.startImageId == null ||
                      row.imageId == scope.startImageId) &&
                  row.rowIndex == scope.startRowIndex,
            )
            .toList();
    if (hits.isEmpty) {
      return invalidStart(
        '第 ${scope.startRowIndex} 行没有可用的识别记录，可能为空行、作废行或超出范围。请核对原图后重新指定起点。',
      );
    }
    if (hits.length > 1) {
      return invalidStart(
        '多张图片都有第 ${scope.startRowIndex} 行，无法确定起点。请改用唯一姓名，或只上传目标页面后指定行号。',
      );
    }
    working = _fromRow(working, hits.single);
  }
  final included = <PaperRow>[];
  final missing = <PaperRow>[];
  final orphans = <OrphanChargeLine>[];
  var ignored = 0;
  PaperRow? lastRow;
  // 上一条记录行的去向：included / missing / ignored。
  String? lastState;
  String? pendingPayment;
  for (var wi = 0; wi < working.length; wi++) {
    var row = working[wi];
    if (appointmentBook) {
      // 预约每行独立，不能借用上一行的患者或日期，也不处理收费续行。
      final date = parseDateOnly(
        row.appointmentDate,
        defaultYear: scope.anchorDate.year,
      );
      if (date == null) {
        missing.add(row);
      } else if (_dateAllowed(date, scope)) {
        included.add(row);
      } else {
        ignored += 1;
      }
      continue;
    }
    if (pendingPayment != null) {
      // 上一“行”是写在本格金额上方的支付方式（顺序不固定），并到这一行。
      if (blankToNull(row.paymentMethod) == null) {
        row = row.copyWith(paymentMethod: pendingPayment);
      }
      pendingPayment = null;
    }
    final foldedPayment = paymentOnlyRowMethod(row, lastRow);
    if (foldedPayment != null) {
      final next = wi + 1 < working.length ? working[wi + 1] : null;
      bool hasMoney(PaperRow r) =>
          blankToNull(r.receivedText) != null ||
          blankToNull(r.receivableText) != null;
      final priorTakes =
          lastRow != null &&
          blankToNull(lastRow.paymentMethod) == null &&
          hasMoney(lastRow);
      final nextTakes =
          next != null &&
          blankToNull(next.paymentMethod) == null &&
          hasMoney(next) &&
          paymentOnlyRowMethod(next, row) == null;
      if (!priorTakes && nextTakes) {
        pendingPayment = foldedPayment;
        continue;
      }
    }
    if (foldedPayment != null && lastRow != null) {
      // 收费格第 2 行（支付方式）被拆成了单独一行：并回上一行，不新建记录。
      final prior = lastRow;
      if (blankToNull(prior.paymentMethod) == null) {
        final merged = prior.copyWith(paymentMethod: foldedPayment);
        for (final list in [included, missing]) {
          final index = list.indexOf(prior);
          if (index >= 0) list[index] = merged;
        }
        lastRow = merged;
      }
      continue;
    }
    if (isOrphanChargeRow(row, lastRow, defaultYear: scope.anchorDate.year)) {
      switch (lastState) {
        case 'included':
          orphans.add(OrphanChargeLine(row: row, previous: lastRow));
        case 'ignored':
          // 上一行不在识别范围内，这行跟着它一起忽略（计入忽略行数）。
          ignored += 1;
        default:
          // 范围内第一行，或上一行缺日期：没有可并入的收费，只能忽略或修改。
          orphans.add(OrphanChargeLine(row: row));
      }
      continue;
    }
    lastRow = row;
    final date = parseDateOnly(
      row.visitDate,
      defaultYear: scope.anchorDate.year,
    );
    if (date == null) {
      missing.add(row);
      lastState = 'missing';
      continue;
    }
    if (_dateAllowed(date, scope)) {
      included.add(row);
      lastState = 'included';
    } else {
      ignored += 1;
      lastState = 'ignored';
    }
  }
  return ScopedRows(
    included: included,
    missingDate: missing,
    startChoices: const [],
    outOfScope: ignored,
    orphans: orphans,
    voided: voided,
  );
}

/// 去掉整行划掉的行（不导入、不进续行合并）。
/// 划线拿不准的行：用户选了忽略就去掉，选了保留就照常导入，没选就标成待确认。
/// 紧跟在作废行后面的续行也要用户确认，不能默认并到更上面的记录里。
(List<PaperRow>, List<PaperRow>) dropVoidedRows(
  List<PaperRow> ordered,
  Map<String, String> choices,
) {
  final kept = <PaperRow>[];
  final voided = <PaperRow>[];
  var previousVoided = false;
  String? previousImage;
  for (final original in ordered) {
    var row = original;
    if (row.imageId != previousImage) previousVoided = false;
    previousImage = row.imageId;
    if (row.voided) {
      voided.add(row);
      previousVoided = true;
      continue;
    }
    final fate = choices[paperRowRef(row)];
    if (fate == rowFateIgnore && !row.strikeUncertain) {
      // 用户对“无法归属”的行选了忽略。
      voided.add(row);
      previousVoided = true;
      continue;
    }
    if (fate == rowFateMerge) {
      // 用户对“无法归属”的行选了并入上一位。
      row = row.copyWith(continuesPrevious: true);
    }
    final orphanOfVoided =
        (row.continuesPrevious || isBareContinuationRow(row)) && previousVoided;
    if (row.strikeUncertain || orphanOfVoided) {
      final choice = choices[paperRowRef(row)];
      if (choice == 'ignore') {
        voided.add(row);
        previousVoided = true;
        continue;
      }
      if (choice == 'keep') {
        row = row.copyWith(strikeUncertain: false);
      } else {
        row = row.copyWith(
          strikeUncertain: true,
          strikeNote:
              row.strikeUncertain ? row.strikeNote : '上一行已整行划掉，这一行是它的续行',
        );
      }
    }
    previousVoided = false;
    kept.add(row);
  }
  return (kept, voided);
}

/// 划线待确认的行（写在患者条目上，供确认页逐行选择保留／忽略）。
List<Map<String, Object?>> strikeRowsOf(DraftItem item) {
  final raw = item.fields['strikeRows'];
  if (raw is! List) return const [];
  return [
    for (final entry in raw)
      if (entry is Map)
        entry.map((key, value) => MapEntry(key.toString(), value)),
  ];
}

List<Map<String, Object?>> _strikeFields(Iterable<PaperRow> rows) => [
  for (final row in rows)
    if (row.strikeUncertain)
      {
        'ref': paperRowRef(row),
        'row': row.rowIndex,
        'note': row.strikeNote,
        'text': row.rawText,
      },
];

/// 就诊本续行沿用前行姓名和日期；返回副本，不改写原始识别行。
List<PaperRow> inheritPatientContinuations(List<PaperRow> rows) {
  final result = <PaperRow>[];
  PaperRow? previous;
  PaperRow? last;
  for (final source in rows) {
    var row = source;
    final adjacent = last;
    // 兜底：没写姓名、日期、电话、年龄、地址，只有牙位／就诊项目的行，
    // 紧跟在一条有姓名的记录后面（同一张图、中间没有别的行）时按续行处理，
    // 即使模型漏标了 continuesPrevious。
    if (!row.continuesPrevious &&
        isBareContinuationRow(row) &&
        adjacent != null &&
        adjacent.imageId == row.imageId &&
        adjacent.rowIndex == row.rowIndex - 1 &&
        blankToNull(adjacent.name) != null) {
      row = row.copyWith(continuesPrevious: true);
    }
    var current = row;
    final prior = previous;
    if (row.continuesPrevious && prior != null) {
      final priorName = blankToNull(prior.name);
      final priorDate = blankToNull(prior.visitDate);
      final phoneConflict = _textConflict(prior.phone, row.phone);
      final addressConflict = _textConflict(prior.address, row.address);
      if (!phoneConflict && !addressConflict) {
        current = row.copyWith(
          name: blankToNull(row.name) ?? priorName,
          visitDate: blankToNull(row.visitDate) ?? priorDate,
        );
      }
    }
    result.add(current);
    last = current;
    if (blankToNull(current.name) != null) previous = current;
  }
  return result;
}

/// “无法归属”行的用户选择（存在 strikeChoices 里，键是 paperRowRef）。
const rowFateMerge = 'merge';
const rowFateIgnore = 'ignore';

/// 没写姓名、日期、电话、年龄、地址，但写了牙位或就诊项目的行（疑似上一位患者的续行）。
/// 只有收费项目／支付方式的行走原有的收费换行逻辑，不算在这里。
bool isBareContinuationRow(PaperRow row) {
  final identity = [
    row.name,
    row.visitDate,
    row.phone,
    row.ageText,
    row.address,
  ];
  if (identity.any((value) => blankToNull(value) != null)) return false;
  final tooth = row.tooth;
  return (tooth != null && (tooth.hasMark || tooth.needsCheck)) ||
      blankToNull(row.visitItem) != null;
}

/// 卡片标题里的纸面行号：'第6行'、'第2–3行'、多图时 '图2 第6行'。
/// [source] 是草稿条目的来源（'imageId 第 N 行' 用 '、' 连接）。
String paperRowsLabel(String source, List<String> imageIds) {
  final pattern = RegExp(r'([^\s、]+) 第 (\d+) 行');
  final byImage = <String, List<int>>{};
  for (final match in pattern.allMatches(source)) {
    byImage
        .putIfAbsent(match.group(1)!, () => [])
        .add(int.parse(match.group(2)!));
  }
  if (byImage.isEmpty) return '';
  final multi = imageIds.length > 1 || byImage.length > 1;
  final parts = <String>[];
  for (final entry in byImage.entries) {
    final rows = entry.value.toSet().toList()..sort();
    final spans = <String>[];
    var start = rows.first;
    var end = start;
    void flush() => spans.add(start == end ? '$start' : '$start–$end');
    for (final row in rows.skip(1)) {
      if (row == end + 1) {
        end = row;
        continue;
      }
      flush();
      start = row;
      end = row;
    }
    flush();
    final position = imageIds.indexOf(entry.key);
    final prefix = multi ? '图${position < 0 ? entry.key : position + 1} ' : '';
    parts.add('$prefix第${spans.join('、')}行');
  }
  return parts.join('、');
}

List<PaperRow> _fromRow(List<PaperRow> rows, PaperRow start) {
  final index = rows.indexWhere(
    (row) => row.imageId == start.imageId && row.rowIndex == start.rowIndex,
  );
  if (index < 0) return rows;
  return rows.sublist(index);
}

bool _dateAllowed(DateTime date, VisitScope scope) {
  if (scope.allDates) return true;
  final start = scope.explicitStart;
  final end = scope.explicitEnd ?? start;
  if (start != null && end != null) {
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    return !date.isBefore(first) && !date.isAfter(last);
  }
  return _sameDay(date, scope.anchorDate);
}

bool _sameDay(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

bool _textConflict(String? left, String? right) {
  final a = blankToNull(left);
  final b = blankToNull(right);
  if (a == null || b == null) return false;
  return a != b;
}

PatientMatch matchPatients({
  required String name,
  String? phone,
  String? address,
  String? gender,
  required List<PatientCandidate> sameName,
  List<PatientCandidate> similarNames = const [],
}) {
  final seen = <int>{};
  final pool = [
    for (final item in [...sameName, ...similarNames])
      if (seen.add(item.id)) item,
  ];
  List<PatientCandidate> ranked(List<PatientCandidate> items) =>
      rankPatientCandidates(
        paperName: name,
        candidates: items,
        phone: phone,
        address: address,
        gender: gender,
      );
  final exact = ranked(
    pool.where((item) => item.name.trim() == name.trim()).toList(),
  );
  if (exact.length == 1) {
    // 唯一同名：直接关联，不再列名字相近的患者。
    final only = exact.single;
    if (_identityConflict(only, phone, address)) {
      return PatientMatch(MatchKind.conflict, exact, '已关联同名患者，但电话或地址与库中不同，请留意');
    }
    return PatientMatch(MatchKind.unique, exact, '姓名一致');
  }
  if (exact.length > 1) {
    return PatientMatch(MatchKind.many, exact, '有多位同名患者，请确认是哪一位');
  }
  final numbered =
      pool.where((item) => isSimilarPatientName(name, item.name)).toList();
  final ocr =
      pool.where((item) => isOcrConfusedPatientName(name, item.name)).toList();
  // 高置信：OCR 纠偏里唯一一位地址/电话能对上，且没有编号相近抢候选 → 自动关联。
  // 即使同名形近有多位（王喜梅/王喜娥…），只要只有一人地址或电话对上，仍自动关联。
  final high = ranked([
    for (final item in ocr)
      if (isOcrHighConfidenceMatch(
        paperName: name,
        candidate: item,
        phone: phone,
        address: address,
      ))
        item,
  ]);
  if (high.length == 1 && numbered.isEmpty) {
    final only = high.single;
    if (_identityConflict(only, phone, address)) {
      return PatientMatch(
        MatchKind.conflict,
        high,
        '姓名疑似识别偏差，已关联库中患者，但电话或地址与库中不同，请留意',
      );
    }
    return PatientMatch(MatchKind.unique, high, '姓名疑似识别偏差，且地址或电话一致，已自动关联');
  }
  final similarIds = <int>{};
  final similar = ranked([
    for (final item in [...numbered, ...ocr])
      if (similarIds.add(item.id)) item,
  ]);
  if (similar.isEmpty) {
    return const PatientMatch(MatchKind.none, [], '没有同名患者');
  }
  if (numbered.isNotEmpty && ocr.isNotEmpty) {
    return PatientMatch(
      MatchKind.many,
      similar,
      '有加了编号或姓名相近（疑似识别偏差）的患者，请确认是否同一人',
    );
  }
  if (ocr.isNotEmpty) {
    return PatientMatch(
      MatchKind.many,
      similar,
      '没有同名患者，但有姓名相近（疑似识别偏差）的患者，请确认是否同一人',
    );
  }
  return PatientMatch(MatchKind.many, similar, '没有同名患者，但有加了编号的相近患者，请确认是否同一人');
}

bool _identityConflict(
  PatientCandidate candidate,
  String? phone,
  String? address,
) {
  final paperPhone = blankToNull(phone);
  if (paperPhone != null &&
      !isPlaceholderPatientField(
        candidate.phone,
        patientName: candidate.name,
      )) {
    final stored = patientPhoneValues(candidate.phone);
    if (stored.isNotEmpty && !stored.contains(paperPhone)) return true;
  }
  final paperAddress = blankToNull(address);
  if (paperAddress == null ||
      isPlaceholderPatientField(
        candidate.address,
        patientName: candidate.name,
      )) {
    return false;
  }
  return blankToNull(candidate.address) != paperAddress;
}

/// 患者性别只认这三个值，与患者表单一致。
const patientGenderValues = {'男', '女', '未填'};

/// 纸面性别：空白、“未填”、旧值“未知”都返回 null（视为没写，不与库里比较、不覆盖）。
String? paperGender(String? raw) {
  final text = blankToNull(raw);
  if (text == null || text == '未填' || text == '未知') return null;
  return text;
}

/// 纸面年龄：“7”“7岁”“7 岁”“ 7周岁”都按 7；不是整数返回 null。
int? parsePaperAge(String? raw) {
  final text = blankToNull(raw);
  if (text == null) return null;
  final normalized = text
      .replaceAllMapped(
        RegExp('[０-９]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFF10 + 0x30),
      )
      .replaceAll(RegExp(r'\s+'), '');
  final match = RegExp(r'^(\d{1,3})(周岁|岁)?$').firstMatch(normalized);
  return match == null ? null : int.parse(match.group(1)!);
}

/// 新建患者时写入的性别：没写按“未填”。
String genderForNewPatient(String? raw) => paperGender(raw) ?? '未填';

/// 仅新建患者：纸面年龄空白以 0 表示未填写，不改变已有患者和续行的解析语义。
int? ageForNewPatient(String? raw) =>
    blankToNull(raw) == null ? 0 : parsePaperAge(raw);

String? newPatientFieldError({
  required String? name,
  required String? gender,
  required String? ageText,
  required String? phone,
  bool ageUncertain = false,
}) {
  if (blankToNull(name) == null) return '缺少姓名';
  // 纸上性别空白按“未填”建档；旧值“未知”同样视为未填。
  final genderText = genderForNewPatient(gender);
  if (!patientGenderValues.contains(genderText)) return '性别无法识别';
  if (ageUncertain) return '年龄看不清，请确认';
  final age = ageForNewPatient(ageText);
  if (age == null || age < 0) return '年龄不是有效整数';
  final phoneText = blankToNull(phone);
  if (phoneText != null) {
    final error = invalidPatientPhoneMessage(phoneText);
    if (error != null) return error;
  }
  return null;
}

class DentalMerge {
  const DentalMerge({
    required this.json,
    required this.groupLabels,
    this.positions = const [],
    this.slots = const [],
    this.overflow = const [],
    this.occupied = const [],
  });

  final String json;
  final List<String> groupLabels;

  /// 每个放进去的十字的位置，例如“第 2 个十字”。
  final List<String> positions;

  /// 本次新放入的十字，形如 '分组编号:十字序号'（对应 JSON 键后缀与 chartN）。
  final List<String> slots;

  /// 当天 3 个十字位置都已占满、放不下的新行（不会再建第二个当天分组）。
  final List<ToothCross> overflow;

  /// 当天已占用的十字位置，供用户选择替换哪一个。
  final List<DentalSlot> occupied;
}

class DentalSlot {
  const DentalSlot({
    required this.groupIndex,
    required this.chart,
    required this.label,
    required this.text,
  });

  final int groupIndex;
  final int chart;
  final String label;
  final String text;

  String get key => '$groupIndex:$chart';

  Map<String, Object?> toJson() => {'key': key, 'label': label, 'text': text};
}

DentalMerge mergeDentalCrosses({
  String? existingJson,
  required String date,
  required List<ToothCross> incoming,
}) {
  final data = _decodeDental(existingJson, requireValid: true);
  final indexes = _dateIndexes(data, date);
  final placed = <String>[];
  final positions = <String>[];
  final overflow = <ToothCross>[];
  final slots = <String>[];
  final groups = indexes.isEmpty ? <int>[] : [...indexes];
  if (groups.isEmpty) {
    final created = _nextIndex(data);
    groups.add(created);
    data['date-$created'] = date;
    _blankGroup(data, created);
  }
  for (final tooth in incoming) {
    var stored = false;
    for (final index in groups) {
      final slot = _firstFreeSlot(data, index);
      if (slot == null) continue;
      _writeSlot(data, index, slot, tooth);
      stored = true;
      placed.add(_groupLabel(groups, index));
      positions.add('${_slotPrefix(groups, index)}第 $slot 个十字');
      slots.add('$index:$slot');
      break;
    }
    if (!stored) overflow.add(tooth);
  }
  final occupied = <DentalSlot>[];
  if (overflow.isNotEmpty) {
    for (final index in groups) {
      for (var chart = 1; chart <= 3; chart++) {
        occupied.add(
          DentalSlot(
            groupIndex: index,
            chart: chart,
            label: '${_slotPrefix(groups, index)}第 $chart 个十字',
            text: _slotText(data, index, chart),
          ),
        );
      }
    }
  }
  return DentalMerge(
    json: jsonEncode(data),
    groupLabels: placed,
    positions: positions,
    slots: slots,
    overflow: overflow,
    occupied: occupied,
  );
}

String _slotText(Map<String, dynamic> data, int index, int chart) {
  String part(String key) => data['chart$chart-$key-$index']?.toString() ?? '';
  final quadrants = [
    part('top-left'),
    part('top-right'),
    part('bottom-left'),
    part('bottom-right'),
  ];
  final note = part('note');
  return '${quadrants.map((q) => q.isEmpty ? '-' : q).join(' | ')}'
      '${note.isEmpty ? '' : ' · $note'}';
}

/// AI 录入不能替换历史十字；溢出行只能不录入。
String applyDentalOverflow({
  required String baseJson,
  required List<ToothCross> overflow,
  required Map<String, Object?> choices,
}) {
  _decodeDental(baseJson, requireValid: true);
  return baseJson;
}

Map<String, Object?> toothCrossJson(ToothCross tooth) => {
  'topLeft': tooth.topLeft,
  'topRight': tooth.topRight,
  'bottomLeft': tooth.bottomLeft,
  'bottomRight': tooth.bottomRight,
  'note': tooth.note,
};

/// 识别行里的牙位（会话保存用，含确认提示）。
Map<String, Object?> paperToothJson(
  ToothCross tooth, {
  bool forModel = false,
}) => {
  'topLeft': tooth.topLeft,
  'topRight': tooth.topRight,
  'bottomLeft': tooth.bottomLeft,
  'bottomRight': tooth.bottomRight,
  'note': tooth.note,
  'uncertain': tooth.uncertain,
  if (!forModel) 'checkReason': tooth.checkReason,
};

ToothCross toothCrossFromJson(Object? raw) {
  final map = raw is Map ? raw : const {};
  String side(String key) => compactToothQuadrant(map[key]?.toString());
  return normalizeToothCross(
    ToothCross(
      topLeft: side('topLeft'),
      topRight: side('topRight'),
      bottomLeft: side('bottomLeft'),
      bottomRight: side('bottomRight'),
      note: map['note']?.toString() ?? '',
    ),
  );
}

/// 库中牙位按日期行数（date-N），用于绑定后的缩略提示。
int dentalHistoryRowCount(String? existingJson) {
  final data = _decodeDental(existingJson);
  return [
    for (final key in data.keys)
      if (key.startsWith('date-'))
        if (int.tryParse(key.substring('date-'.length)) != null) key,
  ].length;
}

/// 库中牙位按日期拆成可读明细（详情页用；不含患者基本信息）。
List<Map<String, Object?>> dentalHistoryDetailRows(String? existingJson) {
  final data = _decodeDental(existingJson);
  final indexes = <int>[
    for (final key in data.keys)
      if (key.startsWith('date-'))
        if (int.tryParse(key.substring('date-'.length)) case final int i) i,
  ]..sort();
  return [
    for (final index in indexes)
      {
        'date': data['date-$index']?.toString() ?? '',
        'crosses': [
          for (var chart = 1; chart <= 3; chart++)
            if (_slotHasMark(data, index, chart))
              {'slot': chart, 'text': _slotReadable(data, index, chart)},
        ],
      },
  ];
}

bool _slotHasMark(Map<String, dynamic> data, int index, int chart) {
  for (final part in [
    'top-left',
    'top-right',
    'bottom-left',
    'bottom-right',
    'note',
  ]) {
    if (blankToNull(data['chart$chart-$part-$index']?.toString()) != null) {
      return true;
    }
  }
  return false;
}

String _slotReadable(Map<String, dynamic> data, int index, int chart) {
  const names = {
    'top-left': '左上',
    'top-right': '右上',
    'bottom-left': '左下',
    'bottom-right': '右下',
  };
  final parts = [
    for (final e in names.entries)
      if (blankToNull(data['chart$chart-${e.key}-$index']?.toString())
          case final v?)
        '${e.value}$v',
  ];
  final note = blankToNull(data['chart$chart-note-$index']?.toString());
  if (parts.isEmpty && note == null) return '空';
  if (note == null) return parts.join('、');
  if (parts.isEmpty) return note;
  return '${parts.join('、')} · $note';
}

/// 绑定老患者后的轻量提示：本次纸上就诊／收费／预约追加到库中，不覆盖旧史。
String patientHistoryAppendHint({
  required int dentalRows,
  required int chargeCount,
  required int appointmentCount,
}) {
  final parts = <String>[
    dentalRows > 0 ? '牙位已有 $dentalRows 行' : '牙位暂无记录',
    chargeCount > 0 ? '收费已有 $chargeCount 笔' : '收费暂无记录',
    appointmentCount > 0 ? '预约已有 $appointmentCount 条' : '预约暂无记录',
  ];
  return '库中${parts.join('，')}。'
      '本次纸上就诊／收费／预约将追加到该患者后面，不会覆盖旧史。';
}

/// 已有患者的牙位安全提示。用户按“行”计：一个日期一行，一行最多 3 个十字。
String toothSafetyNotice({
  required String? existingJson,
  required String date,
  List<String> newSlots = const [],
}) {
  final data = _decodeDental(existingJson);
  final all = <int>[
    for (final key in data.keys)
      if (key.startsWith('date-'))
        if (int.tryParse(key.substring('date-'.length)) case final int i) i,
  ]..sort();
  final buffer = StringBuffer('该患者已有 ${all.length} 行牙位记录（按日期）；');
  final day = _dateIndexes(data, date);
  if (day.isEmpty) {
    buffer.write('本次新增第 ${all.length + 1} 行 $date');
  } else {
    final index = day.first;
    var used = 0;
    for (var chart = 1; chart <= 3; chart++) {
      final filled = [
        'top-left',
        'top-right',
        'bottom-left',
        'bottom-right',
        'note',
      ].any(
        (part) =>
            blankToNull(data['chart$chart-$part-$index']?.toString()) != null,
      );
      if (filled) used += 1;
    }
    final slots = [
      for (final slot in newSlots)
        if (slot.startsWith('$index:')) slot.substring('$index:'.length),
    ];
    buffer.write(
      '本次写入已有的 $date 这一行（第 ${all.indexOf(index) + 1} 行），'
      '该行已有 $used 个十字，',
    );
    buffer.write(slots.isEmpty ? '本次没有可放的空位' : '本次放第 ${slots.join('、')} 个');
  }
  buffer.write('；不会覆盖已有记录');
  return buffer.toString();
}

Map<String, dynamic> _decodeDental(String? raw, {bool requireValid = false}) {
  if (raw == null || raw.trim().isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } on FormatException {
    if (requireValid) rethrow;
    return {};
  }
  if (requireValid) {
    throw const FormatException('牙位历史不是有效的记录对象');
  }
  return {};
}

/// 整段 JSON 写入前检查：只允许在全空十字追加，所有已有内容必须原样保留。
bool preservesDentalHistory(String? existingJson, String proposedJson) {
  final before = _decodeDental(existingJson, requireValid: true);
  final after = _decodeDental(proposedJson, requireValid: true);
  for (final entry in before.entries) {
    if (after.containsKey(entry.key) &&
        jsonEncode(entry.value) == jsonEncode(after[entry.key])) {
      continue;
    }
    final slot = RegExp(
      r'^chart([1-3])-(?:top-left|top-right|bottom-left|bottom-right|note)-(\d+)$',
    ).firstMatch(entry.key);
    if (slot == null ||
        _slotHasMark(before, int.parse(slot[2]!), int.parse(slot[1]!))) {
      return false;
    }
    if (!after.containsKey(entry.key)) return false;
  }
  return true;
}

List<int> _dateIndexes(Map<String, dynamic> data, String date) {
  final target = parseDateOnly(date);
  final indexes = <int>[];
  for (final entry in data.entries) {
    if (!entry.key.startsWith('date-')) continue;
    final index = int.tryParse(entry.key.substring('date-'.length));
    if (index == null) continue;
    final current = parseDateOnly(entry.value?.toString());
    if (target != null && current != null && _sameDay(target, current)) {
      indexes.add(index);
    }
  }
  indexes.sort();
  return indexes;
}

int _nextIndex(Map<String, dynamic> data) {
  var maxIndex = -1;
  for (final key in data.keys) {
    final index = int.tryParse(key.split('-').last);
    if (index != null && index > maxIndex) maxIndex = index;
  }
  return maxIndex + 1;
}

void _blankGroup(Map<String, dynamic> data, int index) {
  for (var chart = 1; chart <= 3; chart++) {
    data['chart$chart-top-left-$index'] = '';
    data['chart$chart-top-right-$index'] = '';
    data['chart$chart-bottom-left-$index'] = '';
    data['chart$chart-bottom-right-$index'] = '';
    data['chart$chart-note-$index'] = '';
  }
}

int? _firstFreeSlot(Map<String, dynamic> data, int index) {
  for (var chart = 1; chart <= 3; chart++) {
    final used = [
      data['chart$chart-top-left-$index'],
      data['chart$chart-top-right-$index'],
      data['chart$chart-bottom-left-$index'],
      data['chart$chart-bottom-right-$index'],
      data['chart$chart-note-$index'],
    ].any((value) => blankToNull(value?.toString()) != null);
    if (!used) return chart;
  }
  return null;
}

void _writeSlot(
  Map<String, dynamic> data,
  int index,
  int chart,
  ToothCross tooth,
) {
  data['chart$chart-top-left-$index'] = tooth.topLeft;
  data['chart$chart-top-right-$index'] = tooth.topRight;
  data['chart$chart-bottom-left-$index'] = tooth.bottomLeft;
  data['chart$chart-bottom-right-$index'] = tooth.bottomRight;
  data['chart$chart-note-$index'] = tooth.note;
}

String _groupLabel(List<int> groups, int index) {
  final position = groups.indexOf(index) + 1;
  return '第 $position 组';
}

String _slotPrefix(List<int> groups, int index) =>
    groups.length > 1 ? _groupLabel(groups, index) : '';

EntryDraft buildPatientDraft({
  required ScopedRows scoped,
  required Set<AiScope> scopes,
  required VisitScope visitScope,
  required PatientMatch Function(PaperRow row) matchOf,
  required String? Function(int patientId) dentalJsonOf,
  required List<ExistingCharge> existingCharges,
  required List<ExistingAppointment> existingAppointments,
  Map<String, int>? selectedPatientIds,

  /// 用户手动搜到的老患者：可能不在姓名匹配候选里（OCR 认错名）。
  PatientCandidate? Function(int id)? resolveSelected,
}) {
  final items = <DraftItem>[];
  var patientNo = 0;
  var chargeNo = 0;
  var appointmentNo = 0;
  final selections = selectedPatientIds ?? const {};
  final named = [
    for (final row in [...scoped.included, ...scoped.missingDate])
      if (blankToNull(row.name) != null) row,
  ];
  for (final row in scoped.missingDate) {
    // 附加条目跟随所在纸面行；那一行待补日期时只提示一次。
    if (row.extraId != null) continue;
    if (!row.strikeUncertain &&
        !row.continuesPrevious &&
        isBareContinuationRow(row)) {
      // 只有牙位／就诊项目、又没法自动归到上一位的行：不当成空白患者，让用户选。
      final canMerge = named.any(
        (other) =>
            other.imageId == row.imageId && other.rowIndex < row.rowIndex,
      );
      items.add(
        DraftItem(
          id: 'unattributed-${paperRowRef(row)}',
          label: '第 ${row.rowIndex} 行',
          kind: 'patient',
          action: DraftAction.incomplete,
          source: '${row.imageId} 第 ${row.rowIndex} 行',
          fields: {
            'name': '无法归属',
            'unattributed': {
              'ref': paperRowRef(row),
              'row': row.rowIndex,
              'canMerge': canMerge,
              'text': [
                if (row.tooth?.hasMark == true)
                  toothCrossText(toothCrossJson(row.tooth!)),
                if (blankToNull(row.visitItem) != null) row.visitItem,
              ].join(' · '),
            },
          },
          blockReason: '无法归属',
        ),
      );
      continue;
    }
    patientNo += 1;
    items.add(
      DraftItem(
        id: 'pending-date-$patientNo',
        label: '患者 $patientNo',
        kind: 'patient',
        action: DraftAction.incomplete,
        source: '${row.imageId} 第 ${row.rowIndex} 行',
        fields: {
          'name': row.name ?? '未识别姓名',
          if (row.strikeUncertain) 'strikeRows': _strikeFields([row]),
        },
        blockReason: '待补日期',
      ),
    );
  }
  final groups = _patientGroups(scoped.included);
  final chosen = assignPatientSelections(selections, [
    for (final group in groups)
      (group.first.name, [for (final row in group) paperRowRef(row)]),
  ]);
  var groupNo = -1;
  for (final group in groups) {
    groupNo += 1;
    patientNo += 1;
    final head = group.first;
    final label = '患者 $patientNo';
    final groupKey = 'group-$patientNo';
    final match = matchOf(head);
    final selectionKey = chosen[groupNo]?.$1;
    final selectedId = chosen[groupNo]?.$2;
    final selected =
        selectedId == null || selectedId == -1
            ? null
            : match.candidates
                    .where((item) => item.id == selectedId)
                    .firstOrNull ??
                resolveSelected?.call(selectedId);
    final wantsPatient = scopes.contains(AiScope.patient);
    final visitDates = [
      for (final row in group)
        if (parseDateOnly(row.visitDate) != null) parseDateOnly(row.visitDate)!,
    ]..sort();
    final fieldError = newPatientFieldError(
      name: head.name,
      gender: head.gender,
      ageText: head.ageText,
      phone: head.phone,
      ageUncertain: head.uncertainFields.contains('ageText'),
    );
    late final DraftAction action;
    PatientCandidate? linked;
    String? reason;
    int? patientId;
    int? revision;
    if (selectedId == -1 && wantsPatient) {
      action = fieldError == null ? DraftAction.create : DraftAction.incomplete;
      reason = fieldError;
    } else if (selected != null) {
      patientId = selected.id;
      revision = selected.revision;
      linked = selected;
      action =
          wantsPatient && _patientFieldsDiffer(head, selected)
              ? DraftAction.update
              : DraftAction.exists;
    } else if (match.kind == MatchKind.many) {
      action = DraftAction.choose;
      reason = '待选择';
    } else if (match.kind == MatchKind.unique ||
        match.kind == MatchKind.conflict) {
      patientId = match.candidates.single.id;
      revision = match.candidates.single.revision;
      linked = match.candidates.single;
      action =
          wantsPatient && _patientFieldsDiffer(head, match.candidates.single)
              ? DraftAction.update
              : DraftAction.exists;
    } else if (wantsPatient) {
      action = fieldError == null ? DraftAction.create : DraftAction.incomplete;
      reason = fieldError ?? '拟新增患者';
    } else {
      action = DraftAction.incomplete;
      reason = '待关联现有患者，或新建包含患者录入的会话';
    }
    final patientItem = DraftItem(
      id: groupKey,
      label: label,
      kind: 'patient',
      action:
          wantsPatient
              ? action
              : (patientId == null ? action : DraftAction.exists),
      source: group
          .map((row) => '${row.imageId} 第 ${row.rowIndex} 行')
          .toSet()
          .join('、'),
      fields: {
        'name': head.name,
        'gender': paperGender(head.gender),
        'age':
            action == DraftAction.create
                ? ageForNewPatient(head.ageText)?.toString()
                : head.ageText,
        if (head.uncertainFields.contains('ageText')) 'ageUncertain': true,
        'phone': head.phone,
        'address': head.address,
        'patientId': patientId,
        // 新患者：就诊日期即初诊日期；已有患者只是本次就诊日期，不改初诊日期。
        'visitDate': visitDates.isEmpty ? null : _dateText(visitDates.first),
        'candidates': [
          for (final candidate in [
            ...match.candidates,
            if (selected != null &&
                !match.candidates.any((c) => c.id == selected.id))
              selected,
          ])
            _candidateFields(candidate, head.name),
        ],
        'matchReason': match.reason,
        if (_strikeFields(group).isNotEmpty) 'strikeRows': _strikeFields(group),
        if (linked != null) 'db': patientCandidateFields(linked),
        if (linked != null && wantsPatient)
          'conflicts': patientFieldConflicts(head, linked),
        if (linked != null && wantsPatient)
          'fills': patientFieldFills(head, linked),
        if (match.kind == MatchKind.conflict ||
            (match.kind == MatchKind.unique && match.reason.contains('识别偏差')))
          'matchNotice': match.reason,
        if (selectionKey != null && (selectedId == -1 || selected != null))
          'selectionKey': selectionKey,
      },
      groupKey: groupKey,
      blockReason: reason,
      baseRevision: revision,
    );
    if (!wantsPatient && patientId != null) {
      patientItem.action = DraftAction.exists;
      patientItem.blockReason = null;
    }
    if (!wantsPatient && patientId == null && action == DraftAction.choose) {
      patientItem.blockReason = '待选择';
    }
    if (strikeRowsOf(patientItem).isNotEmpty) {
      // 划线拿不准：整条记录先挂起，用户选“保留／忽略”后重建草稿。
      patientItem.action = DraftAction.incomplete;
      patientItem.blockReason = '有划线待确认';
    }
    items.add(patientItem);
    if (wantsPatient && patientItem.action != DraftAction.choose) {
      _addTeeth(
        items: items,
        group: group,
        groupKey: groupKey,
        patientItem: patientItem,
        dentalJsonOf: dentalJsonOf,
        patientId: patientId,
      );
    }
    if (scopes.contains(AiScope.finance)) {
      for (final row in group) {
        final charge = buildChargeItem(
          row: row,
          number: ++chargeNo,
          groupKey: groupKey,
          patientId: patientId,
          existing: existingCharges,
          patientBlocked:
              patientItem.action == DraftAction.incomplete ||
              patientItem.action == DraftAction.choose,
        );
        if (charge != null) items.add(charge);
      }
    }
    if (scopes.contains(AiScope.appointment)) {
      for (final row in group) {
        final appointment = buildAppointmentItem(
          row: row,
          number: ++appointmentNo,
          groupKey: groupKey,
          patientId: patientId,
          existing: existingAppointments,
          patientBlocked:
              patientItem.action == DraftAction.incomplete ||
              patientItem.action == DraftAction.choose,
        );
        if (appointment != null) items.add(appointment);
      }
    }
    // 放在收费/预约之后：字段冲突只拦患者资料本身，不影响按已关联患者录入其它项。
    _applyPatientConflicts(patientItem);
  }
  if (scopes.contains(AiScope.finance)) {
    _attachOrphanChargeLines(items, scoped.orphans);
  }
  return EntryDraft(
    version: 1,
    mode: AiSessionMode.patient,
    scopes: scopes,
    items: items,
    rangeLabel: visitScope.label,
  );
}

/// 纸上和库里都不为空且不同的患者字段：默认保留库里原值，用户可逐项改用纸上的。
List<Map<String, Object?>> patientFieldConflicts(
  PaperRow row,
  PatientCandidate candidate,
) => [
  for (final diff in _patientDiffs(row, candidate))
    if (!diff.dbEmpty)
      {
        'key': diff.key,
        'label': diff.label,
        'db': diff.db,
        'paper': diff.paper,
      },
];

/// 库里为空、由纸面补上的字段（不算冲突）。
List<String> patientFieldFills(PaperRow row, PatientCandidate candidate) => [
  for (final diff in _patientDiffs(row, candidate))
    if (diff.dbEmpty) diff.key,
];

class _PatientDiff {
  const _PatientDiff(this.key, this.label, this.db, this.paper, this.dbEmpty);
  final String key;
  final String label;
  final String db;
  final String paper;
  final bool dbEmpty;
}

List<_PatientDiff> _patientDiffs(PaperRow row, PatientCandidate candidate) {
  final diffs = <_PatientDiff>[];
  final paperName = blankToNull(row.name);
  final dbName = blankToNull(candidate.name);
  if (paperName != null && paperName != dbName) {
    diffs.add(
      _PatientDiff('name', '姓名', candidate.name, paperName, dbName == null),
    );
  }
  final phone = blankToNull(row.phone);
  if (phone != null) {
    final stored = patientPhoneValues(candidate.phone);
    if (!stored.contains(phone)) {
      diffs.add(
        _PatientDiff(
          'phone',
          '电话',
          candidate.phone?.trim() ?? '',
          phone,
          stored.isEmpty,
        ),
      );
    }
  }
  final address = blankToNull(row.address);
  if (address != null && blankToNull(candidate.address) != address) {
    diffs.add(
      _PatientDiff(
        'address',
        '地址',
        candidate.address?.trim() ?? '',
        address,
        blankToNull(candidate.address) == null ||
            isPlaceholderPatientField(
              candidate.address,
              patientName: candidate.name,
            ),
      ),
    );
  }
  final gender = paperGender(row.gender);
  if (gender != null && gender != candidate.gender) {
    diffs.add(
      _PatientDiff(
        'gender',
        '性别',
        candidate.gender,
        gender,
        blankToNull(candidate.gender) == null,
      ),
    );
  }
  final age = parsePaperAge(row.ageText);
  if (age != null && age != candidate.age) {
    diffs.add(
      _PatientDiff('age', '年龄', '${candidate.age}', '$age', candidate.age <= 0),
    );
  }
  return diffs;
}

List<Map<String, Object?>> _conflictList(DraftItem item) {
  final raw = item.fields['conflicts'];
  if (raw is! List) return const [];
  return [
    for (final entry in raw)
      if (entry is Map) entry.map((k, v) => MapEntry(k.toString(), v)),
  ];
}

/// 冲突字段选了保留库里原值，或库里为空的字段选了不补（提交时都不写这个字段）。
bool keepsDbValue(DraftItem item, String key) {
  final status = patientFieldStatus(item, key);
  return status == 'keep' || status == 'nofill';
}

List<String> _fillList(DraftItem item) {
  final raw = item.fields['fills'];
  return raw is List ? [for (final key in raw) key.toString()] : const [];
}

/// 已关联患者可选新旧的字段。
const patientChoiceFields = {
  'name': '姓名',
  'gender': '性别',
  'age': '年龄',
  'phone': '电话',
  'address': '地址',
};

/// 患者字段这次会怎么写：same（一致/无需处理）、keep（保留库里）、update（用纸上）、
/// fill（库里为空，用纸上补）、nofill（库里为空，不补）。冲突未选时默认 keep。
String patientFieldStatus(DraftItem item, String key) {
  final fields = _resolution(item)['fields'];
  final pick = fields is Map ? fields[key]?.toString() : null;
  if (_conflictList(item).any((c) => c['key'] == key)) {
    return switch (pick) {
      'db' => 'keep',
      'paper' => 'update',
      _ => 'keep',
    };
  }
  if (_fillList(item).contains(key)) return pick == 'db' ? 'nofill' : 'fill';
  return 'same';
}

/// 卡片／详情基本信息展示的「将写入」文案，与新旧对比「将写入」列同一套 picks。
/// 拟新增（未关联）仍显示纸面识别值；已关联按 keep/update/fill/nofill 取值。
String patientFieldWillWriteShown(
  DraftItem item,
  String key, {
  required String Function(Object?) format,
  String empty = '未填写',
}) {
  final f = item.fields;
  final db = f['db'] is Map ? f['db'] as Map : null;
  final linked = f['patientId'] != null && db != null;
  final paper = format(f[key]);
  if (!linked) return paper;

  final conflict =
      _conflictList(item).where((c) => c['key'] == key).firstOrNull;
  final status = patientFieldStatus(item, key);
  return switch (status) {
    'keep' => format(conflict?['db'] ?? db[key]),
    'update' => format(conflict?['paper'] ?? f[key]),
    'fill' => format(conflict?['paper'] ?? f[key]),
    'nofill' => empty,
    _ =>
      (key == 'age' && blankToNull(f[key]?.toString()) == null) ||
              paper == empty
          ? format(db[key] ?? f[key])
          : paper,
  };
}

/// 已关联卡片基本信息旁的色标：与新旧对比一致。
/// 冲突/补上字段用 patientFieldStatus；其余可选字段与病历号在对比里也标「保留」。
/// 拟新增或无需标记时返回 null。
String? patientCardFieldTagStatus(DraftItem item, String key) {
  if (item.fields['patientId'] == null) return null;
  if (key == 'medicalRecordNumber') return 'keep';
  final status = patientFieldStatus(item, key);
  if (status != 'same') return status;
  // 对比侧对相同字段也会标保留（见 compare side 的 same→keep）。
  if (patientChoiceFields.containsKey(key)) return 'keep';
  return null;
}

/// 卡片上的非阻塞提示：“N 项新旧不同，默认保留旧值”；没有冲突返回 null。
String? patientConflictHint(DraftItem item) {
  final conflicts = _conflictList(item);
  if (conflicts.isEmpty) return null;
  final updated =
      conflicts
          .where(
            (c) => patientFieldStatus(item, c['key'].toString()) == 'update',
          )
          .length;
  final base = '${conflicts.length} 项新旧不同，默认保留旧值';
  return updated == 0 ? base : '$base（已改用新值 $updated 项）';
}

const patientFieldStatusText = {
  'same': '一致',
  'keep': '保留库里',
  'update': '用纸上',
  'fill': '补上',
  'nofill': '不补',
  'pending': '待选',
};

final _choicePattern = RegExp(
  r'(姓名|名字|地址|住址|电话|手机号|手机|号码|性别|年龄)\s*(?:还是|就|也|都)?\s*'
  r'(保留旧的|保留原来的|保留库里的|保留原值|保留旧|保留|用旧的|用原来的|用库里的|用旧|'
  r'不要补|不用补|不补|不更新|不改|'
  r'用新的|用纸上的|用新|改成新的|换成新的|更新|补上|要补|补)',
);

/// 从一句话里认出“地址保留旧的／电话用新的／年龄不补”这类新旧选择：字段 → db|paper。
Map<String, String> parseFieldChoices(String text) {
  final out = <String, String>{};
  for (final m in _choicePattern.allMatches(text)) {
    final key = switch (m.group(1)!) {
      '姓名' || '名字' => 'name',
      '地址' || '住址' => 'address',
      '电话' || '手机号' || '手机' || '号码' => 'phone',
      '性别' => 'gender',
      _ => 'age',
    };
    final verb = m.group(2)!;
    final keep =
        verb.startsWith('不') ||
        verb.contains('旧') ||
        verb.contains('原') ||
        verb.contains('库里') ||
        verb == '保留';
    out[key] = keep ? 'db' : 'paper';
  }
  return out;
}

/// 这句话除了新旧选择（和患者名字、语气词）之外没有别的内容：可以不调模型直接处理。
bool isOnlyFieldChoices(String text, {Iterable<String> names = const []}) {
  var rest = text.replaceAll(_choicePattern, '');
  for (final name in names) {
    if (name.trim().isNotEmpty) rest = rest.replaceAll(name.trim(), '');
  }
  rest = rest.replaceAll(
    RegExp(
      r'[\s，,。.；;、！!？?：:]|的|和|与|及|并且|并|也|都|吧|啊|呢|请|麻烦|帮我|把|患者|这条|这个人|其他不变|其它不变',
    ),
    '',
  );
  return rest.isEmpty;
}

/// 按用户说的新旧选择改这一条患者记录；返回改动描述（如“患者 1 地址：用纸上 → 保留库里”）。
/// 没有差异的字段不处理，放进 [ignored]。
List<String> applyFieldChoices(
  DraftItem item,
  Map<String, String> choices, {
  List<String>? ignored,
}) {
  if (item.kind != 'patient' || item.skipped) return const [];
  final changes = <String>[];
  final resolution = _resolution(item);
  final current = resolution['fields'];
  final next = <String, Object?>{
    if (current is Map)
      ...current.map((key, value) => MapEntry(key.toString(), value)),
  };
  for (final entry in choices.entries) {
    final before = patientFieldStatus(item, entry.key);
    if (before == 'same') {
      ignored?.add(patientChoiceFields[entry.key] ?? entry.key);
      continue;
    }
    next[entry.key] = entry.value;
    item.fields['resolution'] = {...resolution, 'fields': next};
    final after = patientFieldStatus(item, entry.key);
    if (after != before) {
      changes.add(
        '${item.label} ${patientChoiceFields[entry.key] ?? entry.key}：'
        '${patientFieldStatusText[before]} → ${patientFieldStatusText[after]}',
      );
    }
  }
  item.fields['resolution'] = {...resolution, 'fields': next};
  refreshDraftItem(item);
  return changes;
}

Map<String, Object?> _carryPatientChoices(
  DraftItem from,
  DraftItem to,
  Map<Object?, Object?> resolution,
) {
  Map<String, Object?>? conflictOf(DraftItem item, String key) =>
      _conflictList(item).where((c) => c['key'] == key).firstOrNull;
  final kept = <String, Object?>{};
  final fields = resolution['fields'];
  if (fields is Map) {
    fields.forEach((k, v) {
      final key = k.toString();
      final a = conflictOf(from, key);
      final b = conflictOf(to, key);
      if (a != null && b != null) {
        if (a['db'] == b['db'] && a['paper'] == b['paper']) kept[key] = v;
      } else if (a == null &&
          b == null &&
          _fillList(from).contains(key) &&
          _fillList(to).contains(key)) {
        kept[key] = v;
      }
    });
  }
  return {
    ...resolution.map((key, value) => MapEntry(key.toString(), value)),
    'fields': kept,
  };
}

void _applyPatientConflicts(DraftItem item) {
  if (_conflictList(item).isEmpty || item.action != DraftAction.update) return;
  item.fields['baseAction'] = DraftAction.update.name;
  item.fields['baseReason'] = item.blockReason;
  refreshDraftItem(item);
}

bool _patientFieldsDiffer(PaperRow row, PatientCandidate candidate) {
  final paperName = blankToNull(row.name);
  final dbName = blankToNull(candidate.name);
  if (paperName != null && paperName != dbName) return true;
  final phone = blankToNull(row.phone);
  if (phone != null && !patientPhoneValues(candidate.phone).contains(phone)) {
    return true;
  }
  final address = blankToNull(row.address);
  if (address != null && blankToNull(candidate.address) != address) return true;
  final gender = paperGender(row.gender);
  if (gender != null && gender != candidate.gender) return true;
  final age = parsePaperAge(row.ageText);
  if (age != null && age != candidate.age) return true;
  return false;
}

Map<String, Object?> patientCandidateFields(PatientCandidate candidate) => {
  'id': candidate.id,
  'name': candidate.name,
  'gender': candidate.display(candidate.gender),
  'age': candidate.age,
  'phone': candidate.display(candidate.phone),
  'address': candidate.display(candidate.address),
  'medicalRecordNumber': candidate.display(candidate.medicalRecordNumber),
  'lastVisitDate': candidate.display(candidate.lastVisitDate),
  'firstVisitDate': candidate.display(
    parseDateOnly(candidate.firstVisitDate) == null
        ? candidate.firstVisitDate
        : _dateText(parseDateOnly(candidate.firstVisitDate)!),
  ),
};

Map<String, Object?> _candidateFields(
  PatientCandidate candidate,
  String? name,
) {
  final paper = blankToNull(name);
  if (paper == null || candidate.name == paper) {
    return {...patientCandidateFields(candidate), 'similar': false};
  }
  final ocr = isOcrConfusedPatientName(paper, candidate.name);
  return {
    ...patientCandidateFields(candidate),
    'similar': true,
    'similarKind': ocr ? 'ocr' : 'numbered',
  };
}

void _addTeeth({
  required List<DraftItem> items,
  required List<PaperRow> group,
  required String groupKey,
  required DraftItem patientItem,
  required String? Function(int patientId) dentalJsonOf,
  required int? patientId,
}) {
  final dated = <String, List<PaperRow>>{};
  for (final row in group) {
    final date = parseDateOnly(row.visitDate);
    if (date == null) continue;
    final tooth = row.tooth;
    final hasCross = tooth != null && (tooth.hasMark || tooth.needsCheck);
    // 十字为空但写了就诊项目：生成只有备注的十字（象限留空）。
    if (!hasCross && blankToNull(row.visitItem) == null) continue;
    dated.putIfAbsent(_dateText(date), () => []).add(row);
  }
  for (final entry in dated.entries) {
    final checking = entry.value.where((row) => row.tooth?.needsCheck == true);
    if (checking.isNotEmpty) {
      final reason =
          checking
              .map((row) => row.tooth!.checkReason)
              .whereType<String>()
              .firstOrNull;
      items.add(
        DraftItem(
          id: '$groupKey-tooth-${entry.key}',
          label: '${patientItem.label} 牙位',
          kind: 'tooth',
          action: DraftAction.incomplete,
          source: patientItem.source,
          fields: {
            'date': entry.key,
            'rowRefs':
                {for (final row in entry.value) paperRowRef(row)}.toList(),
          },
          groupKey: groupKey,
          blockReason: reason ?? '牙位看不清，需对照原图确认',
        ),
      );
      continue;
    }
    final incoming = [
      for (final row in entry.value)
        ToothCross(
          topLeft: row.tooth?.topLeft ?? '',
          topRight: row.tooth?.topRight ?? '',
          bottomLeft: row.tooth?.bottomLeft ?? '',
          bottomRight: row.tooth?.bottomRight ?? '',
          note: blankToNull(row.visitItem) ?? row.tooth?.note.trim() ?? '',
        ),
    ];
    final DentalMerge merged;
    try {
      merged = mergeDentalCrosses(
        existingJson: patientId == null ? null : dentalJsonOf(patientId),
        date: entry.key,
        incoming: incoming,
      );
    } on FormatException {
      items.add(
        DraftItem(
          id: '$groupKey-tooth-${entry.key}',
          label: '${patientItem.label} 牙位',
          kind: 'tooth',
          action: DraftAction.incomplete,
          source: patientItem.source,
          fields: {'date': entry.key},
          groupKey: groupKey,
          blockReason: '已有牙位历史格式异常，请在患者管理核对；本次不会覆盖原记录',
        ),
      );
      continue;
    }
    final item = DraftItem(
      id: '$groupKey-tooth-${entry.key}',
      label: '${patientItem.label} 牙位',
      kind: 'tooth',
      action: DraftAction.append,
      source: patientItem.source,
      fields: {
        'date': entry.key,
        'rowRefs': {for (final row in entry.value) paperRowRef(row)}.toList(),
        'dentalJson': merged.json,
        'baseJson': merged.json,
        'groups': merged.groupLabels,
        'positions': merged.positions,
        'newSlots': merged.slots,
        'crosses': [for (final tooth in incoming) toothCrossJson(tooth)],
        'count': incoming.length,
        'existingJson':
            patientId == null ? null : (dentalJsonOf(patientId) ?? ''),
        if (merged.overflow.isNotEmpty) ...{
          'overflow': [
            for (final tooth in merged.overflow) toothCrossJson(tooth),
          ],
          'occupied': [for (final slot in merged.occupied) slot.toJson()],
        },
        'baseAction': DraftAction.append.name,
      },
      groupKey: groupKey,
    );
    refreshDraftItem(item);
    items.add(item);
  }
}

DraftItem? buildChargeItem({
  required PaperRow row,
  required int number,
  required String groupKey,
  required int? patientId,
  required List<ExistingCharge> existing,
  required bool patientBlocked,
}) {
  final hasReceivable = blankToNull(row.receivableText) != null;
  final hasReceived = blankToNull(row.receivedText) != null;
  if (!hasReceivable && !hasReceived) return null;
  final receivableParsed = parseMoney(row.receivableText);
  final receivedParsed = parseMoney(row.receivedText);
  final label = '收费 $number';
  final source = '${row.imageId} 第 ${row.rowIndex} 行';
  final chargeItem = mergeChargeItemLines(row.chargeItem);
  final chargeItemUncertain = isUncertainField(row, 'chargeItem');
  final visitItem = blankToNull(row.visitItem);
  final itemName = chargeItem ?? visitItem ?? defaultChargeItemName;
  final itemSource =
      chargeItem != null
          ? '收费项目'
          : visitItem != null
          ? '就诊项目（收费项目为空）'
          : '默认（收费项目、就诊项目都为空）';
  final paymentRaw = blankToNull(row.paymentMethod);
  final payment =
      isUncertainField(row, 'paymentMethod')
          ? null
          : normalizePaperPaymentMethod(paymentRaw);
  final date = parseDateOnly(row.chargeDate ?? row.visitDate);
  final amountUnclear =
      isUncertainField(row, 'receivable') ||
      isUncertainField(row, 'received') ||
      (hasReceivable && receivableParsed == null) ||
      (hasReceived && receivedParsed == null);
  // 只写应收：实收留空；只写实收：应收留空。两者留空都按 0 保存，不拦截。
  final receivable = hasReceivable ? receivableParsed : 0.0;
  final received = hasReceived ? receivedParsed : 0.0;
  final duplicate =
      !amountUnclear &&
      patientId != null &&
      date != null &&
      existing.any((item) {
        return item.patientId == patientId &&
            item.itemName == itemName &&
            sameMoney(item.itemPrice, receivable!) &&
            sameMoney(item.totalPrice, received!) &&
            _sameDay(item.chargeDate, date);
      });
  final DraftAction base;
  String? baseReason;
  if (amountUnclear) {
    base = DraftAction.incomplete;
    baseReason = '金额看不清或不是数字，请对照原图修改';
  } else if (duplicate) {
    base = DraftAction.exists;
    baseReason = '疑似已录入';
  } else {
    base = DraftAction.create;
  }
  final item = DraftItem(
    id: 'charge-$number',
    label: label,
    kind: 'charge',
    action: base,
    source: source,
    fields: {
      'patientId': patientId,
      'itemName': itemName,
      'itemSource': itemSource,
      'itemNameBase': itemName,
      'itemSourceBase': itemSource,
      'chargeItemUncertain': chargeItemUncertain,
      if (chargeItem != null) 'chargeItemPaper': chargeItem,
      'itemPrice': receivable,
      'totalPrice': received,
      'receivableBlank': !hasReceivable,
      'receivedBlank': !hasReceived,
      'processingFee': 0,
      if (row.extraId != null) 'extraId': row.extraId,
      'quantity': 1,
      'paymentMethod': payment,
      if (paymentRaw != null && payment == null) 'paymentRaw': paymentRaw,
      'chargeDate': date == null ? null : _dateText(date),
      'baseAction': base.name,
      'baseReason': baseReason,
      'waitingPatient': patientBlocked,
    },
    groupKey: groupKey,
    blockReason: baseReason,
  );
  refreshDraftItem(item);
  return item;
}

List<Map<String, Object?>> orphanLinesOf(DraftItem item) {
  final raw = item.fields['orphanLines'];
  if (raw is! List) return const [];
  return [
    for (final entry in raw)
      if (entry is Map) entry.map((k, v) => MapEntry(k.toString(), v)),
  ];
}

Map<String, String> _orphanChoices(DraftItem item) {
  final raw = _resolution(item)['orphan'];
  if (raw is! Map) return {};
  return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
}

/// 孤立的收费项目行：挂到上一行生成的收费上，由用户选“并入上一条”或“忽略”；
/// 上一行没有收费、或它是范围内第一行时，单独列一条（只能忽略或用“补充”修改）。
void _attachOrphanChargeLines(
  List<DraftItem> items,
  List<OrphanChargeLine> orphans,
) {
  for (final orphan in orphans) {
    final row = orphan.row;
    final ref = paperRowRef(row);
    final line = <String, Object?>{
      'ref': ref,
      'row': row.rowIndex,
      'text': mergeChargeItemLines(row.chargeItem),
    };
    final previous = orphan.previous;
    DraftItem? host;
    DraftItem? patient;
    if (previous != null) {
      final prevRef = paperRowRef(previous);
      host =
          items
              .where(
                (item) =>
                    item.kind == 'charge' &&
                    sourceRowRefs(item.source).contains(prevRef),
              )
              .firstOrNull;
      patient =
          items
              .where(
                (item) =>
                    item.kind == 'patient' &&
                    sourceRowRefs(item.source).contains(prevRef),
              )
              .firstOrNull;
    }
    if (host != null) {
      host.fields['orphanLines'] = [
        ...orphanLinesOf(host),
        {...line, 'canMerge': true},
      ];
      refreshDraftItem(host);
      continue;
    }
    final item = DraftItem(
      id: 'orphan-$ref',
      label: '第 ${row.rowIndex} 行收费项目',
      kind: 'orphan',
      action: DraftAction.incomplete,
      source: '${row.imageId} 第 ${row.rowIndex} 行',
      fields: {
        'orphanLines': [
          {...line, 'canMerge': false},
        ],
        'baseAction': DraftAction.incomplete.name,
        'baseReason': '只有收费项目，没有可并入的上一条收费',
      },
      groupKey: patient?.groupKey,
    );
    refreshDraftItem(item);
    items.add(item);
  }
}

DraftItem? buildAppointmentItem({
  required PaperRow row,
  required int number,
  required String groupKey,
  required int? patientId,
  required List<ExistingAppointment> existing,
  required bool patientBlocked,
}) {
  final hasDate = blankToNull(row.appointmentDate) != null;
  final hasItem = blankToNull(row.appointmentItem) != null;
  if (!hasDate && !hasItem) return null;
  final date = parseDateOnly(row.appointmentDate);
  final treatment = blankToNull(row.appointmentItem) ?? '';
  final item = DraftItem(
    id: 'appointment-$number',
    label: '预约 $number',
    kind: 'appointment',
    action: DraftAction.create,
    source: '${row.imageId} 第 ${row.rowIndex} 行',
    fields: {
      'patientId': patientId,
      'date': date == null ? null : _dateText(date),
      'paperDate': row.appointmentDate,
      'dateNeedsConfirm':
          date != null && appointmentDateBeforeVisit(date, row.visitDate),
      'time': row.appointmentTime ?? appointmentDefaultTime,
      if (row.appointmentTime != null) 'timeManual': true,
      'item': treatment,
      if (row.extraId != null) 'extraId': row.extraId,
      'tooth':
          row.tooth == null
              ? null
              : {
                'topLeft': row.tooth!.topLeft,
                'topRight': row.tooth!.topRight,
                'bottomLeft': row.tooth!.bottomLeft,
                'bottomRight': row.tooth!.bottomRight,
              },
      // 牙位来自哪一行：同一行的就诊日期和就诊项目（只用于显示“沿用…的牙位”）。
      'toothSourceDate': _toothSourceDate(row.visitDate),
      'toothSourceItem': blankToNull(row.visitItem),
      'waitingPatient': patientBlocked,
    },
    groupKey: groupKey,
  );
  _setAppointmentBase(item, existing);
  refreshDraftItem(item);
  return item;
}

String? _toothSourceDate(String? raw) {
  final date = parseDateOnly(raw);
  return date == null ? blankToNull(raw) : _dateText(date);
}

/// 十字牙位的文字说明，如“左下6”“左上21、右下6”；没有牙位返回 null。
String? toothCrossText(Object? tooth) {
  if (tooth is! Map) return null;
  const names = {
    'topLeft': '左上',
    'topRight': '右上',
    'bottomLeft': '左下',
    'bottomRight': '右下',
  };
  final parts = [
    for (final e in names.entries)
      if ((tooth[e.key]?.toString() ?? '').trim().isNotEmpty)
        '${e.value}${tooth[e.key].toString().trim()}',
  ];
  return parts.isEmpty ? null : parts.join('、');
}

/// 草稿“预约”行内的牙位标签，如“牙位 左下6（沿用 10-20 种植咨询）”；没有牙位返回 null（界面显示“牙位未填”）。
String? appointmentToothLine(DraftItem item) {
  final teeth = toothCrossText(item.fields['tooth']);
  if (teeth == null) return null;
  final rawDate = blankToNull(item.fields['toothSourceDate']?.toString());
  final appointmentYear = parseDateOnly(item.fields['date']?.toString())?.year;
  final sourceDate = parseDateOnly(rawDate);
  final dateText =
      sourceDate == null
          ? rawDate
          : sourceDate.year == (appointmentYear ?? DateTime.now().year)
          ? _dateText(sourceDate).substring(5)
          : _dateText(sourceDate);
  final source = [
    if (dateText != null) dateText,
    if (blankToNull(item.fields['toothSourceItem']?.toString()) case final it?)
      it,
  ].join(' ');
  return source.isEmpty ? '牙位 $teeth' : '牙位 $teeth（沿用 $source）';
}

void _setAppointmentBase(DraftItem item, List<ExistingAppointment> existing) {
  final date = parseDateOnly(item.fields['date']?.toString());
  final patientId = item.fields['patientId'];
  final (hour, minute) = draftAppointmentTime(item);
  final duplicate =
      date != null &&
      patientId is int &&
      existing.any((other) {
        return other.patientId == patientId &&
            _sameDay(other.when, date) &&
            other.when.hour == hour &&
            other.when.minute == minute &&
            appointmentContentKey(other.treatmentText) ==
                draftAppointmentContentKey(item);
      });
  item.fields['baseAction'] =
      duplicate ? DraftAction.exists.name : DraftAction.create.name;
  item.fields['baseReason'] =
      duplicate
          ? '疑似已录入'
          : item.fields['timeManual'] == true
          ? null
          : '未写具体时间，使用 $appointmentDefaultTime';
}

/// 预约时间 HH:mm（0–23 时、0–59 分）；无效返回 null。
(int, int)? parseAppointmentTime(String? text) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text?.trim() ?? '');
  if (match == null) return null;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return null;
  return (hour, minute);
}

/// 预约草稿项的时间：人工填写的优先，否则 09:10。
(int, int) draftAppointmentTime(DraftItem item) =>
    parseAppointmentTime(item.fields['time']?.toString()) ??
    (appointmentDefaultHour, appointmentDefaultMinute);

/// 需要用户在确认页逐项处理的问题（未处理完不能提交）。
List<String> pendingChecks(DraftItem item) {
  if (item.skipped) return const [];
  final resolution = _resolution(item);
  final checks = <String>[];
  for (final strike in strikeRowsOf(item)) {
    checks.add('strikeRow:${strike['ref']}');
  }
  final unattributed = unattributedRowOf(item);
  if (unattributed != null) {
    checks.add('unattributed:${unattributed['ref']}');
  }
  final orphanChoices = _orphanChoices(item);
  for (final line in orphanLinesOf(item)) {
    if (!orphanChoices.containsKey(line['ref'])) {
      checks.add('orphanLine:${line['ref']}');
    }
  }
  checks.addAll(_purchaseChecks(item));
  switch (item.kind) {
    case 'charge':
      if (item.fields['chargeItemUncertain'] == true &&
          !resolution.containsKey('chargeItem')) {
        checks.add('chargeItem');
      }
      if (item.fields['paymentMethod'] == null &&
          !resolution.containsKey('payment')) {
        checks.add('payment');
      }
    case 'appointment':
      if (item.fields['appointmentBook'] == true &&
          blankToNull(item.fields['item']?.toString()) == null) {
        checks.add('appointmentItem');
      }
      if (item.fields['appointmentItemUncertain'] == true) {
        checks.add('appointmentItem');
      }
      if (item.fields['appointmentToothUncertain'] == true) {
        checks.add('appointmentTeeth');
      }
      if (parseDateOnly(item.fields['date']?.toString()) == null ||
          (item.fields['dateNeedsConfirm'] == true &&
              resolution['date'] == null)) {
        checks.add('appointmentDate');
      }
    case 'tooth':
      final overflow = item.fields['overflow'];
      if (overflow is List && overflow.isNotEmpty) {
        final choices = resolution['overflow'];
        final done =
            choices is Map &&
            [
              for (var i = 0; i < overflow.length; i++) choices['$i'],
            ].every((value) => value == 'skip');
        if (!done) checks.add('toothOverflow');
      }
  }
  return checks;
}

/// 无法归属到上一位患者的续行（只有牙位／就诊项目）。
Map<String, Object?>? unattributedRowOf(DraftItem item) {
  final raw = item.fields['unattributed'];
  if (raw is! Map) return null;
  return raw.map((key, value) => MapEntry(key.toString(), value));
}

String checkMessage(DraftItem item, String check) {
  if (check == 'appointmentItem') return '请编辑并填写预约项目';
  if (check == 'appointmentTeeth') return '请编辑并核对预约牙位／划线内容';
  if (check.startsWith('unattributed:')) {
    final row = unattributedRowOf(item);
    final text = blankToNull(row?['text']?.toString());
    return row?['canMerge'] == true
        ? '第${row?['row'] ?? '?'}行无法归属${text == null ? '' : '（$text）'}：并入上一位 / 忽略'
        : '第${row?['row'] ?? '?'}行无法归属${text == null ? '' : '（$text）'}，前面没有可并入的患者：请忽略';
  }
  if (check.startsWith('strikeRow:')) {
    final ref = check.substring('strikeRow:'.length);
    final strike =
        strikeRowsOf(item).where((entry) => entry['ref'] == ref).firstOrNull;
    final row = strike?['row'] ?? '?';
    final note = blankToNull(strike?['note']?.toString());
    return '第$row行有划线，拿不准是整行作废还是改写${note == null ? '' : '（$note）'}：请选择保留这一行或忽略';
  }
  if (check.startsWith('sheetFix:') || check.startsWith('lineFix:')) {
    return _purchaseCheckMessage(item, check);
  }
  if (check.startsWith('orphanLine:')) {
    final ref = check.substring('orphanLine:'.length);
    final line =
        orphanLinesOf(item).where((entry) => entry['ref'] == ref).firstOrNull;
    final row = line?['row'] ?? '?';
    final text = line?['text'] ?? '';
    return line?['canMerge'] == true
        ? '第$row行只有收费项目「$text」，是否为上一行换行？'
        : '第$row行只有收费项目「$text」，前面没有可并入的收费：请忽略，或用“补充”说明怎么改';
  }
  switch (check) {
    case 'chargeItem':
      final name = item.fields['chargeItemPaper'] ?? '未识别';
      return '收费项目看不清或换行合并拿不准（识别为“$name”）：请确认或修改';
    case 'payment':
      final raw = item.fields['paymentRaw'];
      return raw == null
          ? '支付方式没写或看不清：请选择支付宝／微信／现金，或确认留空'
          : '支付方式“$raw”不是支付宝／微信／现金：请选择或确认留空';
    case 'appointmentDate':
      if (item.fields['dateNeedsConfirm'] == true &&
          parseDateOnly(item.fields['date']?.toString()) != null) {
        return '预约日期“${item.fields['paperDate'] ?? item.fields['date']}”早于就诊日期：请确认或改正日期';
      }
      final paper = blankToNull(item.fields['paperDate']?.toString());
      if (paper != null) {
        return '预约日期“$paper”无法确定（如 2026,111 可能是 1月11日 或 11月1日）：请选择日期';
      }
      return '有预约项目但没有预约日期：请补充日期';
    case 'toothOverflow':
      return '当天已有 3 个十字，原记录不能替换：请将放不下的新行设为不录入';
    case 'patientConflict':
      final labels = _conflictList(item).map((c) => c['label']).join('、');
      return '$labels与库里不一致：请逐项选择保留库里的还是纸上的';
    default:
      return check;
  }
}

Map<String, Object?> _resolution(DraftItem item) {
  final raw = item.fields['resolution'];
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return {};
}

/// 根据结构规则（baseAction）、等待患者和用户处理结果重新计算状态。
void refreshDraftItem(DraftItem item) {
  if (item.skipped || item.action == DraftAction.skip) return;
  final base = item.fields['baseAction'];
  if (base is! String) return;
  final resolution = _resolution(item);
  if (item.kind == 'charge' && resolution.containsKey('payment')) {
    final chosen = resolution['payment']?.toString() ?? '';
    item.fields['paymentMethod'] =
        paymentMethodChoices.contains(chosen) ? chosen : null;
    item.fields['paymentConfirmedEmpty'] = chosen.isEmpty;
  }
  if (item.kind == 'charge' && resolution['chargeItem'] is String) {
    item.fields['itemName'] = resolution['chargeItem'];
    item.fields['itemSource'] = '收费项目（已确认）';
  } else if (item.kind == 'charge' && item.fields['itemNameBase'] is String) {
    // 并入孤立行：按纸面原样接在本行收费项目后面（换行合并规则同 mergeChargeItemLines）。
    final choices = _orphanChoices(item);
    final merged = [
      for (final line in orphanLinesOf(item))
        if (choices[line['ref']] == 'merge' && line['canMerge'] == true) line,
    ];
    if (merged.isEmpty) {
      item.fields['itemName'] = item.fields['itemNameBase'];
      item.fields['itemSource'] = item.fields['itemSourceBase'];
    } else {
      item.fields['itemName'] = mergeChargeItemLines(
        [
          item.fields['chargeItemPaper']?.toString() ?? '',
          for (final line in merged) line['text']?.toString() ?? '',
        ].join('\n'),
      );
      item.fields['itemSource'] =
          '收费项目（已并入第 ${merged.map((line) => line['row']).join('、')} 行）';
    }
  }
  if (item.kind == 'orphan') {
    final lines = orphanLinesOf(item);
    final choices = _orphanChoices(item);
    if (lines.isNotEmpty &&
        lines.every((line) => choices[line['ref']] == 'ignore')) {
      item.action = DraftAction.skip;
      item.skipped = true;
      item.blockReason = '已忽略只有收费项目的行';
      return;
    }
  }
  if (item.kind == 'appointment' && resolution['date'] != null) {
    final date = parseDateOnly(resolution['date']?.toString());
    if (date != null) item.fields['date'] = _dateText(date);
  }
  if (item.kind == 'tooth') {
    final overflow = item.fields['overflow'];
    final baseJson = item.fields['baseJson'];
    final choices = resolution['overflow'];
    if (overflow is List && baseJson is String && choices is Map) {
      final crosses = [for (final raw in overflow) toothCrossFromJson(raw)];
      final map = choices.map((key, value) => MapEntry(key.toString(), value));
      item.fields['dentalJson'] = applyDentalOverflow(
        baseJson: baseJson,
        overflow: crosses,
        choices: map,
      );
      final positions = item.fields['positions'];
      final allSkipped = [
        for (var i = 0; i < crosses.length; i++) map['$i'],
      ].every((value) => value == 'skip');
      if (allSkipped && (positions is! List || positions.isEmpty)) {
        item.action = DraftAction.skip;
        item.skipped = true;
        item.blockReason = '新行已选择不录入';
        return;
      }
    }
  }
  final checks = pendingChecks(item);
  if (item.fields['waitingPatient'] == true) {
    item.action = DraftAction.incomplete;
    item.blockReason = '等待患者关联';
    return;
  }
  if (checks.isNotEmpty) {
    item.action = DraftAction.incomplete;
    item.blockReason = checkMessage(item, checks.first);
    return;
  }
  item.action = DraftAction.values.firstWhere(
    (value) => value.name == base,
    orElse: () => DraftAction.incomplete,
  );
  item.blockReason = item.fields['baseReason']?.toString();
  if (item.kind == 'patient' && item.action == DraftAction.update) {
    final keepAll = _conflictList(
      item,
    ).every((c) => keepsDbValue(item, c['key'].toString()));
    final fillsLeft = _fillList(item).any((key) => !keepsDbValue(item, key));
    if (keepAll && !fillsLeft) {
      item.action = DraftAction.exists;
      item.blockReason = '冲突字段均保留库里原值，不更新患者资料';
    }
  }
  if (item.kind == 'charge' &&
      item.action == DraftAction.create &&
      item.fields['paymentConfirmedEmpty'] == true) {
    item.blockReason = '已确认支付方式留空';
  }
  final records = item.fields['financialRecordChoices'];
  if (item.kind == 'charge' &&
      item.action == DraftAction.create &&
      records is List &&
      records.length > 1 &&
      item.fields['financialRecordId'] is! int) {
    item.action = DraftAction.choose;
    item.blockReason = '有多张财务主记录，请选择要追加的记录';
  }
}

/// 用户在确认页处理一项（选支付方式、补预约日期、替换十字）。
bool resolveDraftItem(
  EntryDraft draft,
  String itemId,
  Map<String, Object?> patch, {
  List<ExistingAppointment> existingAppointments = const [],
}) {
  DraftItem? item;
  for (final candidate in draft.items) {
    if (candidate.id == itemId) item = candidate;
  }
  if (item == null || item.skipped) return false;
  final resolution = _resolution(item);
  if (patch.containsKey('payment')) {
    final value = patch['payment']?.toString() ?? '';
    if (value.isNotEmpty && !paymentMethodChoices.contains(value)) return false;
    resolution['payment'] = value;
  }
  if (patch.containsKey('chargeItem')) {
    if (item.kind != 'charge') return false;
    final value = mergeChargeItemLines(patch['chargeItem']?.toString());
    if (value == null) return false;
    resolution['chargeItem'] = value;
  }
  if (patch['orphan'] is Map) {
    final lines = {
      for (final line in orphanLinesOf(item)) line['ref'].toString(): line,
    };
    final next = Map<String, Object?>.of(_orphanChoices(item));
    for (final entry in (patch['orphan'] as Map).entries) {
      final line = lines[entry.key.toString()];
      final value = entry.value?.toString();
      if (line == null) return false;
      if (value == 'merge' && line['canMerge'] != true) return false;
      if (value != 'merge' && value != 'ignore') return false;
      next[entry.key.toString()] = value;
    }
    resolution['orphan'] = next;
  }
  if (patch.containsKey('date')) {
    final date = parseDateOnly(patch['date']?.toString());
    if (date == null) return false;
    resolution['date'] = _dateText(date);
  }
  if (patch['fields'] is Map) {
    final current = resolution['fields'];
    final next = <String, Object?>{
      if (current is Map)
        ...current.map((key, value) => MapEntry(key.toString(), value)),
    };
    for (final entry in (patch['fields'] as Map).entries) {
      final value = entry.value?.toString();
      if (value != 'db' && value != 'paper') return false;
      next[entry.key.toString()] = value;
    }
    resolution['fields'] = next;
  }
  if (patch['overflow'] is Map) {
    final current = resolution['overflow'];
    resolution['overflow'] = {
      if (current is Map)
        ...current.map((key, value) => MapEntry(key.toString(), value)),
      ...(patch['overflow'] as Map).map(
        (key, value) => MapEntry(key.toString(), value),
      ),
    };
  }
  item.fields['resolution'] = resolution;
  if (item.kind == 'appointment' && resolution['date'] != null) {
    item.fields['date'] = resolution['date'];
    _setAppointmentBase(item, existingAppointments);
  }
  refreshDraftItem(item);
  draft.version += 1;
  draft.displayed = true;
  return true;
}

/// 重建草稿时沿用上一版用户已做的处理。
void carryResolution(DraftItem from, DraftItem to) {
  if (from.kind != to.kind) return;
  if (from.fields['duplicateApproval'] is String) {
    to.fields['duplicateApproval'] = from.fields['duplicateApproval'];
  }
  if (from.fields['forced'] == true && to.action == DraftAction.exists) {
    _forceCreate(to);
  }
  final typeOverride = from.fields['typeOverride'];
  if (to.kind == 'material' &&
      typeOverride is String &&
      materialTypes.contains(typeOverride)) {
    to.fields['type'] = typeOverride;
    to.fields['typeOverride'] = typeOverride;
  }
  final record = from.fields['financialRecordId'];
  final choices = to.fields['financialRecordChoices'];
  if (to.kind == 'charge' &&
      record is int &&
      choices is List &&
      choices.contains(record)) {
    to.fields['financialRecordId'] = record;
    refreshDraftItem(to);
  }
  final resolution = from.fields['resolution'];
  if (resolution is! Map) return;
  if (to.kind == 'patient') {
    // 新旧选择按字段沿用：该字段的库里值和纸上值都没变才沿用，否则重新询问。
    to.fields['resolution'] = _carryPatientChoices(from, to, resolution);
    refreshDraftItem(to);
    return;
  }
  if (to.kind == 'tooth' &&
      jsonEncode(from.fields['overflow']) !=
          jsonEncode(to.fields['overflow'])) {
    return;
  }
  var carried = resolution;
  // 识别出的收费项目变了，之前确认的文字不再沿用，重新让用户确认。
  if (to.kind == 'charge' &&
      resolution.containsKey('chargeItem') &&
      from.fields['chargeItemPaper'] != to.fields['chargeItemPaper']) {
    carried = Map.of(resolution)..remove('chargeItem');
  }
  // 孤立收费项目行的选择：按行标识沿用；文字变了或不能再并入，就重新询问。
  if (carried['orphan'] is Map) {
    final before = {
      for (final line in orphanLinesOf(from)) line['ref'].toString(): line,
    };
    final after = {
      for (final line in orphanLinesOf(to)) line['ref'].toString(): line,
    };
    final kept = <String, Object?>{};
    (carried['orphan'] as Map).forEach((key, value) {
      final ref = key.toString();
      final now = after[ref];
      if (now == null || before[ref]?['text'] != now['text']) return;
      if (value == 'merge' && now['canMerge'] != true) return;
      kept[ref] = value;
    });
    carried = Map.of(carried)..['orphan'] = kept;
  }
  to.fields['resolution'] = carried;
  if (to.kind == 'appointment' && carried['date'] != null) {
    to.fields['date'] = carried['date'];
  }
  refreshDraftItem(to);
}

List<List<PaperRow>> _patientGroups(List<PaperRow> rows) {
  final groups = <List<PaperRow>>[];
  for (final row in rows) {
    if (row.continuesPrevious &&
        groups.isNotEmpty &&
        !_textConflict(groups.last.first.phone, row.phone) &&
        !_textConflict(groups.last.first.address, row.address) &&
        (blankToNull(row.name) == null || row.name == groups.last.first.name)) {
      groups.last.add(row);
      continue;
    }
    final same =
        groups.where((group) {
          final head = group.first;
          return head.name == row.name &&
              parseDateOnly(head.visitDate) != null &&
              _sameDay(
                parseDateOnly(head.visitDate)!,
                parseDateOnly(row.visitDate)!,
              ) &&
              !_textConflict(head.phone, row.phone) &&
              !_textConflict(head.address, row.address);
        }).toList();
    if (same.length == 1) {
      same.single.add(row);
    } else {
      groups.add([row]);
    }
  }
  return groups;
}

CommandOutcome applyDraftCommand(EntryDraft draft, String raw) {
  final text = raw.trim();
  final confirm = _containsConfirm(text);
  final partial = _confirmationText(text) == '只提交可录入项';
  final changed = _applyKnownEdit(draft, text);
  if (changed) {
    draft.version += 1;
    draft.displayed = false;
    return CommandOutcome(
      draft: draft,
      changed: true,
      asksSubmit: false,
      partialOnly: false,
      message: confirm ? '已按这句话改到新版本。请再确认这一版，上一版不能提交。' : '已更新草稿，请核对新版本。',
    );
  }
  if (confirm) {
    return CommandOutcome(
      draft: draft,
      changed: false,
      asksSubmit: true,
      partialOnly: partial,
      message: '',
    );
  }
  if (partial) {
    return CommandOutcome(
      draft: draft,
      changed: false,
      asksSubmit: true,
      partialOnly: true,
      message: '',
    );
  }
  return CommandOutcome(
    draft: draft,
    changed: false,
    asksSubmit: false,
    partialOnly: false,
    message: '',
  );
}

bool _containsConfirm(String text) {
  return confirmPhrases.contains(_confirmationText(text));
}

String _confirmationText(String text) =>
    text.trim().replaceAll(RegExp(r'[。！!，,；;\s]+$'), '');

bool _applyKnownEdit(EntryDraft draft, String text) {
  final skip = RegExp(r'(患者|收费|预约|采购|材料)\s*(\d+)\s*不录入').firstMatch(text);
  if (skip != null) {
    final item = draft.byLabel('${skip.group(1)} ${skip.group(2)}');
    if (item == null) return false;
    item.skipped = true;
    item.action = DraftAction.skip;
    _skipDependents(draft, item);
    return true;
  }
  final money = RegExp(
    r'收费\s*(\d+)\s*(实收|应收).*?([0-9]+(?:\.[0-9]+)?)',
  ).firstMatch(text);
  if (money != null) {
    final item = draft.byLabel('收费 ${money.group(1)}');
    final amount = double.tryParse(money.group(3)!);
    if (item == null || amount == null) return false;
    final field = money.group(2) == '实收' ? 'totalPrice' : 'itemPrice';
    item.fields[field] = amount;
    item.fields[field == 'totalPrice' ? 'receivedBlank' : 'receivableBlank'] =
        false;
    if (item.fields['baseAction'] == DraftAction.incomplete.name) {
      item.fields['baseAction'] = DraftAction.create.name;
      item.fields['baseReason'] = null;
      refreshDraftItem(item);
      return true;
    }
    if (item.action == DraftAction.incomplete &&
        item.fields['itemPrice'] is num &&
        item.fields['totalPrice'] is num &&
        blankToNull(item.fields['itemName']?.toString()) != null) {
      item.action = DraftAction.create;
      item.blockReason = null;
    }
    if (item.fields['quantity'] is num && item.fields['unitPrice'] is num) {
      item.fields['totalPrice'] =
          (item.fields['quantity'] as num) * (item.fields['unitPrice'] as num);
    }
    return true;
  }
  final phone = RegExp(r'第\s*(\d+)\s*条电话.*?((1[3-9]\d{9}))').firstMatch(text);
  if (phone != null) {
    final item = draft.byLabel('患者 ${phone.group(1)}');
    if (item == null) return false;
    item.fields['phone'] = phone.group(2);
    return true;
  }
  final quantity = RegExp(
    r'采购\s*(\d+)\s*数量.*?([0-9]+(?:\.[0-9]+)?)',
  ).firstMatch(text);
  if (quantity != null) {
    final item = draft.byLabel('采购 ${quantity.group(1)}');
    if (item == null) return false;
    final raw = quantity.group(2)!;
    if (raw.contains('.')) {
      item.action = DraftAction.incomplete;
      item.blockReason = '数量不是整数，待确认';
      item.fields['quantity'] = raw;
      return true;
    }
    final count = int.parse(raw);
    item.fields['quantity'] = count;
    final price = item.fields['unitPrice'];
    if (price is num) item.fields['totalPrice'] = count * price;
    if (item.blockReason == '数量不是整数，待确认' || item.blockReason == '数量或单价待补充') {
      item.action = DraftAction.create;
      item.blockReason = null;
    }
    return true;
  }
  final type = RegExp(r'材料\s*(\d+)\s*分类.*?(.+)$').firstMatch(text);
  if (type != null) {
    final item = draft.byLabel('材料 ${type.group(1)}');
    final value = type.group(2)!.trim();
    if (item == null) return false;
    if (!materialTypes.contains(value)) {
      item.blockReason = '分类必须是现有分类';
      return true;
    }
    item.fields['type'] = value;
    item.fields['typeOverride'] = value;
    return true;
  }
  final force = RegExp(r'(收费|预约)\s*(\d+)\s*仍要新增').firstMatch(text);
  if (force != null) {
    final item = draft.byLabel('${force.group(1)} ${force.group(2)}');
    if (item == null || item.action != DraftAction.exists) return false;
    _forceCreate(item);
    return true;
  }
  return false;
}

/// “仍要新增”：记下标记，重建草稿时按稳定标识沿用。
void _forceCreate(DraftItem item) {
  item.fields['forced'] = true;
  item.action = DraftAction.create;
  item.blockReason = null;
  if (item.fields.containsKey('baseAction')) {
    item.fields['baseAction'] = DraftAction.create.name;
    item.fields['baseReason'] = null;
    refreshDraftItem(item);
  }
}

/// 纸面行的稳定标识：来源图片 id + 行号。
String paperRowRef(PaperRow row) => '${row.imageId}#${row.rowIndex}';

final _sourceRefPattern = RegExp(r'([^\s、]+) 第 (\d+) 行');

/// 从 DraftItem.source（“img 第 3 行、img 第 4 行”）解析行标识，保持原顺序。
List<String> sourceRowRefs(String source) => [
  for (final m in _sourceRefPattern.allMatches(source))
    '${m.group(1)}#${m.group(2)}',
];

/// 患者分组的稳定标识：姓名 + 来源行（与“患者 N”编号无关）。
String patientIdentityKey(String? name, Iterable<String> refs) {
  final sorted = refs.toSet().toList()..sort();
  return 'patient|${blankToNull(name) ?? ''}|${sorted.join(',')}';
}

/// 把用户选过的患者分配给本版各分组：先按姓名+来源行精确匹配；
/// 行有增减时按同名且来源行有交集匹配，只有唯一对应才沿用，
/// 一个旧选择对应到多个新分组（或反之）视为有歧义，重新询问。
List<(String, int)?> assignPatientSelections(
  Map<String, int> selections,
  List<(String?, List<String>)> groups,
) {
  final result = List<(String, int)?>.filled(groups.length, null);
  final loose = <int, List<String>>{};
  final exactUsed = <String>{};
  for (var i = 0; i < groups.length; i++) {
    final key = patientIdentityKey(groups[i].$1, groups[i].$2);
    final exact = selections[key];
    if (exact != null) {
      result[i] = (key, exact);
      exactUsed.add(key);
      continue;
    }
    final wanted = blankToNull(groups[i].$1) ?? '';
    final mine = groups[i].$2.toSet();
    loose[i] = [
      for (final entry in selections.keys)
        if (_selectionOverlaps(entry, wanted, mine)) entry,
    ];
  }
  final claims = <String, int>{};
  for (final keys in loose.values) {
    for (final key in keys) {
      claims[key] = (claims[key] ?? 0) + 1;
    }
  }
  loose.forEach((i, keys) {
    final open = keys.where((key) => !exactUsed.contains(key)).toList();
    if (open.length == 1 && claims[open.single] == 1) {
      result[i] = (open.single, selections[open.single]!);
    }
  });
  return result;
}

bool _selectionOverlaps(String key, String name, Set<String> refs) {
  final parts = key.split('|');
  if (parts.length != 3 || parts[0] != 'patient' || parts[1] != name) {
    return false;
  }
  return parts[2].split(',').any(refs.contains);
}

void _skipDependents(EntryDraft draft, DraftItem item) {
  if (item.kind != 'patient') return;
  for (final other in draft.items) {
    if (other.groupKey == item.groupKey && other.id != item.id) {
      other.skipped = true;
      other.action = DraftAction.skip;
      other.blockReason = '随患者跳过';
    }
  }
}

SubmitPlan planSubmit(
  EntryDraft draft, {
  required int shownVersion,
  required bool displayed,
  required bool partial,
}) {
  if (shownVersion != draft.version || !displayed) {
    return SubmitPlan(
      allowed: false,
      ready: const [],
      held: draft.items,
      reason: '当前展示的不是最新草稿，不能提交旧版本',
    );
  }
  final held = <DraftItem>[];
  final ready = <DraftItem>[];
  final blockedGroups = <String>{};
  for (final item in draft.items) {
    if (item.skipped || item.action == DraftAction.skip) {
      held.add(item);
      if (item.kind == 'patient' && item.groupKey != null) {
        blockedGroups.add(item.groupKey!);
      }
      continue;
    }
    if (item.blocksSubmit) {
      held.add(item);
      if (item.groupKey != null &&
          (item.kind == 'patient' ||
              item.action == DraftAction.choose ||
              draft.mode == AiSessionMode.purchase)) {
        blockedGroups.add(item.groupKey!);
      }
      continue;
    }
    ready.add(item);
  }
  final executable = <DraftItem>[];
  for (final item in ready) {
    final group = item.groupKey;
    final dependsOnBlockedPatient =
        group != null &&
        blockedGroups.contains(group) &&
        (draft.mode == AiSessionMode.purchase ||
            item.kind != 'patient' && draft.mode == AiSessionMode.patient);
    if (dependsOnBlockedPatient) {
      held.add(item);
      continue;
    }
    if (item.kind == 'purchase') {
      final material = draft.byLabel('${item.linkId}');
      if (material != null && (material.skipped || material.blocksSubmit)) {
        held.add(item);
        continue;
      }
    }
    executable.add(item);
  }
  if (!partial && held.any((item) => item.blocksSubmit)) {
    return SubmitPlan(
      allowed: false,
      ready: const [],
      held: held,
      reason: '还有待选择或待补充的项目。可以只提交可录入项。',
    );
  }
  if (executable.isEmpty) {
    return const SubmitPlan(
      allowed: false,
      ready: [],
      held: [],
      reason: '没有可提交的项目',
    );
  }
  return SubmitPlan(allowed: true, ready: executable, held: held);
}

List<ChargeHit> latestSameDayCharges(List<ChargeHit> hits, double amount) {
  final matched = hits.where((hit) => sameMoney(hit.amount, amount)).toList();
  if (matched.isEmpty) return const [];
  DateTime? latest;
  for (final hit in matched) {
    final day = DateTime(
      hit.chargeDate.year,
      hit.chargeDate.month,
      hit.chargeDate.day,
    );
    if (latest == null || day.isAfter(latest)) latest = day;
  }
  final day = latest!;
  final same = matched.where((hit) => _sameDay(hit.chargeDate, day)).toList();
  same.sort((a, b) => a.patientName.compareTo(b.patientName));
  return same;
}

String _dateText(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

VisitScope parseVisitInstruction(String raw, {required DateTime today}) {
  final anchor = DateTime(today.year, today.month, today.day);
  final text = raw.trim();
  if (RegExp(
    r'(全部|所有)的?(日期|数据|记录|行|内容)|全部录入|都录入|(整|本|这一|此|该)页(的?内容)?|整张(表|纸|页)?|整表|全部内容|全部日期',
  ).hasMatch(text)) {
    return VisitScope(anchorDate: anchor, allDates: true);
  }
  DateTime? start;
  DateTime? end;
  final range = RegExp(
    r'(\d{4})[年/-](\d{1,2})[月/-](\d{1,2})日?\s*(?:至|到|-)\s*(\d{4})[年/-](\d{1,2})[月/-](\d{1,2})',
  ).firstMatch(text);
  if (range != null) {
    start = _partsDate(range, 1);
    end = _partsDate(range, 4);
  } else {
    final one = RegExp(r'(\d{4})[年/-](\d{1,2})[月/-](\d{1,2})').firstMatch(text);
    if (one != null) start = _partsDate(one, 1);
  }
  return VisitScope(
    anchorDate: anchor,
    explicitStart: start,
    explicitEnd: end ?? start,
  );
}

DateTime? _partsDate(RegExpMatch match, int startGroup) {
  final year = int.tryParse(match.group(startGroup) ?? '');
  final month = int.tryParse(match.group(startGroup + 1) ?? '');
  final day = int.tryParse(match.group(startGroup + 2) ?? '');
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return DateTime(year, month, day);
}

String? visitStartName(String raw) {
  final row = _visitStartRowPattern.firstMatch(raw);
  if (row != null) {
    return blankToNull(row.group(2)?.replaceFirst(RegExp(r'开始$'), ''));
  }
  return RegExp(
    r'从\s*([^\s，。；]+?)\s*(?:开始)?往下',
  ).firstMatch(raw.trim())?.group(1);
}

final _visitStartRowPattern = RegExp(
  r'(?:从\s*)?第\s*([0-9零〇一二两三四五六七八九十百]+)\s*行\s*(?:的?\s*([^\s，。；]+?)\s*)?(?:开始\s*)?(?:往下|以下|起|开始)',
);

/// 表头不计数，纸面空行和作废行占行号；支持常见中文行号。
int? visitStartRow(String raw) {
  final match = _visitStartRowPattern.firstMatch(raw);
  final value = match?.group(1);
  if (value == null) return null;
  final number = int.tryParse(value);
  if (number != null) return number;
  const digits = {
    '零': 0,
    '〇': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };
  if (digits.containsKey(value)) return digits[value];
  if (RegExp(r'^[一二两三四五六七八九]?十[一二三四五六七八九]?$').hasMatch(value)) {
    final parts = value.split('十');
    return (parts.first.isEmpty ? 1 : digits[parts.first]!) * 10 +
        (parts.last.isEmpty ? 0 : digits[parts.last]!);
  }
  return 0; // 不可识别的行号保留为无效起点，不能扩大为整页。
}

void assignFinancialMasters(
  EntryDraft draft,
  Map<int, List<int>> recordsByPatient,
) {
  for (final item in draft.items) {
    if (item.kind != 'charge' || item.action == DraftAction.skip) continue;
    final patientId = item.fields['patientId'];
    if (patientId is! int) continue;
    final chosen = item.fields['financialRecordId'];
    if (chosen is int) continue;
    final ids = recordsByPatient[patientId] ?? const <int>[];
    if (ids.length == 1) {
      item.fields['financialRecordId'] = ids.single;
      continue;
    }
    if (ids.length > 1) {
      item.fields['financialRecordChoices'] = ids;
      if (item.action == DraftAction.create) {
        item.action = DraftAction.choose;
        item.blockReason = '有多张财务主记录，请选择要追加的记录';
      }
    }
  }
}

bool chooseFinancialRecord(EntryDraft draft, String label, int recordId) {
  final item = draft.byLabel(label);
  if (item == null || item.kind != 'charge') return false;
  final choices = item.fields['financialRecordChoices'];
  if (choices is! List || !choices.contains(recordId)) return false;
  item.fields['financialRecordId'] = recordId;
  if (item.fields.containsKey('baseAction')) {
    refreshDraftItem(item);
  } else {
    item.action = DraftAction.create;
    item.blockReason = null;
  }
  draft.version += 1;
  draft.displayed = false;
  return true;
}

String describeSyncResult({
  required String? status,
  required bool offline,
  required String? receiptOutcome,
  required int localApplied,
}) {
  if (receiptOutcome == 'committed') return '主库已确认';
  if (status == 'sending' || status == 'prepared') return '结果待核实';
  if (status == 'pending' && localApplied == 1) {
    return '本地已保存／待同步';
  }
  if (status == 'acknowledged' && receiptOutcome == 'committed') {
    return '主库已确认';
  }
  if (status == 'rejected' && localApplied == 0 && receiptOutcome == null) {
    return '写入失败';
  }
  return '结果待核实';
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    if (!iterator.moveNext()) return null;
    return iterator.current;
  }
}

const _writtenStates = {'已关联', '主库已确认', '本地已保存／待同步'};

/// 结果页按成功回执统计；提交后的防重复锁定不影响已完成数量。
int writtenCount(EntryDraft? draft, List<String> results, String kind) {
  if (draft == null) return 0;
  final done = <String>{};
  for (final line in results) {
    final colon = line.indexOf('：');
    if (colon <= 0) continue;
    final rest = line.substring(colon + 1);
    final stop = rest.indexOf('。');
    final state = stop < 0 ? rest : rest.substring(0, stop);
    if (!_writtenStates.contains(state)) continue;
    done.addAll(line.substring(0, colon).split('、'));
  }
  return draft.items.where((item) {
    return item.kind == kind && done.contains(item.label);
  }).length;
}
