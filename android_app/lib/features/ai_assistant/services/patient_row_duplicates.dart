import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../utils/datetime_formatter.dart';
import '../ai_rules.dart';
import 'patient_phone_rules.dart';
import 'record_workflow.dart' hide paperRowRef;

const _minimumBasicMatchRatio = 0.75;
const _minimumOverallMatchRatio = 0.8;
const _financeUncertainFields = [
  'receivable',
  'received',
  'chargeItem',
  'paymentMethod',
];

String _text(Object? value) => (value?.toString() ?? '')
    .toLowerCase()
    .replaceAll(RegExp(r'[\s，,。.;；:：、（）()\[\]"\-]'), '');

// 文字允许识别错字、简称与漏字；数字和明确追加的治疗内容不按相似文字吞掉。
bool _similar(Object? left, Object? right) {
  final a = _text(left), b = _text(right);
  if (a == b) return true;
  if (a.isEmpty || b.isEmpty) return false;
  String numbers(String text) =>
      RegExp(r'\d+').allMatches(text).map((m) => m[0]).join('|');
  if (numbers(a) != numbers(b)) return false;
  if (RegExp(r'[并及和+]').hasMatch(a) != RegExp(r'[并及和+]').hasMatch(b)) {
    return false;
  }
  final longer = a.length > b.length ? a.length : b.length;
  final shorter = a.length < b.length ? a.length : b.length;
  if (shorter >= 2 &&
      (a.contains(b) || b.contains(a)) &&
      shorter / longer >= 0.6) {
    return true;
  }
  if (shorter < 3) return false;
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final current = <int>[i + 1];
    for (var j = 0; j < b.length; j++) {
      final replace = previous[j] + (a[i] == b[j] ? 0 : 1);
      final insert = current[j] + 1;
      final remove = previous[j + 1] + 1;
      current.add([replace, insert, remove].reduce((x, y) => x < y ? x : y));
    }
    previous = current;
  }
  return 1 - previous.last / longer >= 0.7;
}

String? _day(Object? value) {
  try {
    final d = DateTimeFormatter.calendarDateFromStored(value);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  } on FormatException {
    return null;
  }
}

bool _amount(Object? a, Object? b) {
  final x = num.tryParse('$a'), y = num.tryParse('$b');
  return x != null &&
      y != null &&
      x.isFinite &&
      y.isFinite &&
      x.toStringAsFixed(2) == y.toStringAsFixed(2);
}

String _quadrant(Object? raw) {
  final letters = compactToothQuadrant(raw?.toString()).toUpperCase().split('')
    ..sort();
  return letters.join();
}

String _toothLabel(ToothCross? tooth) =>
    tooth == null ? '' : toothCrossText(toothCrossJson(tooth)) ?? '';

Object? _normalized(Object? value) {
  if (value is String) return _text(value);
  if (value is num) return value.toStringAsFixed(2);
  if (value is List) return value.map(_normalized).toList();
  if (value is Map) {
    return {
      for (final entry in value.entries) entry.key: _normalized(entry.value),
    };
  }
  return value;
}

