import '../ai_rules.dart';

/// 用户这句话里明确给出的识别范围；没说就返回 null（沿用当前范围，首次识别默认今天）。
VisitScope? explicitVisitScope(String raw, {required DateTime today}) {
  final anchor = DateTime(today.year, today.month, today.day);
  final text = raw.trim();
  if (RegExp(
    r'(全部|所有)的?(日期|数据|记录|行|内容)|全部录入|都录入|(整|本|这一|此|该)页(的?内容)?|整张(表|纸|页)?|整表|全部内容',
  ).hasMatch(text)) {
    return VisitScope(anchorDate: anchor, allDates: true);
  }
  final full = parseVisitInstruction(text, today: anchor);
  if (full.explicitStart != null) return full;
  final cn = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]').firstMatch(text);
  if (cn != null) {
    final date = _valid(
      anchor.year,
      int.parse(cn.group(1)!),
      int.parse(cn.group(2)!),
    );
    if (date != null) {
      return VisitScope(
        anchorDate: anchor,
        explicitStart: date,
        explicitEnd: date,
      );
    }
  }
  if (RegExp(r'日期|识别|录入|处理|只要|只录').hasMatch(text)) {
    final short = RegExp(
      r'(?<![\d.])(\d{1,2})[./](\d{1,2})(?![\d.])',
    ).firstMatch(text);
    if (short != null) {
      final date = _valid(
        anchor.year,
        int.parse(short.group(1)!),
        int.parse(short.group(2)!),
      );
      if (date != null) {
        return VisitScope(
          anchorDate: anchor,
          explicitStart: date,
          explicitEnd: date,
        );
      }
    }
  }
  if (RegExp(r'只.{0,4}(今天|今日)|(今天|今日)的').hasMatch(text)) {
    return VisitScope(anchorDate: anchor);
  }
  if (RegExp(r'昨天').hasMatch(text) &&
      RegExp(r'识别|录入|处理|记录|数据').hasMatch(text)) {
    final date = anchor.subtract(const Duration(days: 1));
    return VisitScope(
      anchorDate: anchor,
      explicitStart: date,
      explicitEnd: date,
    );
  }
  return null;
}

