import 'dart:convert';

import '../ai_rules.dart';

/// 印刷空十字不算预约内容；缺身份但有填写内容的行仍须保留核对。
bool appointmentRowHasContent(PaperRow row) {
  if ([
    row.name,
    row.recordNumber,
    row.appointmentDate,
    row.appointmentItem,
  ].any((value) => blankToNull(value) != null)) {
    return true;
  }
  final tooth = row.tooth;
  if (tooth == null) return false;
  final note = blankToNull(tooth.note);
  if (note != null &&
      !RegExp(r'^(?:空白|印刷|预印|牙位|十字|模板|[\s+┼─━│┃|—－_\-])+$').hasMatch(note)) {
    return true;
  }
  return [
    tooth.topLeft,
    tooth.topRight,
    tooth.bottomLeft,
    tooth.bottomRight,
  ].any(
    (value) => value.replaceAll(RegExp(r'[\s+十┼─━│┃|—－_\-]'), '').isNotEmpty,
  );
}

String appointmentToothReviewSignature(PaperRow row) => jsonEncode([
  compactToothQuadrant(row.tooth?.topLeft),
  compactToothQuadrant(row.tooth?.topRight),
  compactToothQuadrant(row.tooth?.bottomLeft),
  compactToothQuadrant(row.tooth?.bottomRight),
]);

/// 确认或调整牙位后的人工状态仅属于这行及这份牙位内容。
void markAppointmentTeethReviewed(EntryDraft draft, Iterable<PaperRow> rows) {
  final byRef = {for (final row in rows) '${row.imageId}#${row.rowIndex}': row};
  for (final item in draft.items.where((item) => item.kind == 'appointment')) {
    final row = byRef[sourceRowRefs(item.source).firstOrNull];
    if (row == null ||
        row.tooth?.needsCheck == true ||
        isUncertainField(row, 'tooth')) {
      continue;
    }
    item.fields['appointmentToothReviewed'] = true;
    item.fields['appointmentToothReviewSignature'] =
        appointmentToothReviewSignature(row);
  }
}

/// 每一行独立关联患者及新增预约；没有患者创建、资料更新或历史牙位任务。
EntryDraft buildAppointmentBookDraft({
  required List<PaperRow> rows,
  required PatientMatch Function(PaperRow) matchOf,
  Map<String, String> toothReviews = const {},
}) {
  final items = <DraftItem>[];
  for (final (index, row) in rows.indexed) {
    if (row.voided || !appointmentRowHasContent(row)) continue;
    final ref = '${row.imageId}#${row.rowIndex}';
    final group = 'appointment-$ref';
    final match = matchOf(row);
    final linked =
        match.kind == MatchKind.unique && match.candidates.length == 1
            ? match.candidates.single
            : null;
    final head = DraftItem(
      id: group,
      label: '预约 ${index + 1} 的患者',
      kind: 'patient',
      action:
          linked == null
              ? DraftAction.choose
              : row.strikeUncertain
              ? DraftAction.incomplete
              : DraftAction.exists,
      source: '${row.imageId} 第 ${row.rowIndex} 行',
      groupKey: group,
      fields: {
        'name': linked?.name ?? row.name ?? '未识别姓名',
        'recordNumber': row.recordNumber,
        'patientId': linked?.id,
        'selectionKey': ref,
        'appointmentBook': true,
        if (row.strikeUncertain)
          'strikeRows': [
            {
              'ref': ref,
              'row': row.rowIndex,
              'note': row.strikeNote,
              'text': row.rawText,
            },
          ],
        if (linked != null) 'db': patientCandidateFields(linked),
        'candidates': [
          for (final candidate in match.candidates)
            patientCandidateFields(candidate),
        ],
      },
      blockReason: linked == null ? match.reason : null,
      baseRevision: linked?.revision,
    );
    if (linked != null && row.strikeUncertain) {
      head.blockReason = checkMessage(head, 'strikeRow:$ref');
    }
    items.add(head);
    final appointment =
        buildAppointmentItem(
          row: row,
          number: index + 1,
          groupKey: group,
          patientId: linked?.id,
          existing: const [],
          patientBlocked: linked == null,
        ) ??
        DraftItem(
          id: 'empty-$ref',
          label: '预约 ${index + 1}',
          kind: 'appointment',
          action: DraftAction.incomplete,
          source: head.source,
          groupKey: group,
          fields: {'patientId': linked?.id, 'date': null, 'item': ''},
          blockReason: '请填写预约日期和项目',
        );
    appointment.fields['appointmentBook'] = true;
    appointment.fields['rowRefs'] = [ref];
    appointment.fields['appointmentItemUncertain'] = isUncertainField(
      row,
      'appointmentItem',
    );
    appointment.fields['appointmentToothUncertain'] =
        row.tooth?.needsCheck == true || isUncertainField(row, 'tooth');
    final reviewed =
        appointment.fields['appointmentToothUncertain'] != true &&
        toothReviews[ref] == appointmentToothReviewSignature(row);
    appointment.fields['appointmentToothReviewed'] = reviewed;
    if (reviewed) {
      appointment.fields['appointmentToothReviewSignature'] = toothReviews[ref];
    }
    appointment.fields['dateNeedsConfirm'] =
        appointment.fields['dateNeedsConfirm'] == true ||
        isUncertainField(row, 'appointmentDate');
    refreshDraftItem(appointment);
    items.add(appointment);
  }
  return EntryDraft(
    version: 1,
    mode: AiSessionMode.patient,
    scopes: {AiScope.appointment},
    items: items,
    displayed: true,
  );
}