({bool accepted, int hits, int total, String detail}) _basicMatch(
  PaperRow row,
  Map<String, Object?> patient,
) {
  final matched = <String>[], differences = <String>[];
  var total = 0;
  var anchor = false;
  var keyMatches = 0;
  void compare(
    String label,
    Object? paper,
    Object? stored,
    bool matches, {
    bool identity = false,
    bool keyIdentity = false,
  }) {
    if (_text(paper).isEmpty) return;
    total++;
    final field = switch (label) {
      '姓名' => 'name',
      '地址' => 'address',
      '性别' => 'gender',
      '年龄' => 'ageText',
      _ => 'phone',
    };
    final uncertain = isUncertainField(row, field);
    if (!uncertain && _text(stored).isNotEmpty && matches) {
      matched.add(_text(paper) == _text(stored) ? label : '$label（相近）');
      if (identity) anchor = true;
      if (identity || keyIdentity) keyMatches++;
    } else {
      differences.add(
        '$label：本次 $paper，库中 ${_text(stored).isEmpty ? '未填' : stored}${uncertain ? '（识别待核对）' : ''}',
      );
    }
  }

  final nameMatches =
      _similar(row.name, patient['name']) ||
      (patientBaseName(row.name ?? '').length >= 3 &&
          patientBaseName('${patient['name'] ?? ''}').length >= 3 &&
          isOcrConfusedPatientName(row.name ?? '', '${patient['name'] ?? ''}'));
  final nameConflict =
      _text(row.name).isNotEmpty &&
      _text(patient['name']).isNotEmpty &&
      !isUncertainField(row, 'name') &&
      !nameMatches;
  compare(
    '姓名',
    row.name,
    patient['name'],
    nameMatches,
    identity: _text(row.name).length >= 2,
  );
  compare(
    '地址',
    row.address,
    patient['address'],
    _similar(row.address, patient['address']),
    keyIdentity:
        _text(row.address).length >= 2 && _text(patient['address']).length >= 2,
  );
  compare(
    '性别',
    row.gender,
    patient['gender'],
    paperGender(row.gender) == paperGender('${patient['gender'] ?? ''}'),
  );
  final age = int.tryParse(row.ageText?.trim() ?? '');
  final storedAge = patient['age'];
  compare(
    '年龄',
    row.ageText,
    storedAge,
    age != null && storedAge is num && (age - storedAge).abs() <= 1,
  );
  final phones =
      patientPhoneValues(patient['phone']?.toString()).map(_text).toSet();
  final incoming = patientPhoneValues(row.phone).map(_text).toSet();
  compare(
    '电话',
    row.phone,
    patient['phone'],
    incoming.isNotEmpty && phones.containsAll(incoming),
    identity: incoming.any(
      (phone) => phone.replaceAll(RegExp(r'\D'), '').length >= 7,
    ),
  );
  return (
    accepted:
        !nameConflict &&
        anchor &&
        keyMatches >= 2 &&
        matched.length >= 2 &&
        total >= 2 &&
        matched.length / total >= _minimumBasicMatchRatio,
    hits: matched.length,
    total: total,
    detail:
        '基本资料匹配 ${matched.length}/$total 项（关键身份依据 $keyMatches 项）：${matched.join('、')}。${differences.isEmpty ? '' : '差异供核对：${differences.join('；')}'}',
  );
}

List<Map<String, Object?>> patientRowDuplicateNotices(EntryDraft draft) => [
  for (final head in draft.items)
    if (!head.skipped && head.fields['rowDuplicateMatches'] is List)
      for (final raw in head.fields['rowDuplicateMatches'] as List)
        if (raw is Map &&
            raw['approved'] != true &&
            (raw['suspected'] == null || raw['suspected'] is bool) &&
            (raw['summary'] == null || raw['summary'] is String) &&
            [
              'ref',
              'imageId',
              'name',
              'date',
              'paper',
              'signature',
              'sourceSignature',
            ].every((key) => raw[key] is String) &&
            raw['rowIndex'] is int &&
            (raw['rowIndex'] as int) > 0 &&
            raw['ref'] == '${raw['imageId']}#${raw['rowIndex']}' &&
            raw['matches'] is List &&
            (raw['matches'] as List).every((value) => value is String))
          Map<String, Object?>.from(raw),
];

List<Map<String, Object?>> pendingPatientRowDuplicates(EntryDraft draft) =>
    patientRowDuplicateNotices(
      draft,
    ).where((row) => row['suspected'] != false).toList();

String patientRowSourceSignature(PaperRow row) {
  final tooth = row.tooth;
  return jsonEncode([
    row.name,
    row.gender,
    row.ageText,
    row.address,
    row.phone,
    row.visitDate,
    if (row.chargeDate != null) {'chargeDate': row.chargeDate},
    tooth == null ? null : toothCrossJson(tooth),
    row.visitItem,
    row.chargeItem,
    row.receivableText,
    row.receivedText,
    row.paymentMethod,
    row.extraId,
    row.uncertainFields
        .where((field) => !field.startsWith('appointment'))
        .toList(),
    row.strikeUncertain,
  ]);
}

/// 先由原流程完成日期／续行归属，再过滤用户跳过的重复行，不能误伤后续新行。
ScopedRows excludeDuplicateRows(ScopedRows scoped, Map<String, String> skips) =>
    ScopedRows(
      included:
          scoped.included
              .where(
                (row) =>
                    skips[paperRowRef(row)] != patientRowSourceSignature(row),
              )
              .toList(),
      missingDate: scoped.missingDate,
      startChoices: scoped.startChoices,
      startError: scoped.startError,
      outOfScope: scoped.outOfScope,
      orphans: scoped.orphans,
      voided: scoped.voided,
    );

