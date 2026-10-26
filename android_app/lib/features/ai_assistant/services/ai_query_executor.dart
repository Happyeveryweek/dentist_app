import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../ai_rules.dart';
import '../../financial/helpers/financial_payment_method_helper.dart';

class QueryDetailSection {
  const QueryDetailSection({required this.title, required this.fields});
  final String title;
  final List<List<String>> fields;

  Map<String, Object?> toJson() => {'title': title, 'fields': fields};

  static QueryDetailSection? fromJson(Object? raw) {
    if (raw is! Map || raw['title'] is! String || raw['fields'] is! List) {
      return null;
    }
    return QueryDetailSection(
      title: raw['title'] as String,
      fields: [
        for (final row in raw['fields'] as List)
          if (row is List &&
              row.length == 2 &&
              row[0] is String &&
              row[1] is String)
            [row[0] as String, row[1] as String],
      ],
    );
  }
}

class ClinicActor {
  const ClinicActor({required this.userId, required this.role, this.doctor});

  final int userId;
  final String role;
  final String? doctor;

  bool get canAccessData =>
      role == 'admin' ||
      (role == 'doctor' && (doctor?.trim().isNotEmpty ?? false));

  String? get doctorFilter => role == 'admin' ? null : doctor?.trim();
}

class QueryOutcome {
  const QueryOutcome({
    required this.failed,
    required this.message,
    this.lines = const [],
    this.replicaNote,
    this.conditions,
    this.sql = const [],
    this.elapsedMs,
    this.records = const [],
    this.hasMore = false,
  });

  final bool failed;
  final String message;
  final List<String> lines;
  final String? replicaNote;
  final String? conditions;

  /// 实际执行的 SQL 及参数（调试用）。
  final List<String> sql;
  final int? elapsedMs;

  /// 结构化结果，供界面按卡片渲染。
  final List<QueryRecord> records;
  final bool hasMore;
}

/// 一条查询结果（卡片）。kind: patient / charge / appointment / purchase。
class QueryRecord {
  const QueryRecord({
    required this.kind,
    required this.title,
    this.patientId,
    this.subtitle,
    this.badge,
    this.amount,
    this.fields = const [],
    this.footnote,
    this.dentalJson,
    this.detailSections = const [],
  });

  /// 有牙位时的十字图（dental_condition 结构），列表里直接画出来。
  final String? dentalJson;
  final String kind;
  final int? patientId;
  final String title;
  final String? subtitle;
  final String? badge;
  final String? amount;
  final List<List<String>> fields;
  final String? footnote;
  final List<QueryDetailSection> detailSections;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'patientId': patientId,
    'title': title,
    'subtitle': subtitle,
    'badge': badge,
    'amount': amount,
    'fields': fields,
    'footnote': footnote,
    if (dentalJson != null) 'dentalJson': dentalJson,
    if (detailSections.isNotEmpty)
      'detailSections': [
        for (final section in detailSections) section.toJson(),
      ],
  };

  static QueryRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['title'];
    if (title is! String) return null;
    final fields = raw['fields'];
    return QueryRecord(
      kind: raw['kind']?.toString() ?? 'patient',
      patientId: raw['patientId'] is int ? raw['patientId'] as int : null,
      title: title,
      subtitle: raw['subtitle']?.toString(),
      badge: raw['badge']?.toString(),
      amount: raw['amount']?.toString(),
      fields: [
        if (fields is List)
          for (final f in fields)
            if (f is List && f.length == 2) [f[0].toString(), f[1].toString()],
      ],
      footnote: raw['footnote']?.toString(),
      dentalJson: raw['dentalJson']?.toString(),
      detailSections: [
        if (raw['detailSections'] is List)
          for (final section in raw['detailSections'] as List)
            if (QueryDetailSection.fromJson(section) case final parsed?) parsed,
      ],
    );
  }
}

List<QueryRecord>? _recordSink;

String _text(Object? value, [String fallback = '未填写']) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

List<String>? _sqlTrace;

Future<List<Map<String, Object?>>> _raw(
  Database database,
  String sql,
  List<Object?> args,
) async {
  final watch = Stopwatch()..start();
  final rows = await database.rawQuery(sql, args);
  _sqlTrace?.add(
    '${sql.trim().replaceAll(RegExp(r'\s+'), ' ')}\n参数: ${jsonEncode(args)} → ${rows.length} 行，${watch.elapsedMilliseconds}ms',
  );
  return rows;
}

