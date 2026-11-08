import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../models/database_models.dart';
import '../../../models/financial_item.dart';
import '../../../models/financial_record.dart';
import '../../../models/material.dart';
import '../../../models/purchase_item.dart';
import '../../../models/purchase_record.dart';
import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import '../../../services/data_sync/sync_protocol.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../utils/pinyin_util.dart';
import '../../financial/helpers/financial_payment_method_helper.dart';
import '../../materials/services/material_catalog.dart';
import '../../patients/services/medical_record_number.dart';
import '../ai_rules.dart';
import 'ai_query_executor.dart';

/// 患者回执说明：只给用户关心的病历号，不显示内部编号。
String recordNumberNote(Map<String, Object?>? row) {
  final raw = row?['medical_record_number']?.toString().trim() ?? '';
  return raw.isEmpty || raw == 'null' ? '未分配病历号' : '病历号 $raw';
}

class SubmitItemResult {
  const SubmitItemResult(
    this.label,
    this.state,
    this.detail, {
    this.candidates = const [],
  });

  final String label;
  final String state;
  final String detail;
  final List<PatientCandidate> candidates;
}

Future<List<SubmitItemResult>> submitEntryDraft({
  required PatientSyncSession session,
  required ClinicActor actor,
  required EntryDraft draft,
  required SubmitPlan plan,
  required Future<void> Function() persist,
  required Future<List<PatientCandidate>> Function(String name) lookupPatients,
  void Function(String message)? onProgress,
  Future<bool> Function(DraftItem item)? beforeWrite,
  Future<void> Function(SubmitItemResult result)? onResult,
}) async {
  if (draft.mode == AiSessionMode.patient &&
      (!validEntryScopes(draft.scopes) ||
          (isAppointmentBook(draft.scopes) &&
              plan.ready.any(
                (item) =>
                    !(item.kind == 'patient' &&
                        item.action == DraftAction.exists) &&
                    !(item.kind == 'appointment' &&
                        item.action == DraftAction.create),
              )))) {
    return [const SubmitItemResult('提交', '未提交', '预约本只允许关联已有患者并新增预约，已阻止其他写入')];
  }
  if (!plan.allowed) {
    return [SubmitItemResult('提交', '未提交', plan.reason ?? '当前草稿不能提交')];
  }
  if (!actor.canAccessData) {
    return [
      for (final item in plan.ready)
        SubmitItemResult(item.label, '没有写入权限', '当前账号不能写入这项数据'),
    ];
  }
  final results = <SubmitItemResult>[];
  final failedGroups = <String>{};
  final patientIds = <String, int>{};
  final patientRevisions = <String, int>{};
  final materialIds = <String, int>{};
  final financialRecords = <int, int>{};
  final purchases = <DraftItem>[];
  final sheets = <DraftItem>[];
  // 采购单整张提交：单头、全部明细都可录入才写；否则这张单的材料也不新增。
  final heldSheets = <String>{};
  if (draft.mode == AiSessionMode.purchase) {
    final ready = plan.ready.toSet();
    for (final item in draft.items) {
      final group = item.groupKey;
      if (group == null || item.skipped || item.action == DraftAction.skip) {
        continue;
      }
      if (item.kind != 'material' && !ready.contains(item)) {
        heldSheets.add(group);
      }
    }
  }
  for (final item in plan.ready) {
    if (item.groupKey != null && heldSheets.contains(item.groupKey)) {
      final held = SubmitItemResult(item.label, '因依赖而未执行', '这张采购单还有待处理的项目');
      results.add(held);
      await onResult?.call(held);
      continue;
    }
    if (item.kind == 'purchaseSheet') {
      sheets.add(item);
      continue;
    }
    final group = item.groupKey;
    if (group != null &&
        failedGroups.contains(group) &&
        item.kind != 'patient') {
      final held = SubmitItemResult(item.label, '因依赖而未执行', '同一患者的前一项没有完成');
      results.add(held);
      await onResult?.call(held);
      continue;
    }
    if (item.kind == 'purchase') {
      purchases.add(item);
      continue;
    }
    if (beforeWrite != null && !await beforeWrite(item)) {
      final held = SubmitItemResult(item.label, '未提交', '发现新的疑似重复，请重新核对后选择');
      results.add(held);
      await onResult?.call(held);
      if (item.kind == 'patient' && group != null) failedGroups.add(group);
      continue;
    }
    onProgress?.call(
      '正在保存并回查 ${item.label}（已处理 ${results.length}/${plan.ready.length}）…',
    );
    final result = await _one(
      session: session,
      actor: actor,
      draft: draft,
      item: item,
      persist: persist,
      lookupPatients: lookupPatients,
      patientIds: patientIds,
      patientRevisions: patientRevisions,
      materialIds: materialIds,
      financialRecords: financialRecords,
    );
    results.add(result);
    await onResult?.call(result);
    if (_failed(result.state) && item.kind == 'patient' && group != null) {
      failedGroups.add(group);
    }
    if (result.candidates.isNotEmpty && group != null) failedGroups.add(group);
  }
  for (final sheet in sheets) {
    if (beforeWrite != null && !await beforeWrite(sheet)) {
      final held = SubmitItemResult(sheet.label, '未提交', '发现新的疑似重复，请重新核对后选择');
      results.add(held);
      await onResult?.call(held);
      continue;
    }
    final lines = [
      for (final item in purchases)
        if (item.groupKey == sheet.groupKey) item,
    ];
    onProgress?.call('正在保存${sheet.label}并回查明细…');
    final purchaseResult = await _guard(
      sheet,
      () => _purchase(
        session: session,
        actor: actor,
        draft: draft,
        sheet: sheet,
        items: lines,
        materialIds: materialIds,
        persist: persist,
        failed: results,
      ),
    );
    final labeled =
        _failed(purchaseResult.state) &&
                !purchaseResult.label.contains(sheet.label)
            ? SubmitItemResult(
              [sheet.label, ...lines.map((l) => l.label)].join('、'),
              purchaseResult.state,
              purchaseResult.detail,
            )
            : purchaseResult;
    results.add(labeled);
    await onResult?.call(labeled);
  }
  return results;
}