PatientMatch matchAppointmentPatient(
  PaperRow row, {
  required List<PatientCandidate> byNumber,
  required List<PatientCandidate> byName,
}) {
  final number = blankToNull(row.recordNumber);
  final name = blankToNull(row.name);
  if (isUncertainField(row, 'name') || isUncertainField(row, 'recordNumber')) {
    return PatientMatch(MatchKind.many, [
      ...byNumber,
      ...byName,
    ], '姓名或病历号识别待核对，请选择关联患者');
  }
  if (number != null) {
    if (byNumber.length == 1 &&
        (name == null || byNumber.single.name.trim() == name)) {
      return PatientMatch(MatchKind.unique, byNumber, '病历号与姓名一致');
    }
    final candidates = <int, PatientCandidate>{
      for (final c in [...byNumber, ...byName]) c.id: c,
    };
    return PatientMatch(
      MatchKind.many,
      candidates.values.toList(),
      '病历号与姓名未同时核对一致，请选择关联患者',
    );
  }
  if (name != null && byName.length == 1) {
    return PatientMatch(MatchKind.unique, byName, '姓名唯一匹配');
  }
  return PatientMatch(MatchKind.many, byName, '未找到唯一患者，请按姓名或病历号搜索关联');
}

/// 预约本按同一患者、同一天、项目高度相近和牙位一致核对。
/// 纸面未写时间不拿默认时间排除历史预约；牙位变化必须作为新预约保留。
bool appointmentBookContentMatches(String leftKey, String rightKey) {
  final left = jsonDecode(leftKey) as List;
  final right = jsonDecode(rightKey) as List;
  String clean(Object? value) =>
      '$value'.toLowerCase().replaceAll(RegExp(r'[\s，,。.;；:：、（）()]'), '');
  bool similar(String a, String b) {
    if (a == b) return a.isNotEmpty;
    if (a.length < 3 || b.length < 3) return false;
    final numbers = RegExp(r'\d+');
    if (numbers.allMatches(a).map((m) => m[0]).join('|') !=
        numbers.allMatches(b).map((m) => m[0]).join('|')) {
      return false;
    }
    if (RegExp(r'[并及和+]').hasMatch(a) != RegExp(r'[并及和+]').hasMatch(b)) {
      return false;
    }
    // 四字及以上项目允许单个识别错字；明确增加的项目不能被简称吞掉。
    if (a.length != b.length || a.length < 4) return false;
    var differences = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) differences++;
    }
    return differences == 1;
  }

  final a = [for (final item in left[0] as List) clean(item)]..sort();
  final b = [for (final item in right[0] as List) clean(item)]..sort();
  if (a.isEmpty || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!similar(a[i], b[i])) return false;
  }
  List<String> teeth(Object? raw) => [
    if (raw is List)
      for (final chart in raw)
        '$chart'
            .split('|')
            .map((quadrant) {
              final digits = compactToothQuadrant(
                quadrant,
              ).toUpperCase().split('')..sort();
              return digits.join();
            })
            .join('|'),
  ]..sort();
  return jsonEncode(teeth(left[1])) == jsonEncode(teeth(right[1]));
}