DateTime? _valid(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 把纸面手写日期（10.20、10/20、10月20日、2026.10.20）统一成 YYYY-MM-DD；缺年份按 [year] 补。
String? normalizePaperDate(String? raw, {required int year}) {
  final text = blankToNull(raw);
  if (text == null) return null;
  final date = parseDateOnly(text, defaultYear: year);
  return date == null ? text : _iso(date);
}

PaperRow normalizeRowDates(PaperRow row, {required int year}) => rebuildRow(
  row,
  visitDate: normalizePaperDate(row.visitDate, year: year),
  appointmentDate: normalizePaperDate(row.appointmentDate, year: year),
);

PaperRow rebuildRow(
  PaperRow row, {
  String? imageId,
  String? visitDate,
  String? appointmentDate,
  String? phone,
  String? receivableText,
  String? receivedText,
  String? quantityText,
  List<String>? uncertainFields,
}) => PaperRow(
  imageId: imageId ?? row.imageId,
  rowIndex: row.rowIndex,
  rawText: row.rawText,
  name: row.name,
  gender: row.gender,
  ageText: row.ageText,
  address: row.address,
  phone: phone ?? row.phone,
  visitDate: visitDate ?? row.visitDate,
  chargeDate: row.chargeDate,
  tooth: row.tooth,
  visitItem: row.visitItem,
  receivableText: receivableText ?? row.receivableText,
  receivedText: receivedText ?? row.receivedText,
  chargeItem: row.chargeItem,
  paymentMethod: row.paymentMethod,
  appointmentDate: appointmentDate ?? row.appointmentDate,
  appointmentItem: row.appointmentItem,
  materialName: row.materialName,
  specification: row.specification,
  quantityText: quantityText ?? row.quantityText,
  unit: row.unit,
  unitPriceText: row.unitPriceText,
  continuesPrevious: row.continuesPrevious,
  uncertainFields: uncertainFields ?? row.uncertainFields,
  voided: row.voided,
  strikeUncertain: row.strikeUncertain,
  strikeNote: row.strikeNote,
  materialType: row.materialType,
  appointmentTime: row.appointmentTime,
  extraId: row.extraId,
  recordNumber: row.recordNumber,
);

/// 发给模型修订用的完整行（与识别 schema 同名字段），便于精确只改一处。
Map<String, Object?> paperRowJson(PaperRow row) => {
  'recordNumber': row.recordNumber,
  'imageId': row.imageId,
  'rowIndex': row.rowIndex,
  'rawText': row.rawText,
  'name': row.name,
  'gender': row.gender,
  'ageText': row.ageText,
  'address': row.address,
  'phone': row.phone,
  'visitDate': row.visitDate,
  if (row.chargeDate != null) 'chargeDate': row.chargeDate,
  'tooth':
      row.tooth == null ? null : paperToothJson(row.tooth!, forModel: true),
  'visitItem': row.visitItem,
  'receivableText': row.receivableText,
  'receivedText': row.receivedText,
  'chargeItem': row.chargeItem,
  'paymentMethod': row.paymentMethod,
  'appointmentDate': row.appointmentDate,
  'appointmentItem': row.appointmentItem,
  'materialName': row.materialName,
  'specification': row.specification,
  'quantityText': row.quantityText,
  'unit': row.unit,
  'unitPriceText': row.unitPriceText,
  'continuesPrevious': row.continuesPrevious,
  'uncertainFields': row.uncertainFields,
  'voided': row.voided,
  'strikeUncertain': row.strikeUncertain,
  'strikeNote': row.strikeNote,
  'materialType': row.materialType,
};

/// 文字修订后合并：模型漏掉的旧行原样保留，避免一句修改把其他行弄丢。
List<PaperRow> mergeRevisedRows(
  List<PaperRow> previous,
  List<PaperRow> revised,
) {
  String key(PaperRow row) => '${row.imageId}#${row.rowIndex}';
  final byKey = {for (final row in revised) key(row): row};
  final merged = <PaperRow>[
    for (final row in previous) byKey.remove(key(row)) ?? row,
  ];
  merged.addAll(byKey.values);
  return merged;
}

const _fieldNames = {
  'name': '姓名',
  'gender': '性别',
  'age': '年龄',
  'ageText': '年龄',
  'phone': '电话',
  'address': '地址',
  'visitDate': '就诊日期',
  'firstVisitDate': '初诊日期',
  'itemName': '收费项目',
  'itemPrice': '应收',
  'totalPrice': '实收',
  'paymentMethod': '支付方式',
  'chargeDate': '收费日期',
  'date': '预约日期',
  'appointmentDate': '预约日期',
  'project': '预约项目',
  'appointmentItem': '预约项目',
  'toothPosition': '牙位',
  'tooth': '牙位',
  'visitItem': '就诊项目',
  'note': '备注',
};

String _show(Object? value) {
  if (value == null) return '空';
  final text = value.toString().trim();
  return text.isEmpty ? '空' : text;
}

/// 新旧两版草稿的简短差异，例如“收费 2 支付方式：空 → 现金”。没有变化返回 null。
String? describeDraftChanges(
  EntryDraft? before,
  EntryDraft after, {
  int max = 6,
}) {
  if (before == null) return null;
  final changes = <String>[];
  for (final item in after.items) {
    final old = before.byLabel(item.label);
    if (old == null) {
      changes.add('新增 ${item.label}');
      continue;
    }
    if (item.kind == 'patient' && old.kind == 'patient') {
      for (final key in patientChoiceFields.keys) {
        final a = patientFieldStatus(old, key);
        final b = patientFieldStatus(item, key);
        if (a != b && a != 'same' && b != 'same') {
          changes.add(
            '${item.label} ${patientChoiceFields[key]}：'
            '${patientFieldStatusText[a]} → ${patientFieldStatusText[b]}',
          );
        }
      }
    }
    for (final entry in item.fields.entries) {
      final name = _fieldNames[entry.key];
      if (name == null) continue;
      final a = old.fields[entry.key];
      final b = entry.value;
      if (_show(a) != _show(b)) {
        changes.add('${item.label} $name：${_show(a)} → ${_show(b)}');
      }
    }
  }
  for (final item in before.items) {
    if (after.byLabel(item.label) == null) changes.add('移除 ${item.label}');
  }
  if (changes.isEmpty) return null;
  final shown = changes.take(max).join('；');
  return changes.length > max ? '$shown；等 ${changes.length} 处' : shown;
}

/// 会话跨过午夜但还没识别过：把“今天”刷新成当前日期；不需要变化返回 null。
DateTime? refreshedAnchorDate(DateTime anchor, DateTime now) {
  final day = DateTime(now.year, now.month, now.day);
  final old = DateTime(anchor.year, anchor.month, anchor.day);
  return day == old ? null : day;
}

String _amountText(num value) =>
    value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();

/// 固定句式修改（“收费 2 实收 300”“第 1 条电话…”“采购 1 数量 5”）直接写回识别行，
/// 之后发给模型的就是改过的行；不再在每次重建后重放旧指令，最新一句话说了算。
List<PaperRow> bakeDraftEdits(
  List<PaperRow> rows,
  Iterable<DraftItem> changed,
) {
  final out = List<PaperRow>.of(rows);
  int indexOf(String ref) => out.indexWhere((row) => paperRowRef(row) == ref);
  for (final item in changed) {
    // 编辑表单添加的条目不对应识别行，由 bakeExtraEdits 写回人工编辑。
    if (item.fields['extraId'] != null) continue;
    final refs = sourceRowRefs(item.source);
    if (refs.isEmpty) continue;
    final index = indexOf(refs.first);
    if (index < 0) continue;
    final row = out[index];
    final fields = item.fields;
    switch (item.kind) {
      case 'charge':
        final receivable = fields['itemPrice'];
        final received = fields['totalPrice'];
        final setReceivable =
            fields['receivableBlank'] != true && receivable is num;
        final setReceived = fields['receivedBlank'] != true && received is num;
        final newReceivable =
            setReceivable ? _amountText(receivable) : row.receivableText;
        final newReceived =
            setReceived ? _amountText(received) : row.receivedText;
        if (newReceivable == row.receivableText &&
            newReceived == row.receivedText) {
          continue;
        }
        final drop = <String>{
          if (newReceivable != row.receivableText) ...[
            'receivable',
            'receivableText',
          ],
          if (newReceived != row.receivedText) ...['received', 'receivedText'],
        };
        out[index] = rebuildRow(
          row,
          receivableText: newReceivable,
          receivedText: newReceived,
          uncertainFields: [
            for (final name in row.uncertainFields)
              if (!drop.contains(name)) name,
          ],
        );
      case 'patient':
        final phone = fields['phone'];
        if (phone is String && phone != row.phone) {
          out[index] = rebuildRow(
            row,
            phone: phone,
            uncertainFields: [
              for (final name in row.uncertainFields)
                if (name != 'phone') name,
            ],
          );
        }
      case 'purchase':
        final quantity = fields['quantity'];
        if (quantity == null) continue;
        final text = quantity is num ? _amountText(quantity) : '$quantity';
        if (text != row.quantityText) {
          out[index] = rebuildRow(row, quantityText: text);
        }
    }
  }
  return out;
}

class _ItemIdentity {
  _ItemIdentity(this.kind, this.name, this.date, this.refs);
  final String kind;
  final String name;
  final String date;
  final Set<String> refs;
  String get key => '$kind|$name|$date|${(refs.toList()..sort()).join(',')}';
}

_ItemIdentity _identityOf(EntryDraft draft, DraftItem item) {
  String? name;
  switch (item.kind) {
    case 'patient':
      name = item.fields['name']?.toString();
    case 'material':
      name = item.fields['rawName']?.toString();
    case 'purchase':
      name = item.fields['name']?.toString();
    default:
      for (final other in draft.items) {
        if (other.kind == 'patient' && other.groupKey == item.groupKey) {
          name = other.fields['name']?.toString();
          break;
        }
      }
  }
  final date = switch (item.kind) {
    'tooth' => item.fields['date']?.toString(),
    'charge' => item.fields['chargeDate']?.toString(),
    _ => null,
  };
  final extra = item.fields['extraId'];
  return _ItemIdentity(
    item.kind,
    blankToNull(name) ?? '',
    // 同一纸面行的附加条目按附加标识区分，避免与原条目混淆。
    extra == null ? date ?? '' : '${date ?? ''}|extra:$extra',
    sourceRowRefs(item.source).toSet(),
  );
}

/// 新版草稿每一项对应的旧版条目（按 种类+姓名+日期+来源图片/行 的稳定标识，而不是“患者 N”编号）。
/// 精确标识相同优先；否则同名同日且来源行有交集、且一一对应才算同一条。
/// 找不到（目标已不存在）或有歧义的条目不沿用旧处理，重新询问。
Map<DraftItem, DraftItem> matchPreviousItems(
  EntryDraft previous,
  EntryDraft next,
) {
  final old = [
    for (final item in previous.items) (item, _identityOf(previous, item)),
  ];
  final picked = <DraftItem, DraftItem>{};
  final claims = <DraftItem, int>{};
  for (final item in next.items) {
    final id = _identityOf(next, item);
    final same = old.where(
      (entry) =>
          entry.$2.kind == id.kind &&
          entry.$2.name == id.name &&
          entry.$2.date == id.date,
    );
    final exact = same.where((entry) => entry.$2.key == id.key).toList();
    DraftItem? hit;
    if (exact.length == 1) {
      hit = exact.single.$1;
    } else if (exact.isEmpty && id.refs.isNotEmpty) {
      final loose =
          same.where((entry) => entry.$2.refs.any(id.refs.contains)).toList();
      if (loose.length == 1) hit = loose.single.$1;
    }
    if (hit == null) continue;
    picked[item] = hit;
    claims[hit] = (claims[hit] ?? 0) + 1;
  }
  picked.removeWhere((_, hit) => (claims[hit] ?? 0) > 1);
  return picked;
}