bool _batchBusinessMatches(
  PaperRow left,
  PaperRow right,
  List<DraftItem> leftCharges,
  List<DraftItem> rightCharges,
) {
  if (_day(left.visitDate) != _day(right.visitDate)) return false;
  if (_financeUncertainFields.any(
    (field) => isUncertainField(left, field) || isUncertainField(right, field),
  )) {
    return false;
  }
  final a = left.tooth, b = right.tooth;
  if (_quadrant(a?.topLeft) != _quadrant(b?.topLeft) ||
      _quadrant(a?.topRight) != _quadrant(b?.topRight) ||
      _quadrant(a?.bottomLeft) != _quadrant(b?.bottomLeft) ||
      _quadrant(a?.bottomRight) != _quadrant(b?.bottomRight) ||
      !_similar(
        left.visitItem ?? a?.note ?? '',
        right.visitItem ?? b?.note ?? '',
      )) {
    return false;
  }
  if (leftCharges.length != rightCharges.length) return false;
  final remaining = [...rightCharges];
  for (final charge in leftCharges) {
    final f = charge.fields;
    final index = remaining.indexWhere((other) {
      final g = other.fields;
      return _similar(f['itemName'], g['itemName']) &&
          _amount(f['itemPrice'], g['itemPrice']) &&
          _amount(f['totalPrice'], g['totalPrice']) &&
          _day(f['chargeDate']) == _day(g['chargeDate']) &&
          _text(f['paymentMethod']) == _text(g['paymentMethod']) &&
          _amount(f['quantity'] ?? 1, g['quantity'] ?? 1) &&
          _amount(f['processingFee'] ?? 0, g['processingFee'] ?? 0);
    });
    if (index < 0) return false;
    remaining.removeAt(index);
  }
  return true;
}