Future<QueryOutcome> executeQuery({
  required Database database,
  required QuerySpec spec,
  required ClinicActor actor,
  required bool offline,
}) async {
  if (spec.kind == QueryKind.clarify || spec.kind == QueryKind.writeRefused) {
    return QueryOutcome(failed: false, message: spec.message ?? '');
  }
  if (spec.kind != QueryKind.query) {
    return QueryOutcome(failed: false, message: spec.message ?? '这句话还不能查询。');
  }
  if (!actor.canAccessData) {
    return const QueryOutcome(failed: true, message: '当前账号没有这项查询权限。这不是空结果。');
  }
  final trace = <String>[];
  _sqlTrace = trace;
  final records = <QueryRecord>[];
  _recordSink = records;
  final watch = Stopwatch()..start();
  try {
    final sortFields = querySortFields[spec.subject];
    final start = spec.start;
    final end = spec.end;
    final amount = spec.amount;
    if (!spec.valid ||
        spec.limit < 1 ||
        spec.limit > maxQueryRows ||
        spec.offset < 0 ||
        spec.offset > maxQueryOffset ||
        !['asc', 'desc'].contains(spec.direction) ||
        sortFields == null ||
        spec.orderBy != null && !sortFields.contains(spec.orderBy) ||
        amount != null &&
            (spec.subject != 'charge' || !amount.isFinite || amount < 0) ||
        (spec.subject == 'purchase' || spec.subject == 'material') &&
            spec.patientName != null ||
        spec.subject != 'material' && spec.materialName != null ||
        spec.latestDayTies && spec.subject != 'charge' ||
        start != null && end != null && start.isAfter(end)) {
      return const QueryOutcome(failed: true, message: '查询条件不合法，没有执行查询。');
    }
    final found = await _lines(database, spec, actor.doctorFilter);
    final rowLimit = spec.highestOnly ? maxQueryRows : spec.limit;
    final hasMore = found.length > rowLimit;
    final lines = found.take(rowLimit).toList();
    if (records.length > rowLimit) {
      records.removeRange(rowLimit, records.length);
    }
    final note = await _replicaNote(database, offline);
    const names = {
      'patient': '患者',
      'charge': '收费',
      'appointment': '预约',
      'purchase': '采购',
      'material': '材料',
    };
    const sortNames = {
      'name': '姓名',
      'created_at': '建档时间',
      'updated_at': '修改时间',
      'first_visit_date': '首次就诊日期',
      'charge_date': '收费日期',
      'total_price': '实收金额',
      'appointment_date': '预约日期',
      'purchase_date': '采购日期',
      'material_name': '材料名称',
      'stock_quantity': '库存数量',
      'total_amount': '采购总额',
    };
    final conditions =
        '查询条件：${names[spec.subject]}${spec.patientName == null ? '' : '，姓名 ${spec.patientName}'}'
        '${spec.materialName == null ? '' : '，材料 ${spec.materialName}'}'
        '${spec.amount == null ? '' : '，实收 ${spec.amount} 元'}'
        '${spec.phone == null ? '' : '，电话 ${spec.phone}'}'
        '${spec.recordNumber == null ? '' : '，病历号 ${spec.recordNumber}'}'
        '${spec.status == null ? '' : '，状态 ${spec.status}'}'
        '${spec.supplier == null ? '' : '，供应商 ${spec.supplier}'}'
        '${spec.lowStock ? '，库存低于库存下限' : ''}'
        '${spec.view == 'debt' ? '，累计欠费截至 ${_day(end ?? DateTime.now())}，应收减实收，仅正数${spec.highestOnly ? '，最高金额并列' : ''}' : ''}'
        '${spec.view == 'summary' ? '，汇总全部符合条件的数据' : ''}'
        '${start == null ? '' : '，从 ${_day(start)}'}'
        '${end == null ? '' : '，至 ${_day(end)}'}'
        '${spec.orderBy == null ? '' : '，按${sortNames[spec.orderBy]}${spec.direction == 'desc' ? '从新／大到旧／小' : '从旧／小到新／大'}'}'
        '${spec.view == 'summary' ? '' : '，本次展示 ${lines.length} 条（起始第 ${spec.offset + 1} 条）'}。';
    if (lines.isEmpty) {
      return QueryOutcome(
        failed: false,
        message: '确无结果。',
        replicaNote: note,
        conditions: conditions,
        sql: trace,
        elapsedMs: watch.elapsedMilliseconds,
      );
    }
    return QueryOutcome(
      failed: false,
      message:
          hasMore ? '本次展示 ${lines.length} 条，仍有更多结果，可缩小查询范围或继续查看。' : '查询完成。',
      hasMore: hasMore,
      lines: lines,
      records: records,
      replicaNote: note,
      conditions: conditions,
      sql: trace,
      elapsedMs: watch.elapsedMilliseconds,
    );
  } catch (error) {
    return QueryOutcome(
      failed: true,
      message: '查询失败（${error.runtimeType}：$error），不能把这次失败当成没有记录。',
      sql: trace,
      elapsedMs: watch.elapsedMilliseconds,
    );
  } finally {
    _sqlTrace = null;
    _recordSink = null;
  }
}

