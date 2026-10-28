import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 20);

PaperRow _row({
  required String name,
  String gender = '女',
  String ageText = '72',
  String phone = '',
  String address = '杨湾',
  ToothCross? tooth,
  String? chargeItem,
  String? receivableText,
  String? receivedText,
  String? appointmentDate,
  String? appointmentItem,
}) => PaperRow(
  imageId: 'img',
  rowIndex: 3,
  name: name,
  gender: gender,
  ageText: ageText,
  phone: phone,
  address: address,
  visitDate: '2026-10-20',
  tooth: tooth,
  chargeItem: chargeItem,
  receivableText: receivableText,
  receivedText: receivedText,
  appointmentDate: appointmentDate,
  appointmentItem: appointmentItem,
);

void main() {
  test('手动选择不在姓名候选里的老患者时按更新关联', () {
    const old = PatientCandidate(
      id: 88,
      name: '王素茹',
      gender: '女',
      age: 72,
      phone: '13800000000',
      address: '杨湾',
      medicalRecordNumber: '2193',
      revision: 3,
    );
    final scope = VisitScope(anchorDate: _today);
    final draft = buildPatientDraft(
      scoped: applyVisitScope(rows: [_row(name: '王素如')], scope: scope),
      scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
      visitScope: scope,
      matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
      selectedPatientIds: {
        patientIdentityKey('王素如', ['img#3']): 88,
      },
      resolveSelected: (id) => id == 88 ? old : null,
    );
    final head = draft.items.firstWhere((item) => item.kind == 'patient');
    expect(head.fields['patientId'], 88);
    expect(head.action, anyOf(DraftAction.update, DraftAction.exists));
    final db = Map<String, Object?>.from(head.fields['db']! as Map);
    expect(db['medicalRecordNumber'], '2193');
    expect(db['name'], '王素茹');
    expect(head.fields['selectionKey'], isNotNull);
  });

  test('绑定老患者：姓名进冲突默认保留库中，牙位收费预约挂到该 patientId 并合并', () {
    const old = PatientCandidate(
      id: 88,
      name: '王素茹',
      gender: '女',
      age: 72,
      phone: '13800000000',
      address: '杨湾村',
      medicalRecordNumber: '2193',
      revision: 3,
    );
    final existingDental = <String, String>{
      'date-0': '2026-09-01',
      'chart1-top-left-0': '11',
      'chart1-top-right-0': '',
      'chart1-bottom-left-0': '',
      'chart1-bottom-right-0': '',
      'chart1-note-0': '旧补',
    };
    final scope = VisitScope(anchorDate: _today);
    final draft = buildPatientDraft(
      scoped: applyVisitScope(
        rows: [
          _row(
            name: '王素如',
            phone: '13900000000',
            address: '杨湾',
            tooth: const ToothCross(topLeft: '21', note: '新诊'),
            chargeItem: '补牙',
            receivableText: '100',
            receivedText: '100',
            appointmentDate: '2026-10-25',
            appointmentItem: '复查',
          ),
        ],
        scope: scope,
      ),
      scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
      visitScope: scope,
      matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
      dentalJsonOf: (id) => id == 88 ? jsonEncode(existingDental) : null,
      existingCharges: const [],
      existingAppointments: const [],
      selectedPatientIds: {
        patientIdentityKey('王素如', ['img#3']): 88,
      },
      resolveSelected: (id) => id == 88 ? old : null,
    );

    final head = draft.items.firstWhere((item) => item.kind == 'patient');
    expect(head.fields['patientId'], 88);
    // 冲突默认全保留时 refresh 会降为 exists；有待写入字段时才是 update。
    expect(head.action, anyOf(DraftAction.update, DraftAction.exists));
    expect(head.fields['name'], '王素如');

    final conflicts =
        (head.fields['conflicts'] as List)
            .whereType<Map<String, Object?>>()
            .map((c) => c['key'])
            .toSet();
    expect(conflicts, contains('name'), reason: 'OCR 姓名与库中不同应进冲突');
    expect(conflicts, contains('phone'));
    expect(conflicts, contains('address'));
    expect(patientFieldStatus(head, 'name'), 'keep', reason: '姓名默认保留库中');
    expect(keepsDbValue(head, 'name'), isTrue);

    applyFieldChoices(head, {'name': 'paper'});
    expect(patientFieldStatus(head, 'name'), 'update');
    expect(keepsDbValue(head, 'name'), isFalse);
    refreshDraftItem(head);
    expect(head.action, DraftAction.update, reason: '选了用纸上姓名后应更新资料');

    final tooth = draft.items.firstWhere((item) => item.kind == 'tooth');
    expect(tooth.groupKey, head.groupKey, reason: '牙位挂在同一患者组');
    expect(tooth.fields['existingJson'], contains('11'));
    final encoded = tooth.fields['dentalJson'] as String;
    final dental = jsonDecode(encoded) as Map<String, dynamic>;
    expect(dental['chart1-top-left-0'], '11', reason: '不覆盖旧牙位史');
    expect(encoded, contains('21'), reason: '新十字合并进该患者病历');

    final charge = draft.items.firstWhere((item) => item.kind == 'charge');
    expect(charge.fields['patientId'], 88);

    final appt = draft.items.firstWhere((item) => item.kind == 'appointment');
    expect(appt.fields['patientId'], 88);
  });

  test('库中牙位行数与追加提示文案', () {
    expect(dentalHistoryRowCount(null), 0);
    expect(dentalHistoryRowCount('{}'), 0);
    expect(
      dentalHistoryRowCount(
        '{"date-0":"2026-01-01","date-2":"2026-03-01","chart1-top-left-0":"11"}',
      ),
      2,
    );
    final hint = patientHistoryAppendHint(
      dentalRows: 3,
      chargeCount: 5,
      appointmentCount: 0,
    );
    expect(hint, contains('牙位已有 3 行'));
    expect(hint, contains('收费已有 5 笔'));
    expect(hint, contains('预约暂无记录'));
    expect(hint, contains('追加到该患者后面'));
    expect(hint, contains('不会覆盖旧史'));
  });

  test('牙位病史详情按日期列出十字摘要', () {
    final rows = dentalHistoryDetailRows(
      '{'
      '"date-0":"2026-01-01",'
      '"chart1-top-left-0":"11",'
      '"chart1-note-0":"补牙",'
      '"date-1":"2026-03-01",'
      '"chart1-bottom-right-1":"6",'
      '"chart2-top-right-1":"21"'
      '}',
    );
    expect(rows, hasLength(2));
    expect(rows[0]['date'], '2026-01-01');
    final crosses0 = rows[0]['crosses'] as List;
    expect(crosses0, hasLength(1));
    expect(crosses0.first['text'], contains('左上11'));
    expect(crosses0.first['text'], contains('补牙'));
    expect(rows[1]['date'], '2026-03-01');
    final crosses1 = rows[1]['crosses'] as List;
    expect(crosses1, hasLength(2));
  });

  test('纸上姓名已改成与库中一致时不再进姓名冲突，状态为一致', () {
    const old = PatientCandidate(
      id: 88,
      name: '王素茹',
      gender: '女',
      age: 72,
      phone: '13800000000',
      address: '杨湾',
      medicalRecordNumber: '2193',
      revision: 3,
    );
    final scope = VisitScope(anchorDate: _today);
    final draft = buildPatientDraft(
      scoped: applyVisitScope(rows: [_row(name: '王素茹')], scope: scope),
      scopes: const {AiScope.patient},
      visitScope: scope,
      matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
      selectedPatientIds: {
        patientIdentityKey('王素茹', ['img#3']): 88,
      },
      resolveSelected: (id) => id == 88 ? old : null,
    );
    final head = draft.items.firstWhere((item) => item.kind == 'patient');
    final conflicts = (head.fields['conflicts'] as List?) ?? const [];
    expect(
      conflicts.whereType<Map<String, Object?>>().any(
        (c) => c['key'] == 'name',
      ),
      isFalse,
    );
    expect(patientFieldStatus(head, 'name'), 'same');
  });
}