/// 就诊表按原始纸面行核对。只读取历史；缺证据／新内容均不标为重复。
Future<void> checkPatientRowDuplicates(
  Database database,
  EntryDraft draft,
  List<PaperRow> paperRows, {
  Map<String, String> approvals = const {},
  Set<String> savedLabels = const {},
  Map<String, int> patientIds = const {},
}) async {
  // 新整行策略只替代本流程的逐收费／预约提醒，不改独立调用及采购策略。
  for (final item in draft.items) {
    if (!['patient', 'charge', 'appointment'].contains(item.kind)) continue;
    item.fields.remove('duplicateMatches');
    item.fields.remove('duplicateSignature');
    item.fields.remove('duplicateApproval');
    item.fields.remove('rowDuplicateMatches');
    if (item.fields['baseReason'] == '疑似已录入') {
      item.fields['baseAction'] = DraftAction.create.name;
      item.fields['baseReason'] = null;
      refreshDraftItem(item);
    }
    if (item.blockReason == '疑似重复，请核对已有记录') item.blockReason = null;
  }
  final candidates =
      <
        ({
          DraftItem head,
          PaperRow row,
          String key,
          List<String> evidence,
          String paper,
          bool suspected,
          String summary,
          int businessTotal,
          int verifiedBusinesses,
          int? patientId,
          List<DraftItem> charges,
        })
      >[];
  for (final head in draft.items.where((item) => item.kind == 'patient')) {
    final group = head.groupKey ?? head.id;
    final items = recordItems(draft, group);
    if (head.skipped ||
        head.action == DraftAction.choose ||
        head.action == DraftAction.incomplete ||
        items.any(
          (item) => savedLabels.contains(item.label) || isSubmittedItem(item),
        )) {
      continue;
    }
    final id = head.fields['patientId'] ?? patientIds[group];
    final patients =
        id is int
            ? await database.query('patients', where: 'id = ?', whereArgs: [id])
            : <Map<String, Object?>>[];
    final patient = patients.isEmpty ? null : patients.single;
    final refs = sourceRowRefs(head.source).toSet();
    for (final row in paperRows.where(
      (row) => refs.contains(paperRowRef(row)),
    )) {
      if (row.extraId != null ||
          paperRows.any(
            (other) =>
                paperRowRef(other) == paperRowRef(row) && other.extraId != null,
          )) {
        continue;
      }
      final date = _day(row.visitDate);
      if (date == null ||
          isUncertainField(row, 'visitDate') ||
          row.strikeUncertain ||
          row.voided) {
        continue;
      }
      final related =
          items
              .where(
                (item) =>
                    !item.skipped &&
                    sourceRowRefs(item.source).contains(paperRowRef(row)),
              )
              .toList();
      final charges = related.where((item) => item.kind == 'charge').toList();
      final tooth = row.tooth;
      final note = blankToNull(row.visitItem) ?? tooth?.note ?? '';
      final hasTooth = tooth?.hasMark == true || note.trim().isNotEmpty;
      final hasCharge =
          charges.isNotEmpty ||
          [
            row.receivableText,
            row.receivedText,
            row.chargeItem,
            row.paymentMethod,
          ].any((value) => blankToNull(value) != null);
      if (!hasTooth && !hasCharge) continue;
      if (hasCharge &&
          charges.isEmpty &&
          !draft.scopes.contains(AiScope.finance)) {
        // 只读核对复用原金额／项目规整，不把未勾选的财务写入实际草稿。
        final preview = buildChargeItem(
          row: row,
          number: 1,
          groupKey: group,
          patientId: id is int ? id : null,
          existing: const [],
          patientBlocked: false,
        );
        if (preview != null) charges.add(preview);
      }
      if (hasCharge && charges.isEmpty) continue;
      final evidence = <String>[];
      final basic = patient == null ? null : _basicMatch(row, patient);
      final identityMatches = basic?.accepted == true;
      final businessTotal = (hasTooth ? 1 : 0) + (hasCharge ? 1 : 0);
      var businessHits = 0;
      var clearNewContent = false;
      final differences = <String>[];
      final toothUncertain =
          tooth?.needsCheck == true ||
          isUncertainField(row, 'tooth') ||
          isUncertainField(row, 'visitItem');
      final chargeUncertain = _financeUncertainFields.any(
        (field) => isUncertainField(row, field),
      );
      var emptyFinanceMatches = false;
      if (hasTooth && toothUncertain) {
        differences.add('牙位／治疗识别待核对，不计为已匹配');
      }
      if (chargeUncertain) {
        differences.add('收费识别待核对，不计为已匹配，也不能当作财务空白');
      }
      if (identityMatches && basic != null && patient != null) {
        evidence.add(
          '患者资料：${patient['name']}，病历号 ${patient['medical_record_number'] ?? '未分配'}；${patient['gender']}，${patient['age']} 岁，${patient['address'] ?? ''}，${patient['phone'] ?? ''}',
        );
      }
      if (identityMatches && patient != null && hasTooth && !toothUncertain) {
        final raw = patient['dental_condition'];
        Map<String, dynamic>? dental;
        try {
          final value = jsonDecode(raw?.toString() ?? '');
          if (value is Map<String, dynamic>) dental = value;
        } on FormatException {
          dental = null;
        }
        final hits = <String>[];
        var missingHistoryText = false;
        for (final key
            in dental?.keys.where((key) => key.startsWith('date-')) ??
                <String>[]) {
          if (_day(dental?[key]) != date) continue;
          final index = key.substring(5);
          for (var chart = 1; chart <= 3; chart++) {
            final prefix = 'chart$chart';
            final quadrants = {
              'top-left': tooth?.topLeft,
              'top-right': tooth?.topRight,
              'bottom-left': tooth?.bottomLeft,
              'bottom-right': tooth?.bottomRight,
            };
            final teethMatch = quadrants.entries.every((entry) {
              final incoming = _quadrant(entry.value);
              final stored = _quadrant(dental?['$prefix-${entry.key}-$index']);
              return incoming.isEmpty ||
                  (stored.isNotEmpty &&
                      incoming.split('').every(stored.contains));
            });
            final storedNote = dental?['$prefix-note-$index'];
            if (teethMatch && note.isNotEmpty && _text(storedNote).isEmpty) {
              missingHistoryText = true;
            }
            if (teethMatch && (note.isEmpty || _similar(note, storedNote))) {
              hits.add(
                '已有牙位 $date：${_toothLabel(tooth)}，${dental?['$prefix-note-$index'] ?? ''}',
              );
            }
          }
        }
        if (hits.isNotEmpty) {
          businessHits++;
        } else {
          differences.add(
            missingHistoryText ? '牙位位置相符，历史治疗文字未填，需核对' : '牙位／治疗未匹配，可能有新增内容',
          );
          if (!missingHistoryText) clearNewContent = true;
        }
        evidence.addAll(hits);
      }
      final stored =
          identityMatches && !chargeUncertain
              ? await database.rawQuery(
                'SELECT fi.* FROM financial_items fi JOIN financial_records fr ON fr.id = fi.financial_record_id WHERE fr.patient_id = ? ORDER BY fi.id',
                [id],
              )
              : <Map<String, Object?>>[];
      if (identityMatches && !hasCharge && !chargeUncertain) {
        final sameDay = stored.where((row) => _day(row['charge_date']) == date);
        final invalidDate = stored.any(
          (row) => _day(row['charge_date']) == null,
        );
        emptyFinanceMatches = sameDay.isEmpty && !invalidDate;
        if (emptyFinanceMatches) {
          evidence.add('财务：纸面与库中同日均无收费记录（$date；空白一致，不作为单独判重依据）');
        } else {
          differences.add(
            sameDay.isNotEmpty
                ? '纸面财务为空，但库中同日有收费，不能确认整行重复'
                : '库中收费日期待核对，不能确认同日财务为空',
          );
        }
      }
      if (identityMatches && hasCharge && !chargeUncertain) {
        var allChargesFound = true;
        for (final charge in charges) {
          final f = charge.fields;
          final hits =
              stored
                  .where(
                    (r) =>
                        _day(f['chargeDate']) != null &&
                        _day(r['charge_date']) == _day(f['chargeDate']) &&
                        _similar(f['itemName'], r['item_name']) &&
                        (f['receivableBlank'] == true ||
                            _amount(f['itemPrice'], r['item_price'])) &&
                        (f['receivedBlank'] == true ||
                            _amount(f['totalPrice'], r['total_price'])) &&
                        (f['quantity'] == null ||
                            _amount(f['quantity'], r['quantity'])) &&
                        _amount(
                          f['processingFee'] ?? 0,
                          r['processing_fee'] ?? 0,
                        ) &&
                        (blankToNull(f['paymentMethod']?.toString()) == null ||
                            normalizePaperPaymentMethod(
                                  f['paymentMethod']?.toString(),
                                ) ==
                                normalizePaperPaymentMethod(
                                  r['payment_method']?.toString(),
                                )),
                  )
                  .toList();
          if (hits.isEmpty) {
            allChargesFound = false;
            clearNewContent = true;
            differences.add('收费项目／日期／金额等未匹配，可能为新增或变化');
          }
          evidence.addAll(
            hits.map(
              (r) =>
                  '已有收费：${_day(r['charge_date'])}，${r['item_name']}，数量 ${r['quantity']}，应收 ${r['item_price']}，实收 ${r['total_price']}，${r['payment_method'] ?? ''}（记录 ${r['id']}）',
            ),
          );
        }
        if (allChargesFound) businessHits++;
      }
      final input = <Object?>[
        date,
        row.name ?? head.fields['name'],
        row.gender,
        row.ageText,
        row.address,
        row.phone,
        if (hasTooth)
          [
            _quadrant(tooth?.topLeft),
            _quadrant(tooth?.topRight),
            _quadrant(tooth?.bottomLeft),
            _quadrant(tooth?.bottomRight),
            _text(note),
          ],
        for (final c in charges)
          [
            c.fields['itemName'],
            c.fields['itemPrice'],
            c.fields['totalPrice'],
            c.fields['chargeDate'],
            c.fields['paymentMethod'],
            c.fields['quantity'],
            c.fields['processingFee'],
          ],
      ];
      final overallTotal = (basic?.total ?? 0) + businessTotal;
      final overallHits = (basic?.hits ?? 0) + businessHits;
      final overallRatio = overallTotal == 0 ? 0.0 : overallHits / overallTotal;
      final chargeSourceKnown =
          hasCharge &&
          !chargeUncertain &&
          charges.every(
            (charge) =>
                _day(charge.fields['chargeDate']) != null &&
                _text(charge.fields['itemName']).isNotEmpty &&
                (charge.fields['receivableBlank'] == true ||
                    _amount(
                      charge.fields['itemPrice'],
                      charge.fields['itemPrice'],
                    )) &&
                (charge.fields['receivedBlank'] == true ||
                    _amount(
                      charge.fields['totalPrice'],
                      charge.fields['totalPrice'],
                    )),
          );
      final verifiedBusinesses =
          (hasTooth && !toothUncertain ? 1 : 0) + (chargeSourceKnown ? 1 : 0);
      candidates.add((
        head: head,
        row: row,
        key: jsonEncode([
          id ?? _text(row.name ?? head.fields['name']),
          _normalized(input),
        ]),
        evidence: identityMatches && businessHits > 0 ? evidence : [],
        suspected:
            identityMatches &&
            !clearNewContent &&
            (hasCharge || emptyFinanceMatches) &&
            businessHits >= (businessTotal > 1 ? 2 : 1) &&
            overallRatio >= _minimumOverallMatchRatio,
        summary:
            '${basic?.detail ?? '尚未确认患者'}\n业务内容匹配 $businessHits/$businessTotal 类，综合匹配 ${(overallRatio * 100).round()}%（仅统计本行已填内容）。${differences.join('；')}',
        businessTotal: businessTotal,
        verifiedBusinesses: verifiedBusinesses,
        patientId: id is int ? id : null,
        charges: charges,
        paper:
            '基本资料：${row.gender ?? '未填'}，${row.ageText ?? '未填'} 岁，${row.address ?? '地址未填'}，${row.phone ?? '电话未填'}；'
            '牙位／治疗：${_toothLabel(tooth)} $note；'
            '${charges.isEmpty ? '财务为空（未填写收费项目、金额及支付方式）' : charges.map((c) => '收费 ${c.fields['itemName']} 应收 ${c.fields['itemPrice']} 实收 ${c.fields['totalPrice']} ${c.fields['paymentMethod'] ?? ''}').join('；')}',
      ));
    }
  }
  for (final c in candidates) {
    final hits = [...c.evidence];
    var suspected = c.suspected;
    String? batchSummary;
    for (final other in candidates) {
      if (c.row != other.row &&
          !(c.patientId != null &&
              other.patientId != null &&
              c.patientId != other.patientId) &&
          _batchBusinessMatches(c.row, other.row, c.charges, other.charges)) {
        final pair = _basicMatch(c.row, {
          'name': other.row.name ?? other.head.fields['name'],
          'gender': other.row.gender,
          'age': int.tryParse(other.row.ageText ?? ''),
          'phone': other.row.phone,
          'address': other.row.address,
        });
        final requiredBusiness = c.businessTotal > 1 ? 2 : 1;
        final knownBusiness =
            c.verifiedBusinesses < other.verifiedBusinesses
                ? c.verifiedBusinesses
                : other.verifiedBusinesses;
        final ratio =
            (pair.hits + knownBusiness) / (pair.total + c.businessTotal);
        if (!pair.accepted ||
            knownBusiness < requiredBusiness ||
            ratio < _minimumOverallMatchRatio) {
          continue;
        }
        hits.add('本批原图 ${other.row.imageId} 第 ${other.row.rowIndex} 行内容一致');
        suspected = true;
        batchSummary =
            '本批原图行间：资料 ${pair.hits}/${pair.total} 项相符，关键身份依据充分，整行业务内容一致。';
      }
    }
    if (hits.isEmpty) continue;
    hits.sort();
    final ref = paperRowRef(c.row);
    final summary =
        batchSummary == null
            ? c.summary
            : '$batchSummary\n数据库历史核对：${c.summary}';
    final signature = jsonEncode([c.key, hits, suspected, summary]);
    final approved = approvals[ref] == signature;
    final entries =
        c.head.fields.putIfAbsent(
              'rowDuplicateMatches',
              () => <Map<String, Object?>>[],
            )
            as List;
    entries.add({
      'ref': ref,
      'imageId': c.row.imageId,
      'rowIndex': c.row.rowIndex,
      'name': c.row.name ?? c.head.fields['name'],
      'date': _day(c.row.visitDate),
      'paper': c.paper,
      'matches': hits,
      'suspected': suspected,
      'summary': summary,
      'signature': signature,
      'sourceSignature': patientRowSourceSignature(c.row),
      'approved': approved,
    });
    if (!approved && suspected) {
      final pending =
          c.head.fields.putIfAbsent('duplicateMatches', () => <String>[])
              as List;
      pending.add(
        '${c.row.name ?? c.head.fields['name']} ${_day(c.row.visitDate)}（${c.row.imageId} 第 ${c.row.rowIndex} 行）整行疑似重复',
      );
      c.head.fields['duplicateSignature'] = jsonEncode(entries);
    }
  }
}