void _dates(
  List<String> where,
  List<Object?> args,
  QuerySpec spec,
  String column,
) {
  final start = spec.start;
  final end = spec.end;
  if (start != null) {
    where.add('$column >= ?');
    args.add(_day(start));
  }
  if (end != null) {
    where.add('$column < ?');
    args.add(_day(end.add(const Duration(days: 1))));
  }
}

String _order(QuerySpec spec, String fallback, {String prefix = ''}) =>
    '$prefix${spec.orderBy ?? fallback} ${spec.direction}';

Future<List<String>> _lines(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  if (spec.view == 'debt') return _debts(database, spec, doctor);
  if (spec.view == 'summary') return _summary(database, spec, doctor);
  switch (spec.subject) {
    case 'charge':
      return _charges(database, spec, doctor);
    case 'appointment':
      return _appointments(database, spec, doctor);
    case 'purchase':
      return _purchases(database, spec, doctor);
    case 'patient':
      return _patients(database, spec, doctor);
    case 'material':
      return _materials(database, spec);
    default:
      return const [];
  }
}

void _patientFilters(
  List<String> where,
  List<Object?> args,
  QuerySpec spec, {
  String prefix = 'p.',
}) {
  for (final filter in [
    (spec.phone, 'phone'),
    (spec.recordNumber, 'medical_record_number'),
  ]) {
    if (filter.$1 != null) {
      where.add('$prefix${filter.$2} = ?');
      args.add(filter.$1);
    }
  }
}

Future<List<String>> _debts(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  _patientFilters(where, args, spec);
  if (spec.patientName != null) {
    where.add('p.name = ?');
    args.add(spec.patientName);
  }
  if (doctor != null) {
    where.add('p.doctor = ?');
    args.add(doctor);
  }
  _dates(where, args, spec, 'fi.charge_date');
  if (spec.end == null) {
    where.add('fi.charge_date < ?');
    args.add(_day(DateTime.now().add(const Duration(days: 1))));
  }
  final rows = await _raw(
    database,
    '''
WITH debts AS (
 SELECT p.id AS patient_id, p.name, p.medical_record_number,
 ROUND(SUM(fi.item_price), 2) AS receivable, ROUND(SUM(fi.total_price), 2) AS paid,
 ROUND(SUM(fi.item_price) - SUM(fi.total_price), 2) AS debt
 FROM patients p JOIN financial_records fr ON fr.patient_id = p.id
 JOIN financial_items fi ON fi.financial_record_id = fr.id
 WHERE ${where.join(' AND ')} GROUP BY p.id, p.name, p.medical_record_number
 HAVING debt > 0
)
SELECT * FROM debts ${spec.highestOnly ? 'WHERE debt = (SELECT MAX(debt) FROM debts)' : ''}
ORDER BY debt ${spec.direction}, patient_id ASC LIMIT ? OFFSET ?
''',
    [...args, (spec.highestOnly ? maxQueryRows : spec.limit) + 1, spec.offset],
  );
  for (final row in rows) {
    _recordSink?.add(
      QueryRecord(
        kind: 'debt',
        patientId: row['patient_id'] as int,
        title: _text(row['name']),
        subtitle: '病历号 ${_text(row['medical_record_number'])}',
        amount: formatMoney(row['debt']),
        fields: [
          ['累计应收', formatMoney(row['receivable'])],
          ['累计实收', formatMoney(row['paid'])],
        ],
        footnote: spec.highestOnly ? '最高欠费金额相同的患者并列展示。' : '按患者汇总全部相关财务记录。',
      ),
    );
  }
  return [
    for (final row in rows) '${row['name']} · 欠费 ${formatMoney(row['debt'])}',
  ];
}