bool _failed(String state) =>
    state == '未提交' ||
    state == '写入失败' ||
    state == '没有写入权限' ||
    state == '版本已变化，请重新核对' ||
    state == '结果待核实' ||
    state == '需要重新选择患者';

Future<SubmitItemResult> _one({
  required PatientSyncSession session,
  required ClinicActor actor,
  required EntryDraft draft,
  required DraftItem item,
  required Future<void> Function() persist,
  required Future<List<PatientCandidate>> Function(String name) lookupPatients,
  required Map<String, int> patientIds,
  required Map<String, int> patientRevisions,
  required Map<String, int> materialIds,
  required Map<int, int> financialRecords,
}) {
  return _guard(item, () async {
    switch (item.kind) {
      case 'patient':
        return _patient(
          session,
          actor,
          item,
          persist,
          lookupPatients,
          patientIds,
          patientRevisions,
        );
      case 'tooth':
        return _tooth(session, item, persist, patientIds, patientRevisions);
      case 'charge':
        return _charge(
          session,
          item,
          persist,
          patientIds,
          financialRecords,
          draft: draft,
        );
      case 'appointment':
        return _appointment(session, item, persist, patientIds);
      case 'material':
        return _material(session, draft, item, persist, materialIds);
      default:
        return SubmitItemResult(item.label, '未提交', '这项不在第一版写入范围');
    }
  });
}

Future<SubmitItemResult> _guard(
  DraftItem item,
  Future<SubmitItemResult> Function() body,
) async {
  try {
    return await body();
  } on SyncProtocolException catch (error) {
    if (error.code == 'version_conflict') {
      return SubmitItemResult(item.label, '版本已变化，请重新核对', error.message);
    }
    if (error.code == 'online_required') {
      return SubmitItemResult(item.label, '未提交', error.message);
    }
    if (error.code == 'uncertain') {
      return SubmitItemResult(item.label, '结果待核实', error.message);
    }
    return SubmitItemResult(item.label, '写入失败', error.message);
  } catch (_) {
    return SubmitItemResult(item.label, '结果待核实', '保存结果还不能确认，请不要重新录入');
  }
}

