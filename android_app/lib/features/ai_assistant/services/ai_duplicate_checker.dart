import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../ai_rules.dart';
import 'record_workflow.dart';

String? _money(Object? value) {
  final number = value is num ? value : num.tryParse('$value');
  return number == null || !number.isFinite ? null : number.toStringAsFixed(2);
}

String? _day(Object? value) {
  final date = parseDateOnly(value?.toString());
  return date == null
      ? null
      : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

String? _purchaseLines(Iterable<Map<String, Object?>> rows) {
  final keys = <String>[];
  for (final row in rows) {
    final price = _money(row['unit_price']);
    if (price == null ||
        row['quantity'] is! int ||
        row['material_name'] is! String ||
        row['unit'] is! String) {
      return null;
    }
    keys.add(
      jsonEncode([
        '${row['material_name']}'.trim(),
        '${row['unit']}'.trim(),
        row['quantity'],
        price,
      ]),
    );
  }
  keys.sort(); // 保留重复行及其次数，只忽略排列顺序。
  return keys.isEmpty ? null : jsonEncode(keys);
}

/// 只读核对当前副本与本批草稿；确认签名包含输入和命中记录内容。
/// 已有操作先交给原回执恢复，不能把自己已经保存的记录误当成新录入。
Future<void> checkDraftDuplicates(
  Database database,
  EntryDraft draft, {
  Set<String> savedLabels = const {},
  Map<String, int> patientIds = const {},
}) async {
  final groups = {
    for (final item in draft.items)
      if (item.kind == 'patient') item.groupKey ?? item.id: item,
  };
  final seen = <String, List<DraftItem>>{};
  final candidates = <DraftItem, (String, List<String>)>{};
  for (final item in draft.items) {
    if (savedLabels.contains(item.label)) {
      item.fields.remove('duplicateMatches');
      item.fields.remove('duplicateSignature');
      continue;
    }
    if (item.skipped || isSubmittedItem(item)) {
      continue;
    }
    if (!['charge', 'appointment', 'purchaseSheet'].contains(item.kind)) {
      continue;
    }
    item.fields.remove('duplicateMatches');
    item.fields.remove('duplicateSignature');
    final head = groups[item.groupKey];
    final originalPatient =
        item.fields['patientId'] ?? head?.fields['patientId'];
    final patient = originalPatient ?? patientIds[item.groupKey];
    // 尚未保存的新患者用同一草稿分组标识，检查本批内部重复。
    final identity = originalPatient ?? item.groupKey ?? item.id;
    final hits = <String>[];
    String? key;
    if (item.kind == 'charge') {
      final date = _day(item.fields['chargeDate']);
      final price = _money(item.fields['itemPrice']);
      final paid = _money(item.fields['totalPrice']);
      final name = item.fields['itemName'];
      if (date != null && price != null && paid != null && name is String) {
        key = jsonEncode(['charge', identity, date, name.trim(), price, paid]);
        if (patient is int) {
          final rows = await database.rawQuery(
            '''
SELECT fi.* FROM financial_items fi JOIN financial_records fr ON fr.id = fi.financial_record_id
WHERE fr.patient_id = ? AND substr(fi.charge_date, 1, 10) = ? ORDER BY fi.id
''',
            [patient, date],
          );
          for (final row in rows) {
            if ('${row['item_name']}'.trim() == name.trim() &&
                _money(row['item_price']) == price &&
                _money(row['total_price']) == paid) {
              hits.add('已有收费 ${row['id']}：$date，$name，应收 $price，实收 $paid');
            }
          }
        }
      }
    } else if (item.kind == 'appointment') {
      final date = _day(item.fields['date']);
      final content = draftAppointmentContentKey(item);
      final (hour, minute) = draftAppointmentTime(item);
      final time =
          '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
      if (date != null) {
        key = jsonEncode(['appointment', identity, date, time, content]);
        if (patient is int) {
          for (final row in await database.query(
            'appointments',
            where: 'patient_id = ?',
            whereArgs: [patient],
            orderBy: 'id',
          )) {
            final when = appointmentWhen(row);
            if (when != null &&
                _day(when.toIso8601String()) == date &&
                when.hour == hour &&
                when.minute == minute &&
                appointmentContentKey('${row['treatment_type'] ?? ''}') ==
                    content) {
              hits.add(
                '已有预约 ${row['id']}：$date $time，${item.fields['item'] ?? ''}，状态 ${row['status'] ?? '未填写'}',
              );
            }
          }
        }
      }
    } else {
      final date = _day(item.fields['date']);
      final supplier = item.fields['supplier'];
      final lines = _purchaseLines([
        for (final line in draft.items)
          if (line.kind == 'purchase' &&
              line.groupKey == item.groupKey &&
              !line.skipped)
            {
              'material_name': line.fields['name'],
              'quantity': line.fields['quantity'],
              'unit': line.fields['unit'],
              'unit_price': line.fields['unitPrice'] ?? 0,
            },
      ]);
      if (date != null && supplier is String && lines != null) {
        key = jsonEncode(['purchase', date, supplier.trim(), lines]);
        for (final record in await database.query(
          'purchase_records',
          where: 'substr(purchase_date, 1, 10) = ? AND supplier = ?',
          whereArgs: [date, supplier.trim()],
          orderBy: 'id',
        )) {
          final stored = await database.query(
            'purchase_items',
            where: 'purchase_record_id = ?',
            whereArgs: [record['id']],
          );
          if (_purchaseLines(stored) == lines) {
            hits.add(
              '已有采购单 ${record['id']}：$date，$supplier，${stored.length} 条明细，与本单一致',
            );
          }
        }
      }
    }
    if (key != null) {
      seen.putIfAbsent(key, () => []).add(item);
      candidates[item] = (key, hits);
    }
  }
  for (final entry in candidates.entries) {
    final item = entry.key;
    final (key, hits) = entry.value;
    for (final other in seen[key] ?? <DraftItem>[]) {
      if (!identical(other, item)) {
        hits.add('本批 ${other.label}：${other.source}，内容一致');
      }
    }
    hits.sort();
    item.fields['duplicateMatches'] = hits;
    item.fields['duplicateSignature'] = jsonEncode([key, hits]);
    if (item.fields['duplicateApproval'] != item.fields['duplicateSignature']) {
      item.fields.remove('duplicateApproval');
    }
    // 以本次实际比较结果取代旧版“疑似已录入”判断，其他待处理问题保持。
    if (item.fields['baseReason'] == '疑似已录入') {
      item.fields['baseAction'] = DraftAction.create.name;
      item.fields['baseReason'] = null;
      refreshDraftItem(item);
    }
    if (hasUnconfirmedDuplicate(item)) {
      item.blockReason = '疑似重复，请核对已有记录';
    } else if (item.blockReason == '疑似重复，请核对已有记录') {
      item.blockReason = null;
    }
  }
}

void approveDuplicate(DraftItem item) {
  item.fields['duplicateApproval'] = item.fields['duplicateSignature'];
  if (item.blockReason == '疑似重复，请核对已有记录') item.blockReason = null;
}