Future<List<String>> _summary(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  final charge = spec.subject == 'charge';
  _dates(where, args, spec, charge ? 'fi.charge_date' : 'pr.purchase_date');
  if (doctor != null) {
    where.add(charge ? 'p.doctor = ?' : 'pr.doctor = ?');
    args.add(doctor);
  }
  if (charge) {
    _patientFilters(where, args, spec);
    if (spec.patientName != null) {
      where.add('p.name = ?');
      args.add(spec.patientName);
    }
    if (spec.amount != null) {
      where.add('ABS(fi.total_price - ?) < 0.001');
      args.add(spec.amount);
    }
  } else if (spec.supplier != null) {
    where.add('pr.supplier = ?');
    args.add(spec.supplier);
  }
  final rows = await _raw(
    database,
    charge
        ? '''
SELECT COUNT(*) AS count, COALESCE(ROUND(SUM(fi.item_price), 2), 0) AS receivable,
COALESCE(ROUND(SUM(fi.total_price), 2), 0) AS paid,
COALESCE(ROUND(SUM(fi.item_price) - SUM(fi.total_price), 2), 0) AS difference
FROM financial_items fi JOIN financial_records fr ON fr.id = fi.financial_record_id
JOIN patients p ON p.id = fr.patient_id WHERE ${where.join(' AND ')}
'''
        : '''
SELECT COUNT(*) AS count, COALESCE(ROUND(SUM(pr.total_amount), 2), 0) AS amount
FROM purchase_records pr WHERE ${where.join(' AND ')}
''',
    args,
  );
  final row = rows.single;
  final fields =
      charge
          ? <List<String>>[
            ['收费明细', '${row['count']} 条'],
            ['应收', formatMoney(row['receivable'])],
            ['实收', formatMoney(row['paid'])],
            ['区间差额', formatMoney(row['difference'])],
          ]
          : <List<String>>[
            ['采购单', '${row['count']} 张'],
            ['采购总额', formatMoney(row['amount'])],
          ];
  if (spec.offset > 0) return [];
  _recordSink?.add(
    QueryRecord(
      kind: 'summary',
      title: charge ? '收费汇总' : '采购汇总',
      fields: fields,
      footnote: charge ? '区间应收减实收，不等同于患者累计欠费。' : '汇总全部符合条件的采购单。',
    ),
  );
  return [fields.map((field) => '${field[0]}：${field[1]}').join('，')];
}

Future<List<String>> _charges(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  _patientFilters(where, args, spec);
  final amount = spec.amount;
  if (amount != null) {
    where.add('ABS(fi.total_price - ?) < 0.001');
    args.add(amount);
  }
  if (doctor != null) {
    where.add('p.doctor = ?');
    args.add(doctor);
  }
  if (spec.patientName != null) {
    where.add('p.name = ?');
    args.add(spec.patientName);
  }
  _dates(where, args, spec, 'fi.charge_date');
  const from =
      'FROM financial_items fi JOIN financial_records fr ON fi.financial_record_id = fr.id JOIN patients p ON fr.patient_id = p.id';
  if (spec.latestDayTies) {
    final latest = await _raw(
      database,
      'SELECT MAX(substr(fi.charge_date, 1, 10)) AS day $from WHERE ${where.join(' AND ')}',
      args,
    );
    final day = latest.single['day'];
    if (day == null) return [];
    where.add('substr(fi.charge_date, 1, 10) = ?');
    args.add(day);
  }
  final rows = await _raw(
    database,
    '''
SELECT p.id AS patient_id,
       p.name AS patient_name,
       p.medical_record_number AS record_number,
       fi.total_price AS amount,
       fi.charge_date AS charge_date,
       fi.item_name AS item_name,
       fi.*
FROM financial_items fi
JOIN financial_records fr ON fi.financial_record_id = fr.id
JOIN patients p ON fr.patient_id = p.id
WHERE ${where.join(' AND ')}
ORDER BY ${_order(spec, 'charge_date', prefix: 'fi.')}, fi.id ${spec.direction}
LIMIT ? OFFSET ?
''',
    [...args, spec.limit + 1, spec.offset],
  );
  final hits = <ChargeHit>[];
  final byHit = <ChargeHit, Map<String, Object?>>{};
  for (final row in rows) {
    final date = parseDateOnly(row['charge_date']?.toString());
    final money = row['amount'];
    final name = row['patient_name'];
    if (date == null || money is! num || name is! String) {
      throw StateError('收费结果字段无效');
    }
    hits.add(
      ChargeHit(
        patientName: name,
        recordNumber: row['record_number']?.toString() ?? '未填写',
        amount: money.toDouble(),
        chargeDate: date,
        itemName: row['item_name']?.toString() ?? '',
      ),
    );
    byHit[hits.last] = row;
  }
  final selected =
      spec.latestDayTies && amount != null
          ? latestSameDayCharges(hits, amount)
          : hits;
  for (final hit in selected) {
    final row = byHit[hit] ?? const {};
    _recordSink?.add(
      QueryRecord(
        kind: 'charge',
        patientId: row['patient_id'] is int ? row['patient_id'] as int : null,
        title: hit.patientName,
        subtitle: '病历号 ${hit.recordNumber}',
        amount: '¥${_money(hit.amount)}',
        fields: [
          ['项目', _text(hit.itemName)],
          ['收费', _day(hit.chargeDate)],
          if (row['item_price'] is num)
            ['应收', '¥${_money((row['item_price'] as num).toDouble())}'],
          ['实收', formatMoney(row['total_price'])],
          if (formatQueryPaymentMethod(row['payment_method']).isNotEmpty)
            ['支付方式', formatQueryPaymentMethod(row['payment_method'])],
        ],
        footnote: spec.latestDayTies ? '同日未记录收费时刻，无法判断先后。' : null,
      ),
    );
  }
  return [
    for (final hit in selected)
      '${hit.patientName} · 病历号 ${hit.recordNumber} · ${hit.itemName} · 实收 ${hit.amount} · ${hit.chargeDate.year}-${hit.chargeDate.month.toString().padLeft(2, '0')}-${hit.chargeDate.day.toString().padLeft(2, '0')}。同一天没有时分秒，不能判断谁更晚。',
  ];
}