Future<SubmitItemResult> _patient(
  PatientSyncSession session,
  ClinicActor actor,
  DraftItem item,
  Future<void> Function() persist,
  Future<List<PatientCandidate>> Function(String name) lookupPatients,
  Map<String, int> patientIds,
  Map<String, int> patientRevisions,
) async {
  if (item.action == DraftAction.exists) {
    final id = item.fields['patientId'];
    if (id is! int) return SubmitItemResult(item.label, '结果待核实', '没有患者编号');
    final linked = await session.readPatient(id);
    if (linked == null) {
      return SubmitItemResult(item.label, '写入失败', '库里没有找到关联的患者');
    }
    final key = item.groupKey ?? item.id;
    patientIds[key] = id;
    final revision = item.baseRevision;
    if (revision != null) patientRevisions[key] = revision;
    return SubmitItemResult(item.label, '已关联', recordNumberNote(linked));
  }
  if (item.action == DraftAction.create) {
    final name = item.fields['name'];
    if (name is! String || name.trim().isEmpty) {
      return SubmitItemResult(item.label, '写入失败', '缺少姓名');
    }
    // 重试：这条患者已用同一操作号写过，直接沿用，不再查重（否则会把自己当成新同名患者）。
    final retried = await _priorWrite(session, item) != null;
    // 提交前再核实一次：只有出现预览时没列出的同名／相近患者才拦截。
    final known = <int>{
      for (final raw in (item.fields['candidates'] as List?) ?? const [])
        if (raw is Map && raw['id'] is int) raw['id'] as int,
    };
    // 与预览同一套规则：同名、加编号相近、或 OCR 错字相近才算候选。
    final match = matchPatients(
      name: name.trim(),
      phone: item.fields['phone']?.toString(),
      address: item.fields['address']?.toString(),
      sameName: retried ? const [] : await lookupPatients(name.trim()),
    );
    final found = match.candidates;
    final unseen = found.where((c) => !known.contains(c.id)).toList();
    if (unseen.isNotEmpty) {
      item.action = DraftAction.choose;
      item.blockReason = '待选择';
      item.fields['candidates'] = [
        for (final candidate in found) patientCandidateFields(candidate),
      ];
      return SubmitItemResult(
        item.label,
        '需要重新选择患者',
        '提交前出现了新的同名或相近患者，请重新选择',
        candidates: found,
      );
    }
    final error = newPatientFieldError(
      name: name,
      gender: item.fields['gender']?.toString(),
      ageText: item.fields['age']?.toString(),
      phone: item.fields['phone']?.toString(),
      ageUncertain: item.fields['ageUncertain'] == true,
    );
    if (error != null) return SubmitItemResult(item.label, '写入失败', error);
    final age = ageForNewPatient(item.fields['age']?.toString());
    if (age == null) {
      return SubmitItemResult(item.label, '写入失败', '年龄不是有效整数');
    }
    final visit = parseDateOnly(item.fields['visitDate']?.toString());
    // 病历号与手动新增同一规则：max+1，保存前查重。号码先记进草稿（随 persist 存档），
    // 重试已写过的患者沿用原号，不再分配；同批多位新患者依次递增。
    final assigned = item.fields['medicalRecordNumber'];
    // 旧版本草稿重试（已写过但没记号码）：不补号，保持库里原样。
    final int? recordNumber =
        retried
            ? (assigned is int ? assigned : null)
            : await allocateMedicalRecordNumber(
              session.cache,
              candidate: assigned is int ? assigned : null,
            );
    if (recordNumber != null) item.fields['medicalRecordNumber'] = recordNumber;
    final patient = Patient(
      medicalRecordNumber: recordNumber,
      name: name.trim(),
      age: age,
      gender: genderForNewPatient(item.fields['gender']?.toString()),
      phone: item.fields['phone']?.toString() ?? '',
      address: blankToNull(item.fields['address']?.toString()),
      doctor: blankToNull(actor.doctor),
      firstVisitDate: visit,
    );
    final id = await _save(
      session: session,
      item: item,
      persist: persist,
      type: CommandType.patientSave,
      fields: replicaFields(session, 'patients', patient.toMap()),
    );
    patientIds[item.groupKey ?? item.id] = id;
    final stored = await session.readPatient(id);
    if (stored == null ||
        stored['name'] != name.trim() ||
        (recordNumber != null &&
            '${stored['medical_record_number']}' != '$recordNumber') ||
        stored['gender']?.toString() != patient.gender ||
        (stored['phone']?.toString() ?? '') != patient.phone) {
      return SubmitItemResult(item.label, '结果待核实', '患者已提交，回查没有对上姓名／性别／电话／病历号');
    }
    final revision = stored['_sync_revision'];
    if (revision is int) patientRevisions[item.groupKey ?? item.id] = revision;
    return SubmitItemResult(
      item.label,
      await _label(session, item),
      '新增患者；${recordNumberNote(stored)}',
    );
  }
  if (item.action != DraftAction.update) {
    return SubmitItemResult(item.label, '未提交', item.blockReason ?? '这项还不能写入');
  }
  final id = item.fields['patientId'];
  if (id is! int || item.baseRevision == null) {
    return SubmitItemResult(item.label, '结果待核实', '更新缺少已核对的版本');
  }
  final current = await session.readPatient(id);
  final revision = current?['_sync_revision'];
  final retried = await _priorWrite(session, item) != null;
  if (current == null || (!retried && revision != item.baseRevision)) {
    return SubmitItemResult(item.label, '版本已变化，请重新核对', '提交时读到的版本和预览时不同');
  }
  final fields = <String, Object?>{
    'updated_at': DateTimeFormatter.toDbString(DateTime.now()),
  };
  final name = blankToNull(item.fields['name']?.toString());
  // 姓名冲突默认保留库中；仅当用户明确选「更新(用纸上)」时才改库中姓名。
  if (name != null && name != current['name'] && !keepsDbValue(item, 'name')) {
    fields['name'] = name;
    fields['name_pinyin'] = PinyinUtil.toPinyin(name);
    fields['name_initials'] = PinyinUtil.getInitials(name);
  }
  // 与库里冲突、用户选择保留库里原值的字段不写。
  final gender = paperGender(item.fields['gender']?.toString());
  if (gender != null && !keepsDbValue(item, 'gender')) {
    fields['gender'] = gender;
  }
  final age = parsePaperAge(item.fields['age']?.toString());
  if (age != null && !keepsDbValue(item, 'age')) fields['age'] = age;
  final phone = blankToNull(item.fields['phone']?.toString());
  if (phone != null && !keepsDbValue(item, 'phone')) fields['phone'] = phone;
  final address = blankToNull(item.fields['address']?.toString());
  if (address != null && !keepsDbValue(item, 'address')) {
    fields['address'] = address;
    fields['address_pinyin'] = PinyinUtil.toPinyin(address);
  }
  if (!retried) {
    item.fields['receiptPatientChanges'] = patientChangesSummary(
      current,
      fields,
    );
  }
  final saved = await _save(
    session: session,
    item: item,
    persist: persist,
    type: CommandType.patientSave,
    id: id,
    expectedRevision: item.baseRevision,
    fields: fields,
  );
  patientIds[item.groupKey ?? item.id] = saved;
  final checked = await session.readPatient(saved);
  if (checked == null) {
    return SubmitItemResult(item.label, '结果待核实', '更新已提交，回查没有读到患者');
  }
  final mismatch = patientWriteMismatch(fields, checked);
  if (mismatch != null) {
    return SubmitItemResult(item.label, '结果待核实', '更新已提交，回查$mismatch不一致');
  }
  final nextRevision = checked['_sync_revision'];
  if (nextRevision is int) {
    patientRevisions[item.groupKey ?? item.id] = nextRevision;
  }
  return SubmitItemResult(
    item.label,
    await _label(session, item),
    '更新资料：${item.fields['receiptPatientChanges'] ?? '更新字段未记录'}；${recordNumberNote(checked)}',
  );
}

