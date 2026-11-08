import '../ai_rules.dart';
import 'appointment_book.dart';

class RecognitionDocument {
  const RecognitionDocument({
    required this.rows,
    this.purchaseDate,
    this.supplier,
    this.sheets = const [],
  });

  final List<PaperRow> rows;

  /// 采购单：每张图片一张单头。
  final List<PurchaseSheet> sheets;
  final String? purchaseDate;
  final String? supplier;
}

class RecognitionParseException implements Exception {
  RecognitionParseException(this.message);

  final String message;

  @override
  String toString() => message;
}

RecognitionDocument parseRecognition(
  Map<String, Object?> json, {
  bool appointmentBook = false,
  bool patientFinanceBook = false,
}) {
  if (json.containsKey('sql') || json.containsKey('statement')) {
    throw RecognitionParseException('识别结果包含不允许的指令，已丢弃。');
  }
  final rawRows = json['rows'];
  if (rawRows is! List) {
    throw RecognitionParseException('识别结果缺少记录列表，没有写入。');
  }
  final rows = <PaperRow>[];
  final seenRows = <String>{};
  for (final raw in rawRows) {
    if (raw is! Map) {
      throw RecognitionParseException('有一行识别结果不是记录，没有写入。');
    }
    final row = raw.map((key, value) => MapEntry(key.toString(), value));
    final imageId = row['imageId'];
    final rowIndex = row['rowIndex'];
    if (imageId is! String || imageId.trim().isEmpty || rowIndex is! int) {
      throw RecognitionParseException('有一行缺少图片或行号，没有写入。');
    }
    if (!seenRows.add('$imageId#$rowIndex')) {
      throw RecognitionParseException('同一图片行号出现多次，无法确认字段归属，请重新识别或核对原图。');
    }
    rows.add(
      PaperRow(
        imageId: imageId,
        rowIndex: rowIndex,
        rawText: _text(row['rawText']) ?? '',
        name: _text(row['name']),
        recordNumber: appointmentBook ? _text(row['recordNumber']) : null,
        gender: _text(row['gender']),
        ageText: _age(_text(row['ageText'])),
        address: _text(row['address']),
        phone: _text(row['phone']),
        visitDate: _text(
          row[appointmentBook ? 'appointmentDate' : 'visitDate'],
        ),
        chargeDate: _text(row['chargeDate']),
        tooth: _tooth(row['tooth']),
        visitItem: _text(row['visitItem']),
        receivableText: _text(row['receivableText']),
        receivedText: _text(row['receivedText']),
        chargeItem: _text(row['chargeItem']),
        paymentMethod: _text(row['paymentMethod']),
        appointmentDate:
            patientFinanceBook ? null : _text(row['appointmentDate']),
        appointmentItem:
            patientFinanceBook ? null : _text(row['appointmentItem']),
        materialName: _text(row['materialName']),
        specification: _text(row['specification']),
        quantityText: _text(row['quantityText']),
        unit: _text(row['unit']),
        unitPriceText: _text(row['unitPriceText']),
        continuesPrevious: row['continuesPrevious'] == true,
        uncertainFields: _strings(row['uncertainFields']),
        voided: row['voided'] == true,
        strikeUncertain: row['strikeUncertain'] == true,
        strikeNote: _text(row['strikeNote']),
        materialType: _text(row['materialType']),
      ),
    );
  }
  return RecognitionDocument(
    rows:
        appointmentBook
            ? rows
                .where((row) => row.voided || appointmentRowHasContent(row))
                .toList()
            : rows,
    purchaseDate: _text(json['purchaseDate']),
    supplier: _text(json['supplier']),
    sheets: [
      for (final raw
          in json['sheets'] is List ? json['sheets'] as List : const [])
        if (PurchaseSheet.fromJson(raw) != null) PurchaseSheet.fromJson(raw)!,
    ],
  );
}

/// “7岁”“7 岁”规整成“7”；不是这种写法原样保留（由后续校验提示）。
String? _age(String? raw) {
  final age = parsePaperAge(raw);
  return age == null ? raw : '$age';
}