Future<List<String>> _appointments(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  _patientFilters(where, args, spec);
  if (spec.status != null) {
    const aliases = {
      '已预约': ['已预约', 'scheduled'],
      '已完成': ['已完成', 'completed'],
      '已取消': ['已取消', 'cancelled'],
      '未到诊': ['未到诊', 'missed', 'no_show'],
    };
    final values = aliases[spec.status] ?? const <String>[];
    where.add('a.status IN (${List.filled(values.length, '?').join(',')})');
    args.addAll(values);
  }
  _dates(where, args, spec, 'a.appointment_date');
  if (spec.patientName != null) {
    where.add('p.name = ?');
    args.add(spec.patientName);
  }
  if (doctor != null) {
    where.add('p.doctor = ?');
    args.add(doctor);
  }
  final rows = await _raw(
    database,
    '''
SELECT p.id AS patient_id,
       p.name AS patient_name,
       p.medical_record_number AS record_number,
       a.appointment_date AS appointment_date,
       a.treatment_type AS treatment_type,
       a.appointment_time AS appointment_time,
       a.status AS appointment_status,
       p.doctor AS patient_doctor,
       p.*, a.*
FROM appointments a
JOIN patients p ON a.patient_id = p.id
WHERE ${where.join(' AND ')}
ORDER BY ${_order(spec, 'appointment_date', prefix: 'a.')}, a.id ${spec.direction}
LIMIT ? OFFSET ?
''',
    [...args, spec.limit + 1, spec.offset],
  );
  final entries = [
    for (final row in rows)
      formatAppointmentEntry({
        ...row,
        'status': row['appointment_status'],
      }, doctor: row['patient_doctor']?.toString()),
  ];
  for (final (i, row) in rows.indexed) {
    final entry = entries[i];
    _recordSink?.add(
      QueryRecord(
        kind: 'appointment',
        patientId: row['patient_id'] is int ? row['patient_id'] as int : null,
        title: _text(row['patient_name']),
        subtitle: '病历号 ${_text(row['record_number'])}',
        badge: entry.status,
        fields: [
          ['时间', '${entry.date} ${entry.time}'.trim()],
          ['项目', entry.items.isEmpty ? '未填写项目' : entry.items.join('、')],
          if (entry.teeth.isNotEmpty) ['牙位', appointmentTeethText(entry.teeth)],
          ['电话', _text(row['phone'])],
          ['医生', _text(entry.doctor)],
          if (entry.notes != null) ['备注', _text(entry.notes)],
        ],
        dentalJson: entry.dentalJson,
      ),
    );
  }
  return [
    for (final (i, row) in rows.indexed)
      '${row['patient_name']} · 病历号 ${row['record_number'] ?? '未填写'} · '
          '${entries[i].status} · '
          '${'${entries[i].date} ${entries[i].time}'.trim()} · '
          '${entries[i].items.isEmpty ? '未填写项目' : entries[i].items.join('、')}'
          '${entries[i].teeth.isEmpty ? '' : ' · 牙位 ${appointmentTeethText(entries[i].teeth)}'}',
  ];
}

/// 十字牙位的文字说明，如“左上6”“右下21”。
String appointmentTeethText(List<Map<String, String>> teeth) {
  const names = {
    'topLeft': '左上',
    'topRight': '右上',
    'bottomLeft': '左下',
    'bottomRight': '右下',
  };
  return [
    for (final chart in teeth)
      for (final e in names.entries)
        if ((chart[e.key] ?? '').trim().isNotEmpty)
          '${e.value}${chart[e.key]!.trim()}',
  ].join('、');
}