/// 只列真正变化的业务字段，不把时间戳、拼音和保留原值算作资料变更。
String patientChangesSummary(
  Map<String, Object?> before,
  Map<String, Object?> fields,
) {
  const names = {
    'name': '姓名',
    'gender': '性别',
    'age': '年龄',
    'phone': '电话',
    'address': '地址',
  };
  final changes = <String>[];
  for (final entry in names.entries) {
    if (!fields.containsKey(entry.key)) continue;
    final oldValue = before[entry.key]?.toString() ?? '';
    final newValue = fields[entry.key]?.toString() ?? '';
    if (oldValue == newValue) continue;
    changes.add(
      '${entry.value}：${oldValue.isEmpty ? '未填' : oldValue} → ${newValue.isEmpty ? '未填' : newValue}',
    );
  }
  return changes.isEmpty ? '基础资料无变化' : changes.join('、');
}

Future<SubmitItemResult> _tooth(
  PatientSyncSession session,
  DraftItem item,
  Future<void> Function() persist,
  Map<String, int> patientIds,
  Map<String, int> patientRevisions,
) async {
  final patientId = patientIds[item.groupKey] ?? _int(item.fields['patientId']);
  var dental = item.fields['dentalJson'];
  if (patientId == null || dental is! String) {
    return SubmitItemResult(item.label, '因依赖而未执行', '还没有可写入的患者');
  }
  final patientKey = 'patient:$patientId';
  final expected =
      patientRevisions[patientKey] ?? patientRevisions[item.groupKey ?? ''];
  final current = await session.readPatient(patientId);
  final revision = current?['_sync_revision'];
  final toothRetried = await _priorWrite(session, item) != null;
  if (current == null) return SubmitItemResult(item.label, '写入失败', '患者已不存在');
  if (toothRetried) {
    if (revision is int) patientRevisions[patientKey] = revision;
    return SubmitItemResult(
      item.label,
      await _label(session, item),
      '已回查原牙位操作回执，未重复写入',
    );
  }
  if (!toothRetried && expected != null && revision != expected) {
    return SubmitItemResult(item.label, '版本已变化，请重新核对', '牙位预览后患者记录变了');
  }
  try {
    final crosses = item.fields['crosses'];
    if (crosses is List) {
      final date = item.fields['date'];
      if (date is! String ||
          parseDateOnly(date) == null ||
          crosses.isEmpty ||
          crosses.any(
            (c) => c is! Map || c.values.any((v) => v != null && v is! String),
          )) {
        return SubmitItemResult(item.label, '写入失败', '新增牙位内容或日期无效');
      }
      final overflow = item.fields['overflow'];
      var count = crosses.length;
      if (overflow is List && overflow.isNotEmpty) {
        final resolution = item.fields['resolution'];
        final choices = resolution is Map ? resolution['overflow'] : null;
        if (choices is! Map ||
            List.generate(
              overflow.length,
              (i) => choices['$i'],
            ).any((v) => v != 'skip')) {
          return SubmitItemResult(item.label, '写入失败', 'AI 录入不能替换历史牙位，请重新核对溢出行');
        }
        count -= overflow.length;
      }
      if (count <= 0) return SubmitItemResult(item.label, '未提交', '本次没有可追加的牙位');
      final merged = mergeDentalCrosses(
        existingJson: current['dental_condition']?.toString(),
        date: date,
        incoming: [
          for (final raw in crosses.take(count)) toothCrossFromJson(raw),
        ],
      );
      if (merged.overflow.isNotEmpty) {
        return SubmitItemResult(item.label, '版本已变化，请重新核对', '当天牙位已满，原记录保持不变');
      }
      dental = merged.json;
    }
    if (!preservesDentalHistory(
      current['dental_condition']?.toString(),
      dental,
    )) {
      return SubmitItemResult(item.label, '写入失败', '本次牙位会改变历史记录，已阻止写入');
    }
  } on FormatException {
    return SubmitItemResult(item.label, '写入失败', '牙位历史格式异常，已阻止写入并保留原数据');
  }
  item.fields['dentalJson'] = dental;
  final saved = await _save(
    session: session,
    item: item,
    persist: persist,
    type: CommandType.patientSave,
    id: patientId,
    expectedRevision: revision is int ? revision : null,
    fields: {
      'dental_condition': dental,
      'updated_at': DateTimeFormatter.toDbString(DateTime.now()),
    },
  );
  final checked = await session.readPatient(saved);
  if (checked == null || checked['dental_condition'] != dental) {
    return SubmitItemResult(item.label, '结果待核实', '牙位已提交，回查没有对上');
  }
  final next = checked['_sync_revision'];
  if (next is int && item.groupKey != null) {
    patientRevisions[item.groupKey!] = next;
    patientRevisions[patientKey] = next;
  }
  return SubmitItemResult(item.label, await _label(session, item), '已回查牙位');
}