QuerySpec? querySpecFromModel(Map<String, Object?> json) {
  const allowed = {
    'kind',
    'subject',
    'message',
    'amount',
    'patientName',
    'materialName',
    'start',
    'end',
    'latestDayTies',
    'orderBy',
    'direction',
    'limit',
    'offset',
    'view',
    'phone',
    'recordNumber',
    'status',
    'supplier',
    'lowStock',
    'highestOnly',
  };
  if (json.keys.any((key) => !allowed.contains(key))) return null;
  final kind = json['kind'];
  final subject = json['subject'];
  if (kind == 'clarify') {
    return QuerySpec(
      kind: QueryKind.clarify,
      subject: 'none',
      message: _optionalText(json['message']) ?? '请把问题说得更具体。',
    );
  }
  if (kind != 'query' || subject is! String) return null;
  if (subject != 'patient' &&
      subject != 'charge' &&
      subject != 'appointment' &&
      subject != 'purchase' &&
      subject != 'material') {
    return null;
  }
  final amount = json['amount'];
  if (amount != null && (amount is! num || !amount.isFinite || amount < 0)) {
    return null;
  }
  for (final key in [
    'message',
    'patientName',
    'materialName',
    'start',
    'end',
    'orderBy',
    'view',
    'phone',
    'recordNumber',
    'status',
    'supplier',
  ]) {
    if (json[key] != null && json[key] is! String) return null;
  }
  DateTime? queryDate(Object? raw) {
    if (raw is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
      return null;
    }
    final parsed = parseDateOnly(raw);
    if (parsed == null) return null;
    final parts = raw.split('-').map(int.parse).toList();
    return parsed.year == parts[0] &&
            parsed.month == parts[1] &&
            parsed.day == parts[2]
        ? parsed
        : null;
  }

  final start = queryDate(json['start']);
  final end = queryDate(json['end']);
  if (json['start'] != null && start == null ||
      json['end'] != null && end == null ||
      start != null && end != null && start.isAfter(end)) {
    return null;
  }
  final order = json['orderBy'];
  if (order != null && !(querySortFields[subject]?.contains(order) ?? false)) {
    return null;
  }
  final direction = json['direction'] ?? 'desc';
  final limit = json['limit'] ?? maxQueryRows;
  final offset = json['offset'] ?? 0;
  if (!['asc', 'desc'].contains(direction) ||
      limit is! int ||
      limit < 1 ||
      limit > maxQueryRows ||
      offset is! int ||
      offset < 0 ||
      offset > maxQueryOffset ||
      json['latestDayTies'] != null && json['latestDayTies'] is! bool ||
      json['lowStock'] != null && json['lowStock'] is! bool ||
      json['highestOnly'] != null && json['highestOnly'] is! bool) {
    return null;
  }
  if (subject != 'charge' && amount != null ||
      (subject == 'purchase' || subject == 'material') &&
          json['patientName'] != null ||
      subject != 'material' && json['materialName'] != null ||
      subject != 'charge' && json['latestDayTies'] == true) {
    return null;
  }
  final spec = QuerySpec(
    kind: QueryKind.query,
    subject: subject,
    message: _optionalText(json['message']),
    amount: amount is num ? amount.toDouble() : null,
    patientName: _optionalText(json['patientName']),
    materialName: _optionalText(json['materialName']),
    start: start,
    end: end,
    latestDayTies: json['latestDayTies'] == true,
    orderBy: order as String?,
    direction: direction as String,
    limit: limit,
    offset: offset,
    view: json['view'] as String? ?? 'records',
    phone: _optionalText(json['phone']),
    recordNumber: _optionalText(json['recordNumber']),
    status: _optionalText(json['status']),
    supplier: _optionalText(json['supplier']),
    lowStock: json['lowStock'] == true,
    highestOnly: json['highestOnly'] == true,
  );
  return spec.valid ? spec : null;
}

String? _optionalText(Object? value) {
  if (value == null) return null;
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String? _text(Object? value) {
  if (value == null) return null;
  if (value is! String) {
    throw RecognitionParseException('识别字段类型不对，没有写入。');
  }
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<String> _strings(Object? value) {
  if (value == null) return const [];
  if (value is! List) {
    throw RecognitionParseException('不确定字段格式不对，没有写入。');
  }
  return [
    for (final item in value)
      if (item is String)
        item
      else
        throw RecognitionParseException('不确定字段格式不对，没有写入。'),
  ];
}

ToothCross? _tooth(Object? value) {
  if (value == null) return null;
  if (value is! Map) {
    throw RecognitionParseException('牙位格式不对，没有写入。');
  }
  String side(String key) {
    final raw = value[key];
    if (raw == null) return '';
    if (raw is! String) {
      throw RecognitionParseException('牙位格式不对，没有写入。');
    }
    return compactToothQuadrant(raw);
  }

  final uncertain = value['uncertain'];
  if (uncertain is! bool) {
    throw RecognitionParseException('牙位格式不对，没有写入。');
  }
  final noteRaw = value['note'];
  if (noteRaw != null && noteRaw is! String) {
    throw RecognitionParseException('牙位格式不对，没有写入。');
  }
  return ToothCross(
    topLeft: side('topLeft'),
    topRight: side('topRight'),
    bottomLeft: side('bottomLeft'),
    bottomRight: side('bottomRight'),
    note: noteRaw is String ? noteRaw : '',
    uncertain: uncertain,
  );
}