Future<List<String>> _purchases(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  if (spec.supplier != null) {
    where.add('supplier = ?');
    args.add(spec.supplier);
  }
  _dates(where, args, spec, 'purchase_date');
  if (doctor != null) {
    where.add('doctor = ?');
    args.add(doctor);
  }
  final rows = await _raw(
    database,
    '''
SELECT pr.*, (SELECT COUNT(*) FROM purchase_items pi WHERE pi.purchase_record_id = pr.id) AS item_count
FROM purchase_records pr
WHERE ${where.join(' AND ')}
ORDER BY ${_order(spec, 'purchase_date')}, id ${spec.direction}
LIMIT ? OFFSET ?
''',
    [...args, spec.limit + 1, spec.offset],
  );
  for (final row in rows) {
    final total = row['total_amount'];
    final id = row['id'];
    if (id is! int) throw StateError('采购单编号无效');
    final items = await _raw(
      database,
      '''
SELECT pi.*, m.specification AS material_specification
FROM purchase_items pi LEFT JOIN materials m ON m.id = pi.material_id
WHERE pi.purchase_record_id = ? ORDER BY pi.id LIMIT ?
''',
      [id, maxPurchaseDetailRows + 1],
    );
    _recordSink?.add(
      QueryRecord(
        kind: 'purchase',
        title: _text(row['supplier'], '未填写供应商'),
        subtitle: formatChargeDate(row['purchase_date']),
        amount: total is num ? '¥${_money(total.toDouble())}' : null,
        fields: [
          ['明细', '${_text(row['item_count'], '0')} 项'],
          ['采购医生', _text(row['doctor'])],
          if (row['notes'] != null) ['备注', _text(row['notes'])],
        ],
        detailSections: [
          for (final (index, item) in items.take(maxPurchaseDetailRows).indexed)
            QueryDetailSection(
              title: '${index + 1}．${_text(item['material_name'])}',
              fields: [
                [
                  '数量',
                  '${_text(item['quantity'])} ${_text(item['unit'], '')}'
                      .trim(),
                ],
                ['单价', formatMoney(item['unit_price'])],
                ['小计', formatMoney(item['total_price'])],
                if (item['material_specification'] != null)
                  ['当前材料规格', _text(item['material_specification'])],
              ],
            ),
          if (items.isEmpty)
            const QueryDetailSection(
              title: '采购明细',
              fields: [
                ['明细', '没有采购明细'],
              ],
            ),
        ],
        footnote:
            items.length > maxPurchaseDetailRows
                ? '本单明细仅展示前 $maxPurchaseDetailRows 项，请到采购管理查看全部。'
                : null,
      ),
    );
  }
  return [
    for (final row in rows)
      '${formatChargeDate(row['purchase_date'])} · ${_text(row['supplier'], '未填写供应商')} · ${row['item_count']} 项明细 · ${formatMoney(row['total_amount'])}',
  ];
}

Future<List<String>> _materials(Database database, QuerySpec spec) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  if (spec.lowStock) {
    where.add(
      'stock_quantity IS NOT NULL AND min_stock IS NOT NULL AND stock_quantity < min_stock',
    );
  }
  _dates(where, args, spec, 'created_at');
  if (spec.materialName != null) {
    where.add('material_name = ?');
    args.add(spec.materialName);
  }
  final rows = await _raw(
    database,
    '''
SELECT * FROM materials WHERE ${where.join(' AND ')}
ORDER BY ${_order(spec, 'material_name')}, id ${spec.direction} LIMIT ? OFFSET ?
''',
    [...args, spec.limit + 1, spec.offset],
  );
  for (final row in rows) {
    final unit = _text(row['unit'], '');
    _recordSink?.add(
      QueryRecord(
        kind: 'material',
        title: _text(row['material_name']),
        subtitle: _text(row['material_type']),
        fields: [
          ['规格', _text(row['specification'])],
          ['库存', '${_text(row['stock_quantity'])} $unit'.trim()],
          ['参考单价', formatMoney(row['default_price'])],
        ],
        detailSections: [
          QueryDetailSection(
            title: '材料信息',
            fields: [
              ['编码', _text(row['material_code'])],
              ['单位', _text(row['unit'])],
              ['库存下限', '${_text(row['min_stock'])} $unit'.trim()],
              ['供应商', _text(row['supplier'])],
              ['说明', _text(row['description'])],
            ],
          ),
        ],
      ),
    );
  }
  return [
    for (final row in rows)
      '${_text(row['material_name'])} · ${_text(row['material_type'])} · 库存 ${_text(row['stock_quantity'])} ${_text(row['unit'], '')}',
  ];
}