Future<SubmitItemResult> _charge(
  PatientSyncSession session,
  DraftItem item,
  Future<void> Function() persist,
  Map<String, int> patientIds,
  Map<int, int> financialRecords, {
  required EntryDraft draft,
}) async {
  final patientId = patientIds[item.groupKey] ?? _int(item.fields['patientId']);
  if (patientId == null) {
    return SubmitItemResult(item.label, '因依赖而未执行', '还没有可写入的患者');
  }
  // 重试：同一患者的其他收费上次已建好财务主记录时，本条追加到那条主记录，
  // 不再新建第二条（一人一天一条主记录）。
  if (!financialRecords.containsKey(patientId) &&
      _int(item.fields['financialRecordId']) == null &&
      await _priorWrite(session, item) == null) {
    for (final other in draft.items) {
      if (identical(other, item) ||
          other.kind != 'charge' ||
          other.groupKey != item.groupKey) {
        continue;
      }
      final prior = await _priorWrite(session, other);
      final localId = prior?.localId;
      if (prior?.table == 'financial_records' && localId != null) {
        financialRecords[patientId] = await session.resolveRowId(
          'financial_records',
          localId,
        );
        break;
      }
    }
  }
  final name = item.fields['itemName'];
  final receivable = _double(item.fields['itemPrice']);
  final received = _double(item.fields['totalPrice']);
  final date = parseDateOnly(item.fields['chargeDate']?.toString());
  if (name is! String ||
      receivable == null ||
      received == null ||
      date == null) {
    return SubmitItemResult(item.label, '写入失败', '收费字段不完整');
  }
  final now = DateTime.now();
  final line = FinancialItem(
    financialRecordId: 0,
    itemName: name,
    paymentMethod: paperPaymentStorage(
      item.fields['paymentMethod']?.toString(),
    ),
    itemPrice: receivable,
    processingFee: 0,
    quantity: 1,
    totalPrice: received,
    chargeDate: date,
    createdAt: now,
    updatedAt: now,
  );
  final existingRecord =
      _int(item.fields['financialRecordId']) ?? financialRecords[patientId];
  final int recordId;
  if (existingRecord == null) {
    final record = FinancialRecord(
      patientId: patientId,
      totalQuantity: 1,
      createdAt: now,
      updatedAt: now,
    );
    recordId = await _save(
      session: session,
      item: item,
      persist: persist,
      type: CommandType.financialSave,
      fields: replicaFields(session, 'financial_records', record.toMap()),
      children: [_financialChild(session, line)],
    );
    financialRecords[patientId] = recordId;
  } else {
    recordId = await _save(
      session: session,
      item: item,
      persist: persist,
      type: CommandType.financialSave,
      id: existingRecord,
      fields: {'updated_at': DateTimeFormatter.toDbString(now)},
      children: [_financialChild(session, line)],
    );
  }
  final rows = await session.cache.rawQuery(
    '''
SELECT item_price, total_price, processing_fee, quantity, charge_date
FROM financial_items
WHERE financial_record_id = ? AND item_name = ?
''',
    [recordId, name],
  );
  final matched = rows.where((row) {
    final price = row['item_price'];
    final paid = row['total_price'];
    final fee = row['processing_fee'];
    final quantity = row['quantity'];
    final storedDate = parseDateOnly(row['charge_date']?.toString());
    return price is num &&
        paid is num &&
        quantity is num &&
        quantity.toInt() == 1 &&
        storedDate == date &&
        sameMoney(price.toDouble(), receivable) &&
        sameMoney(paid.toDouble(), received) &&
        (fee == null || (fee is num && sameMoney(fee.toDouble(), 0)));
  });
  if (matched.isEmpty) {
    return SubmitItemResult(item.label, '结果待核实', '收费已提交，回查没有对上金额');
  }
  return SubmitItemResult(
    item.label,
    await _label(session, item),
    '财务主记录 $recordId',
  );
}

AggregateChildInput _financialChild(
  PatientSyncSession session,
  FinancialItem line,
) {
  return AggregateChildInput(
    table: 'financial_items',
    mutation: MutationKind.create,
    fields: replicaFields(session, 'financial_items', line.toMap())
      ..remove('financial_record_id'),
  );
}

/// 预约的 treatment_type：与预约界面相同的 {teethData, treatments}，
/// 牙位只取这条预约所在行的十字图，没有牙位就留空列表。
String appointmentTreatmentJson(DraftItem item) {
  final tooth = item.fields['tooth'];
  final teeth = <Map<String, String>>[];
  if (tooth is Map) {
    final chart = {
      'topLeft': tooth['topLeft']?.toString() ?? '',
      'topRight': tooth['topRight']?.toString() ?? '',
      'bottomLeft': tooth['bottomLeft']?.toString() ?? '',
      'bottomRight': tooth['bottomRight']?.toString() ?? '',
    };
    if (chart.values.any((value) => value.trim().isNotEmpty)) teeth.add(chart);
  }
  final treatment = item.fields['item']?.toString() ?? '';
  return jsonEncode({
    'teethData': teeth,
    'treatments': treatment.isEmpty ? <String>[] : [treatment],
  });
}

/// 回查预约的牙位与项目；一致返回 null，否则返回不一致的部分。
String? appointmentWriteMismatch(DraftItem item, Map<String, Object?> stored) {
  final expected = jsonDecode(appointmentTreatmentJson(item)) as Map;
  Object? actual;
  try {
    actual = jsonDecode(stored['treatment_type']?.toString() ?? '');
  } on FormatException {
    actual = null;
  }
  if (actual is! Map) return '牙位和项目';
  List<Map<String, String>> teethOf(Object? list) => [
    for (final t in list is List ? list : const [])
      if (t is Map)
        {
          for (final k in const [
            'topLeft',
            'topRight',
            'bottomLeft',
            'bottomRight',
          ])
            k: (t[k]?.toString() ?? '').trim(),
        },
  ]..removeWhere((t) => t.values.every((v) => v.isEmpty));
  final teethOk =
      jsonEncode(teethOf(expected['teethData'])) ==
      jsonEncode(teethOf(actual['teethData']));
  final itemsOk =
      jsonEncode(expected['treatments']) ==
      jsonEncode([
        for (final t in (actual['treatments'] as List? ?? const [])) '$t',
      ]);
  if (teethOk && itemsOk) return null;
  if (!teethOk && !itemsOk) return '牙位和项目';
  return teethOk ? '项目' : '牙位';
}

Future<SubmitItemResult> _appointment(
  PatientSyncSession session,
  DraftItem item,
  Future<void> Function() persist,
  Map<String, int> patientIds,
) async {
  final patientId = patientIds[item.groupKey] ?? _int(item.fields['patientId']);
  final date = parseDateOnly(item.fields['date']?.toString());
  if (patientId == null || date == null) {
    return SubmitItemResult(item.label, '因依赖而未执行', '预约还没有患者或日期');
  }
  final (hour, minute) = draftAppointmentTime(item);
  final when = DateTime(date.year, date.month, date.day, hour, minute);
  final treatmentJson = appointmentTreatmentJson(item);
  final appointment = Appointment(
    patientId: patientId,
    appointmentDate: when,
    status: '已预约',
    treatmentType: treatmentJson,
  );
  final fields = replicaFields(session, 'appointments', appointment.toMap());
  fields['appointment_time'] =
      '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}:00';
  final id = await _save(
    session: session,
    item: item,
    persist: persist,
    type: CommandType.appointmentSave,
    fields: fields,
  );
  final rows = await session.cache.query(
    'appointments',
    where: 'id = ?',
    whereArgs: [id],
  );
  if (rows.isEmpty) {
    return SubmitItemResult(item.label, '结果待核实', '预约已提交，回查没有读到');
  }
  final stored = rows.single;
  final storedDate = parseDateOnly(stored['appointment_date']?.toString());
  if (_int(stored['patient_id']) != patientId || storedDate != date) {
    return SubmitItemResult(item.label, '结果待核实', '预约已提交，回查患者或日期不一致');
  }
  final mismatch = appointmentWriteMismatch(item, stored);
  if (mismatch != null) {
    return SubmitItemResult(item.label, '结果待核实', '预约已提交，回查$mismatch不一致');
  }
  return SubmitItemResult(item.label, await _label(session, item), '预约编号 $id');
}

Future<SubmitItemResult> _material(
  PatientSyncSession session,
  EntryDraft draft,
  DraftItem item,
  Future<void> Function() persist,
  Map<String, int> materialIds,
) async {
  final existing = _int(item.fields['materialId']);
  if (item.action == DraftAction.exists && existing != null) {
    final rows = await session.cache.query(
      'materials',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [existing],
    );
    if (rows.isEmpty) {
      return SubmitItemResult(item.label, '写入失败', '关联的材料已不存在，请重新选择');
    }
    materialIds[item.label] = existing;
    return SubmitItemResult(item.label, '已关联', '材料编号 $existing，不修改材料');
  }
  if (item.action != DraftAction.create) {
    return SubmitItemResult(item.label, '未提交', item.blockReason ?? '材料还不能写入');
  }
  final name = blankToNull(item.fields['name']?.toString());
  final type = item.fields['type'];
  final unit = blankToNull(item.fields['unit']?.toString()) ?? '个';
  if (name == null || type is! String || !materialTypes.contains(type)) {
    return SubmitItemResult(item.label, '写入失败', '材料名称或分类无效');
  }
  final prior = await _priorWrite(session, item);
  if (prior == null) {
    // 同一会话里别的采购单刚新增过同名材料：关联它，不重复新增。
    final same = [
      for (final row in await session.cache.query(
        'materials',
        columns: ['id', 'material_name'],
      ))
        if (row['id'] is int &&
            normalizeMaterialName('${row['material_name']}') ==
                normalizeMaterialName(name))
          row['id'] as int,
    ];
    if (same.length == 1) {
      materialIds[item.label] = same.single;
      return SubmitItemResult(
        item.label,
        '已关联',
        '材料库已有同名材料（编号 ${same.single}），改为关联',
      );
    }
  }
  final rows = await session.cache.query(
    'materials',
    columns: ['id', 'material_code'],
  );
  final code = nextMaterialCode(
    materialCodes: [for (final row in rows) row['material_code']?.toString()],
    maxId: rows.fold<int?>(null, (best, row) {
      final id = row['id'];
      if (id is! int) return best;
      return best == null || id > best ? id : best;
    }),
  );
  // 只写名称、单位、分类；数量默认 1，其余用材料表默认值。
  final material = DentalMaterial(
    materialName: name,
    materialCode: code,
    materialType: type,
    unit: unit,
    defaultPrice: 0,
    stockQuantity: 1,
    minStock: 0,
  );
  final id = await _save(
    session: session,
    item: item,
    persist: persist,
    type: CommandType.materialSave,
    fields: replicaFields(session, 'materials', material.toMap()),
  );
  materialIds[item.label] = id;
  final checked = await session.cache.query(
    'materials',
    where: 'id = ?',
    whereArgs: [id],
  );
  final mismatch = materialWriteMismatch({
    'material_name': name,
    'unit': unit,
    'material_type': type,
  }, checked.isEmpty ? null : checked.single);
  if (mismatch != null) {
    return SubmitItemResult(item.label, '结果待核实', '材料已提交，回查$mismatch');
  }
  return SubmitItemResult(
    item.label,
    await _label(session, item),
    '新增材料编号 $id',
  );
}