Future<List<String>> _patients(
  Database database,
  QuerySpec spec,
  String? doctor,
) async {
  final where = <String>['1 = 1'];
  final args = <Object?>[];
  _patientFilters(where, args, spec, prefix: '');
  final name = spec.patientName;
  if (name != null) {
    where.add('name = ?');
    args.add(name);
  }
  if (doctor != null) {
    where.add('doctor = ?');
    args.add(doctor);
  }
  _dates(where, args, spec, 'created_at');
  final rows = await _raw(
    database,
    '''
SELECT *
FROM patients
WHERE ${where.join(' AND ')}
ORDER BY ${_order(spec, 'name')}, id ${spec.direction}
LIMIT ? OFFSET ?
''',
    [...args, spec.limit + 1, spec.offset],
  );
  for (final row in rows) {
    _recordSink?.add(
      QueryRecord(
        kind: 'patient',
        patientId: row['id'] is int ? row['id'] as int : null,
        title: _text(row['name']),
        subtitle: '${_text(row['gender'], '性别未填写')} · ${_age(row['age'])}',
        badge: '病历号 ${_text(row['medical_record_number'])}',
        fields: [
          ['电话', _text(row['phone'])],
          ['地址', _text(row['address'])],
          ['医生', _text(row['doctor'])],
          ['修改', _text(row['updated_at'])],
        ],
      ),
    );
  }
  return [
    for (final row in rows)
      '${row['name']} · ${row['gender'] ?? '未填写'} · ${_age(row['age'])} · 电话 ${row['phone'] ?? '未填写'} · 地址 ${row['address'] ?? '未填写'} · 病历号 ${row['medical_record_number'] ?? '未填写'}',
  ];
}

Future<String?> _replicaNote(Database database, bool offline) async {
  final rows = await database.query('app_local_sync_state');
  final stamp = rows.isEmpty ? null : rows.first['last_success_at']?.toString();
  final when = stamp == null || stamp.isEmpty ? '还没有成功同步时间' : stamp;
  return '${offline ? '当前离线，' : ''}查询的是本地副本（$when），可能还没有其他设备的最新变更。';
}