/// 新增材料回查：名称、单位、分类必须与写入一致。
String? materialWriteMismatch(
  Map<String, Object?> written,
  Map<String, Object?>? stored,
) {
  if (stored == null) return '没有读到材料';
  for (final entry in written.entries) {
    if ('${stored[entry.key] ?? ''}' != '${entry.value ?? ''}') {
      return '材料${entry.key == 'material_name'
          ? '名称'
          : entry.key == 'unit'
          ? '单位'
          : '分类'}不一致';
    }
  }
  return null;
}

/// 采购单回查：单头日期、供应商、备注、医生一致，明细逐条（材料、名称、数量、单位、单价）对上。
String? purchaseWriteMismatch({
  required Map<String, Object?> expectedHead,
  required Map<String, Object?>? storedHead,
  required List<Map<String, Object?>> expectedLines,
  required List<Map<String, Object?>> storedLines,
}) {
  if (storedHead == null) return '没有读到采购单';
  final date = parseDateOnly(storedHead['purchase_date']?.toString());
  if (date == null || _dateOnly(date) != expectedHead['purchase_date']) {
    return '采购日期不一致';
  }
  for (final key in ['supplier', 'notes', 'doctor']) {
    if ('${storedHead[key] ?? ''}' != '${expectedHead[key] ?? ''}') {
      return switch (key) {
        'supplier' => '供应商不一致',
        'notes' => '备注不一致',
        _ => '采购医生不一致',
      };
    }
  }
  if (storedLines.length != expectedLines.length) {
    return '明细条数不一致（应 ${expectedLines.length} 条，读到 ${storedLines.length} 条）';
  }
  String sig(Map<String, Object?> row) {
    final price = row['unit_price'];
    final priceText =
        price is num ? price.toDouble().toStringAsFixed(2) : '${price ?? ''}';
    final quantity = row['quantity'];
    return [
      '${row['material_id'] ?? ''}',
      '${row['material_name'] ?? ''}',
      '${quantity is num ? quantity.toInt() : quantity}',
      '${row['unit'] ?? ''}',
      priceText,
    ].join('|');
  }

  final expected = [for (final row in expectedLines) sig(row)]..sort();
  final stored = [
    for (final row in storedLines)
      sig({
        ...row,
        'unit_price':
            double.tryParse('${row['unit_price']}') ?? row['unit_price'],
      }),
  ]..sort();
  for (var i = 0; i < expected.length; i++) {
    if (expected[i] != stored[i]) return '明细内容不一致';
  }
  return null;
}