String _day(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String _age(Object? raw) {
  final value = raw is num ? raw : num.tryParse(raw?.toString() ?? '');
  // 库里大量患者 age=0 表示未填写，不是 0 岁。
  if (value == null || value <= 0) return '年龄未填写';
  return '${value.toInt()} 岁';
}

String _money(double value) =>
    value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(2);

/// 患者详情（点卡片后在底部弹层展示）。只读查询本地副本。
Future<Map<String, Object?>> loadPatientDetail(
  Database database,
  int patientId,
) async {
  final patient = await database.query(
    'patients',
    where: 'id = ?',
    whereArgs: [patientId],
    limit: 1,
  );
  final charges = await database.rawQuery(
    '''
SELECT fi.item_name, fi.item_price, fi.total_price, fi.charge_date,
  fi.payment_method
FROM financial_items fi
JOIN financial_records fr ON fi.financial_record_id = fr.id
WHERE fr.patient_id = ?
ORDER BY fi.charge_date DESC, fi.id DESC
LIMIT ?
''',
    [patientId, maxQueryRows + 1],
  );
  final appointments = await database.rawQuery(
    '''
SELECT appointment_date, appointment_time, status, treatment_type, notes
FROM appointments
WHERE patient_id = ?
ORDER BY appointment_date DESC, id DESC
LIMIT ?
''',
    [patientId, maxQueryRows + 1],
  );
  final paid = await database.rawQuery(
    '''
SELECT SUM(fi.total_price) AS paid
FROM financial_items fi
JOIN financial_records fr ON fi.financial_record_id = fr.id
WHERE fr.patient_id = ?
''',
    [patientId],
  );
  final doctor =
      patient.isEmpty ? null : patient.first['doctor']?.toString().trim();
  return {
    'totalPaid': paid.isEmpty ? null : paid.first['paid'],
    'patient': patient.isEmpty ? null : patient.first,
    'charges': charges.take(maxQueryRows).toList(),
    'chargesHasMore': charges.length > maxQueryRows,
    'appointmentsHasMore': appointments.length > maxQueryRows,
    'appointments': [
      for (final row in appointments.take(maxQueryRows))
        formatAppointmentEntry(row, doctor: doctor).toMap(),
    ],
  };
}

/// 患者详情里的一条预约，已把 treatment_type 的 JSON 拆成项目和牙位。
class AppointmentEntry {
  const AppointmentEntry({
    required this.date,
    required this.time,
    required this.items,
    required this.status,
    this.doctor,
    this.notes,
    this.teeth = const [],
  });

  final String date;
  final String time;
  final List<String> items;
  final String status;
  final String? doctor;
  final String? notes;

  /// 只含有内容的十字：topLeft/topRight/bottomLeft/bottomRight。
  final List<Map<String, String>> teeth;

  /// 牙位换成 dental_condition 结构，交给 CompactDentalChart 画。
  String? get dentalJson {
    if (teeth.isEmpty) return null;
    final data = <String, String>{'date-1': date};
    for (var i = 0; i < teeth.length; i++) {
      final n = i + 1;
      data['chart$n-top-left-1'] = teeth[i]['topLeft'] ?? '';
      data['chart$n-top-right-1'] = teeth[i]['topRight'] ?? '';
      data['chart$n-bottom-left-1'] = teeth[i]['bottomLeft'] ?? '';
      data['chart$n-bottom-right-1'] = teeth[i]['bottomRight'] ?? '';
      data['chart$n-note-1'] = '';
    }
    return jsonEncode(data);
  }

  Map<String, Object?> toMap() => {
    'date': date,
    'time': time,
    'items': items,
    'status': status,
    'doctor': doctor,
    'notes': notes,
    'teeth': teeth,
    'dentalJson': dentalJson,
  };
}

const _appointmentStatusText = {
  'scheduled': '已预约',
  '已预约': '已预约',
  'completed': '已完成',
  '已完成': '已完成',
  'cancelled': '已取消',
  '已取消': '已取消',
  'missed': '未到诊',
  'no_show': '未到诊',
  '未到诊': '未到诊',
};

/// 与预约页 TreatmentInfoDisplay／appointmentTeethForDisplay 同一套解析：
/// treatment_type 是 {"teethData":[...],"treatments":[...]}，旧数据可能是纯文本。
AppointmentEntry formatAppointmentEntry(
  Map<String, Object?> row, {
  String? doctor,
}) {
  final raw = row['appointment_date']?.toString().trim() ?? '';
  final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  String two(int v) => v.toString().padLeft(2, '0');
  final date =
      parsed == null
          ? (raw.isEmpty ? '未填写' : raw.split(' ').first)
          : '${parsed.year}-${two(parsed.month)}-${two(parsed.day)}';
  var time = '';
  final timeText = row['appointment_time']?.toString().trim() ?? '';
  final timeMatch = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(timeText);
  if (timeMatch != null) {
    time = '${two(int.parse(timeMatch.group(1)!))}:${timeMatch.group(2)}';
  } else if (parsed != null && raw.contains(RegExp(r'\d:\d'))) {
    time = '${two(parsed.hour)}:${two(parsed.minute)}';
  }
  final items = <String>[];
  final teeth = <Map<String, String>>[];
  final type = row['treatment_type']?.toString().trim() ?? '';
  if (type.isNotEmpty) {
    Object? decoded;
    try {
      decoded = jsonDecode(type);
    } on FormatException {
      decoded = null;
    }
    if (decoded is Map) {
      final list = decoded['treatments'];
      if (list is List) {
        for (final t in list) {
          final text = t?.toString().trim() ?? '';
          if (text.isNotEmpty) items.add(text);
        }
      }
      final teethData = decoded['teethData'];
      if (teethData is List) {
        for (final t in teethData) {
          if (t is! Map) continue;
          String q(String key) => t[key]?.toString().trim() ?? '';
          final cross = {
            'topLeft': q('topLeft'),
            'topRight': q('topRight'),
            'bottomLeft': q('bottomLeft'),
            'bottomRight': q('bottomRight'),
          };
          if (cross.values.any((v) => v.isNotEmpty)) teeth.add(cross);
        }
      }
    } else if (decoded is! List) {
      items.add(type);
    }
  }
  final status = row['status']?.toString().trim() ?? '';
  final notes = row['notes']?.toString().trim();
  return AppointmentEntry(
    date: date,
    time: time,
    items: items,
    status: _appointmentStatusText[status] ?? (status.isEmpty ? '未填写' : status),
    doctor: doctor == null || doctor.isEmpty ? null : doctor,
    notes: notes == null || notes.isEmpty ? null : notes,
    teeth: teeth,
  );
}

/// 收费明细的日期只显示到天。
String formatChargeDate(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  if (text.isEmpty) return '未填写';
  final parsed = DateTime.tryParse(text.replaceFirst(' ', 'T'));
  if (parsed == null) return text.split(' ').first;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${parsed.year}-${two(parsed.month)}-${two(parsed.day)}';
}

String formatAge(Object? raw) => _age(raw);
String formatQueryPaymentMethod(Object? raw) {
  if (raw == null || raw is String && raw.trim().isEmpty) return '';
  if (raw is! String) return '未识别支付方式';
  final value = raw.trim().toLowerCase();
  if (value == FinancialPaymentMethodHelper.nonePaymentMethod) return '无';
  for (final method in FinancialPaymentMethodHelper.supportedMethods) {
    final name = FinancialPaymentMethodHelper.displayName(method);
    if (value.contains(method) || value.contains(name)) return name;
  }
  return '未识别支付方式';
}

String formatMoney(Object? raw) =>
    raw is num ? '¥${_money(raw.toDouble())}' : _text(raw);