String _dateOnly(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

Future<SubmitItemResult> _purchase({
  required PatientSyncSession session,
  required ClinicActor actor,
  required EntryDraft draft,
  required DraftItem sheet,
  required List<DraftItem> items,
  required Map<String, int> materialIds,
  required Future<void> Function() persist,
  required List<SubmitItemResult> failed,
}) async {
  final labels = [sheet.label, ...items.map((item) => item.label)].join('、');
  if (items.isEmpty) {
    return SubmitItemResult(labels, '未提交', '这张采购单没有可录入的明细');
  }
  final blocked = <String>[];
  for (final item in items) {
    final material = draft.byLabel('${item.linkId}');
    final materialFailed =
        material != null &&
        failed.any(
          (result) => result.label == material.label && _failed(result.state),
        );
    if (materialFailed || materialIds[item.linkId] == null) {
      blocked.add(item.label);
    }
  }
  if (blocked.isNotEmpty) {
    return SubmitItemResult(
      labels,
      '因依赖而未执行',
      '对应材料还没有完成（${blocked.join('、')}）',
    );
  }
  final date = parseDateOnly(sheet.fields['date']?.toString());
  final supplier = blankToNull(sheet.fields['supplier']?.toString());
  if (date == null) return SubmitItemResult(labels, '写入失败', '缺少采购日期');
  if (supplier == null) return SubmitItemResult(labels, '写入失败', '缺少供应商');
  final notes = purchaseRemark(date);
  // 整张单是一次写入：单头和明细共用一个操作号（重试时沿用）。
  sheet.operationId ??=
      items.map((item) => item.operationId).nonNulls.firstOrNull;
  final record = PurchaseRecord(
    purchaseDate: date,
    totalQuantity: 0,
    totalAmount: 0,
    supplier: supplier,
    notes: notes,
    doctor: actor.doctor,
  );
  final children = <AggregateChildInput>[];
  final expectedLines = <Map<String, Object?>>[];
  for (final item in items) {
    final quantity = _int(item.fields['quantity']);
    final price = _double(item.fields['unitPrice']) ?? 0;
    final name = blankToNull(item.fields['name']?.toString());
    final unit = blankToNull(item.fields['unit']?.toString());
    if (quantity == null || quantity <= 0 || name == null || unit == null) {
      return SubmitItemResult(labels, '写入失败', '${item.label} 的名称、数量或单位无效');
    }
    final materialId = materialIds[item.linkId]!;
    final line = PurchaseItem(
      purchaseRecordId: 0,
      materialId: materialId,
      materialName: name,
      quantity: quantity,
      unitPrice: price,
      totalPrice: quantity * price,
      unit: unit,
    );
    expectedLines.add({
      'material_id': materialId,
      'material_name': name,
      'quantity': quantity,
      'unit': unit,
      'unit_price': price,
    });
    children.add(
      AggregateChildInput(
        table: 'purchase_items',
        mutation: MutationKind.create,
        fields: replicaFields(session, 'purchase_items', line.toMap())
          ..remove('purchase_record_id'),
      ),
    );
  }
  final saved = await _save(
    session: session,
    item: sheet,
    persist: () async {
      for (final item in items) {
        item.operationId = sheet.operationId;
      }
      await persist();
    },
    type: CommandType.purchaseSave,
    fields: replicaFields(session, 'purchase_records', record.toMap()),
    children: children,
  );
  final head = await session.cache.query(
    'purchase_records',
    where: 'id = ?',
    whereArgs: [saved],
  );
  final rows = await session.cache.query(
    'purchase_items',
    where: 'purchase_record_id = ?',
    whereArgs: [saved],
  );
  final mismatch = purchaseWriteMismatch(
    expectedHead: {
      'purchase_date': _dateOnly(date),
      'supplier': supplier,
      'notes': notes,
      'doctor': actor.doctor,
    },
    storedHead: head.isEmpty ? null : head.single,
    expectedLines: expectedLines,
    storedLines: rows,
  );
  if (mismatch != null) {
    return SubmitItemResult(labels, '结果待核实', '采购单已提交，回查$mismatch');
  }
  final state = await _label(session, sheet);
  return SubmitItemResult(labels, state, '采购单编号 $saved，明细 ${rows.length} 条');
}

Future<int> _save({
  required PatientSyncSession session,
  required DraftItem item,
  required Future<void> Function() persist,
  required CommandType type,
  required Map<String, Object?> fields,
  int? id,
  int? expectedRevision,
  List<AggregateChildInput> children = const [],
}) async {
  await session.requireOnlineEntry();
  item.operationId ??= newSyncHexId();
  await persist();
  // 被明确拒绝、本地也没落行的原操作：释放后用同一操作号重试。
  final prior = await session.findSavedOperation(item.operationId!);
  if (prior != null && prior.status == 'rejected' && prior.localApplied == 0) {
    await session.releaseRejectedUnapplied(item.operationId!);
  }
  final capture = SavedOperationCapture();
  try {
    return await session.saveAggregate(
      requireOnline: true,
      type: type,
      id: id,
      fields: fields,
      children: children,
      expectedRevision: expectedRevision,
      operationId: item.operationId,
      capture: capture,
    );
  } catch (_) {
    if (await session.findSavedOperation(item.operationId!) == null) {
      item.operationId = null;
      await persist();
    }
    rethrow;
  }
}

Future<String> _label(PatientSyncSession session, DraftItem item) async {
  final operationId = item.operationId;
  if (operationId == null) return '结果待核实';
  final found = await session.findSavedOperation(operationId);
  return describeSyncResult(
    status: found?.status,
    offline: session.offline,
    receiptOutcome: await _receipt(session.cache, operationId),
    localApplied: found?.localApplied ?? 0,
  );
}

Future<String?> _receipt(Database database, String operationId) async {
  final rows = await database.query(
    'app_local_outbox',
    columns: ['receipt_json'],
    where: 'operation_id = ?',
    whereArgs: [operationId],
  );
  if (rows.isEmpty) return null;
  final raw = rows.single['receipt_json'];
  if (raw is! String || raw.isEmpty) return null;
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return null;
  final outcome = decoded['outcome'];
  return outcome is String ? outcome : null;
}

/// 纸面支付方式（支付宝／微信／现金）转财务模块存储值；留空返回 null。
String? paperPaymentStorage(String? paper) {
  final method = normalizePaperPaymentMethod(paper);
  if (method == null) return null;
  return FinancialPaymentMethodHelper.toStorageValue(method);
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

double? _double(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

/// 回查患者更新：写入的业务字段必须和库里读回的一致；返回不一致的字段名，全对返回 null。
String? patientWriteMismatch(
  Map<String, Object?> written,
  Map<String, Object?> stored,
) {
  const names = {
    'name': '姓名',
    'gender': '性别',
    'age': '年龄',
    'phone': '电话',
    'address': '地址',
    'dental_condition': '牙位',
  };
  for (final entry in names.entries) {
    if (!written.containsKey(entry.key)) continue;
    final want = written[entry.key]?.toString() ?? '';
    final got = stored[entry.key]?.toString() ?? '';
    if (want != got) return entry.value;
  }
  return null;
}

/// 这一项此前已用同一操作号写入（本地已落行）：重试时直接沿用，不重复写。
Future<SavedOperationCapture?> _priorWrite(
  PatientSyncSession session,
  DraftItem item,
) async {
  final operationId = item.operationId;
  if (operationId == null) return null;
  final found = await session.findSavedOperation(operationId);
  if (found == null) return null;
  if (found.status == 'rejected' && found.localApplied == 0) return null;
  return found;
}
