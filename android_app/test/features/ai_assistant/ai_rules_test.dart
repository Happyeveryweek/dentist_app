import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 10, 19);

  test('空选不产生写入项，非空范围只保留所选模块', () {
    final rows = [
      _row(
        1,
        name: '王测试',
        gender: '女',
        ageText: '28',
        visitDate: '2026-10-19',
        visitItem: '补牙',
        receivableText: '1200',
        receivedText: '1000',
        appointmentDate: '2026-10-26',
        appointmentItem: '复查',
      ),
    ];
    final scoped = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today),
    );
    final empty = buildPatientDraft(
      scoped: scoped,
      scopes: const {},
      visitScope: VisitScope(anchorDate: today),
      matchOf: _none,
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    expect(empty.items.where((item) => item.kind == 'charge'), isEmpty);
    expect(empty.items.where((item) => item.kind == 'appointment'), isEmpty);
    expect(empty.items.where((item) => item.kind == 'tooth'), isEmpty);
    expect(empty.items.single.action, DraftAction.incomplete);

    final finance = buildPatientDraft(
      scoped: scoped,
      scopes: const {AiScope.finance},
      visitScope: VisitScope(anchorDate: today),
      matchOf: _none,
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    expect(finance.items.where((item) => item.kind == 'appointment'), isEmpty);
    expect(finance.items.where((item) => item.kind == 'tooth'), isEmpty);
    expect(
      finance.items.singleWhere((item) => item.kind == 'charge').action,
      DraftAction.incomplete,
    );
  });

  test('默认只比对今天的就诊行，并保留这些行上的未来预约', () {
    final rows = [
      _row(
        1,
        name: '昨天',
        visitDate: '2026-10-18',
        appointmentDate: '2026-10-20',
        appointmentItem: '昨天的预约',
      ),
      _row(
        2,
        name: '今天',
        gender: '男',
        ageText: '40',
        visitDate: '2026-10-19',
        appointmentDate: '2026-11-01',
        appointmentItem: '未来复查',
      ),
    ];
    final scoped = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today),
    );
    expect(scoped.included.map((row) => row.name), ['今天']);
    final draft = buildPatientDraft(
      scoped: scoped,
      scopes: const {AiScope.patient, AiScope.appointment},
      visitScope: VisitScope(anchorDate: today),
      matchOf:
          (row) => PatientMatch(MatchKind.unique, [
            PatientCandidate(
              id: 7,
              name: row.name!,
              gender: '男',
              age: 40,
              revision: 3,
            ),
          ], '姓名一致且没有身份冲突'),
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    final appointment = draft.items.singleWhere(
      (item) => item.kind == 'appointment',
    );
    expect(appointment.fields['date'], '2026-11-01');
    expect(appointment.fields['time'], '09:10');
    expect(appointment.action, DraftAction.create);
  });

  test('同名起点有多处时先列出候选，不把范围外的人放进比对', () {
    final rows = [
      _row(1, name: '别人', visitDate: '2026-10-19'),
      _row(2, name: '王测试', visitDate: '2026-10-01'),
      _row(3, name: '王测试', visitDate: '2026-10-19'),
    ];
    final choices = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today, allDates: true),
      startName: '王测试',
    );
    expect(choices.included, isEmpty);
    expect(choices.startChoices.map((row) => row.rowIndex), [2, 3]);
    final scoped = applyVisitScope(
      rows: rows,
      scope: VisitScope(
        anchorDate: today,
        allDates: true,
        startImageId: 'img',
        startRowIndex: 3,
      ),
    );
    expect(scoped.included.map((row) => row.rowIndex), [3]);
  });

  test('同日三行归并一位患者和三个牙位，收费与预约仍逐行保存', () {
    final rows = [
      for (var index = 1; index <= 3; index++)
        _row(
          index,
          name: '王测试',
          gender: '女',
          ageText: '28',
          visitDate: '2026-10-19',
          tooth: ToothCross(topRight: '$index'),
          visitItem: '项目$index',
          receivableText: '1200',
          receivedText: '1000',
          appointmentDate: '2026-10-2$index',
          appointmentItem: '预约$index',
        ),
    ];
    final draft = buildPatientDraft(
      scoped: applyVisitScope(
        rows: rows,
        scope: VisitScope(anchorDate: today, allDates: true),
      ),
      scopes: const {AiScope.patient, AiScope.appointment, AiScope.finance},
      visitScope: VisitScope(anchorDate: today),
      matchOf: _none,
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    expect(draft.items.where((item) => item.kind == 'patient'), hasLength(1));
    expect(draft.items.where((item) => item.kind == 'charge'), hasLength(3));
    expect(
      draft.items.where((item) => item.kind == 'appointment'),
      hasLength(3),
    );
    final dental =
        jsonDecode(
              draft.items
                      .singleWhere((item) => item.kind == 'tooth')
                      .fields['dentalJson']!
                  as String,
            )
            as Map<String, dynamic>;
    expect(dental['chart1-top-right-0'], '1');
    expect(dental['chart2-top-right-0'], '2');
    expect(dental['chart3-top-right-0'], '3');
    expect(dental.containsKey('date-1'), isFalse);
    final charge = draft.items.firstWhere((item) => item.kind == 'charge');
    expect(charge.fields['itemPrice'], 1200);
    expect(charge.fields['totalPrice'], 1000);
    expect(charge.fields['processingFee'], 0);
    expect(charge.fields['chargeDate'], '2026-10-19');
  });

  test('同日已有两个十字时，新的第一个进第三槽，第二个放不下等待用户处理', () {
    final existing = <String, String>{
      'date-0': '2026-10-19',
      'chart1-top-left-0': '已有1',
      'chart2-top-left-0': '已有2',
    };
    final merged = mergeDentalCrosses(
      existingJson: jsonEncode(existing),
      date: '2026-10-19',
      incoming: const [ToothCross(topLeft: '新1'), ToothCross(topLeft: '新2')],
    );
    final data = jsonDecode(merged.json) as Map<String, dynamic>;
    expect(data['chart1-top-left-0'], '已有1');
    expect(data['chart2-top-left-0'], '已有2');
    expect(data['chart3-top-left-0'], '新1');
    expect(data.containsKey('date-1'), isFalse);
    expect(merged.groupLabels, ['第 1 组']);
    expect(merged.positions, ['第 3 个十字']);
    expect(merged.slots, hasLength(1));
    expect(merged.overflow.single.topLeft, '新2');
    expect(merged.occupied.map((slot) => slot.key), ['0:1', '0:2', '0:3']);
  });

  test('同名多候选和身份冲突都停在选择，未选择时不放行关联数据', () {
    final row = _row(
      1,
      name: '王测试',
      gender: '女',
      ageText: '28',
      phone: '13800000000',
      visitDate: '2026-10-19',
      visitItem: '补牙',
      receivableText: '10',
      receivedText: '10',
    );
    final many = buildPatientDraft(
      scoped: ScopedRows(
        included: [row],
        missingDate: const [],
        startChoices: const [],
      ),
      scopes: const {AiScope.patient, AiScope.finance},
      visitScope: VisitScope(anchorDate: today),
      matchOf:
          (_) => const PatientMatch(MatchKind.many, [
            PatientCandidate(
              id: 1,
              name: '王测试',
              gender: '女',
              age: 28,
              phone: '13800000000',
            ),
            PatientCandidate(
              id: 2,
              name: '王测试',
              gender: '男',
              age: 40,
              address: '东城',
            ),
          ], '有多位同名患者'),
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    final patient = many.items.first;
    expect(patient.action, DraftAction.choose);
    final candidates = patient.fields['candidates'] as List;
    expect(candidates, hasLength(2));
    expect(candidates[0], containsPair('address', '未填写'));
    expect(candidates[0], containsPair('phone', '13800000000'));
    expect(candidates[1], containsPair('phone', '未填写'));
    expect(candidates[1], containsPair('address', '东城'));
    expect(
      many.items.singleWhere((item) => item.kind == 'charge').action,
      DraftAction.incomplete,
    );
    final plan = planSubmit(
      many,
      shownVersion: many.version,
      displayed: true,
      partial: false,
    );
    expect(plan.allowed, isFalse);

    final conflict = matchPatients(
      name: '王测试',
      phone: '13900000000',
      address: null,
      sameName: [
        const PatientCandidate(
          id: 1,
          name: '王测试',
          gender: '女',
          age: 28,
          phone: '13800000000',
        ),
      ],
    );
    expect(conflict.kind, MatchKind.conflict);
  });

  test('只选预约或财务遇到新患者时不建患者', () {
    final row = _row(
      1,
      name: '新患者',
      gender: '男',
      ageText: '30',
      visitDate: '2026-10-19',
      appointmentDate: '2026-10-20',
      appointmentItem: '初诊',
      visitItem: '检查',
      receivableText: '0',
      receivedText: '0',
    );
    final draft = buildPatientDraft(
      scoped: ScopedRows(
        included: [row],
        missingDate: const [],
        startChoices: const [],
      ),
      scopes: const {AiScope.appointment, AiScope.finance},
      visitScope: VisitScope(anchorDate: today),
      matchOf: _none,
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    final patient = draft.items.singleWhere((item) => item.kind == 'patient');
    expect(patient.action, DraftAction.incomplete);
    expect(patient.fields['patientId'], isNull);
    expect(patient.blockReason, contains('新建包含患者录入'));
    expect(
      draft.items.where((item) => item.action == DraftAction.create),
      isEmpty,
    );
  });

  test('只写一个金额时另一个留空按 0，模糊牙位不能伪造', () {
    final blank = _row(
      1,
      name: '王测试',
      gender: '男',
      ageText: '1',
      visitDate: '2026-10-19',
      visitItem: '检查',
      receivableText: '',
      receivedText: '0',
    );
    final zero = _row(
      2,
      name: '王测试',
      gender: '男',
      ageText: '1',
      visitDate: '2026-10-19',
      visitItem: '检查',
      receivableText: '0',
      receivedText: '0',
    );
    final fuzzy = _row(
      3,
      name: '王测试',
      gender: '男',
      ageText: '1',
      visitDate: '2026-10-19',
      tooth: const ToothCross(uncertain: true),
    );
    final draft = buildPatientDraft(
      scoped: ScopedRows(
        included: [blank, zero, fuzzy],
        missingDate: const [],
        startChoices: const [],
      ),
      scopes: const {AiScope.patient, AiScope.finance},
      visitScope: VisitScope(anchorDate: today),
      matchOf: _none,
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    final charges = draft.items.where((item) => item.kind == 'charge').toList();
    expect(charges.first.action, DraftAction.incomplete);
    expect(charges.first.fields['receivableBlank'], isTrue);
    expect(charges.first.fields['itemPrice'], 0);
    expect(charges.first.blockReason, contains('支付方式'));
    expect(charges[1].fields['itemPrice'], 0);
    expect(charges[1].fields['totalPrice'], 0);
    expect(
      draft.items.singleWhere((item) => item.kind == 'tooth').action,
      DraftAction.incomplete,
    );
    expect(
      newPatientFieldError(name: '王测试', gender: '男', ageText: '', phone: null),
      isNull,
    );
  });

  test('聊天改金额后即使同一句要求提交，也先停在新版本', () {
    final draft = EntryDraft(
      version: 2,
      mode: AiSessionMode.patient,
      scopes: const {AiScope.finance},
      items: [
        DraftItem(
          id: 'charge-1',
          label: '收费 1',
          kind: 'charge',
          action: DraftAction.create,
          source: 'img 第 1 行',
          fields: {
            'itemName': '补牙',
            'itemPrice': 1200,
            'totalPrice': 1000,
            'quantity': 1,
          },
        ),
      ],
    );
    final outcome = applyDraftCommand(draft, '收费 1 实收改为 800，确认录入');
    expect(outcome.changed, isTrue);
    expect(outcome.asksSubmit, isFalse);
    expect(draft.version, 3);
    expect(draft.displayed, isFalse);
    expect(draft.byLabel('收费 1')!.fields['totalPrice'], 800);
    final stale = planSubmit(
      draft,
      shownVersion: 2,
      displayed: true,
      partial: false,
    );
    expect(stale.allowed, isFalse);
    draft.displayed = true;
    final current = planSubmit(
      draft,
      shownVersion: 3,
      displayed: true,
      partial: false,
    );
    expect(current.allowed, isTrue);
    expect(applyDraftCommand(draft, '好的').asksSubmit, isFalse);
  });

  test('部分可提交时，未选择患者的同组收费不进入提交', () {
    final draft = EntryDraft(
      version: 1,
      displayed: true,
      mode: AiSessionMode.patient,
      scopes: const {AiScope.patient, AiScope.finance},
      items: [
        DraftItem(
          id: 'p1',
          label: '患者 1',
          kind: 'patient',
          action: DraftAction.choose,
          source: 'a',
          fields: {},
          groupKey: 'group-1',
          blockReason: '待选择',
        ),
        DraftItem(
          id: 'c1',
          label: '收费 1',
          kind: 'charge',
          action: DraftAction.create,
          source: 'a',
          fields: {},
          groupKey: 'group-1',
        ),
        DraftItem(
          id: 'p2',
          label: '患者 2',
          kind: 'patient',
          action: DraftAction.exists,
          source: 'b',
          fields: {'patientId': 9},
          groupKey: 'group-2',
        ),
        DraftItem(
          id: 'c2',
          label: '收费 2',
          kind: 'charge',
          action: DraftAction.create,
          source: 'b',
          fields: {'patientId': 9},
          groupKey: 'group-2',
        ),
      ],
    );
    expect(
      planSubmit(
        draft,
        shownVersion: 1,
        displayed: true,
        partial: false,
      ).allowed,
      isFalse,
    );
    final partial = planSubmit(
      draft,
      shownVersion: 1,
      displayed: true,
      partial: true,
    );
    expect(partial.allowed, isTrue);
    expect(partial.ready.map((item) => item.label), ['患者 2', '收费 2']);
    expect(
      partial.held.map((item) => item.label),
      containsAll(['患者 1', '收费 1']),
    );
  });

  test('同日并列金额不猜测先后', () {
    final hits = latestSameDayCharges([
      ChargeHit(
        patientName: '乙',
        recordNumber: '2',
        amount: 1000,
        chargeDate: DateTime(2026, 10, 19),
        itemName: '补牙',
      ),
      ChargeHit(
        patientName: '甲',
        recordNumber: '1',
        amount: 1000,
        chargeDate: DateTime(2026, 10, 19, 18),
        itemName: '检查',
      ),
      ChargeHit(
        patientName: '丙',
        recordNumber: '3',
        amount: 1000,
        chargeDate: DateTime(2026, 10, 18),
        itemName: '旧',
      ),
    ], 1000);
    expect(hits.map((hit) => hit.patientName).toSet(), {'甲', '乙'});
    expect(
      describeSyncResult(
        status: 'pending',
        offline: true,
        receiptOutcome: null,
        localApplied: 1,
      ),
      '本地已保存／待同步',
    );
    expect(
      describeSyncResult(
        status: 'acknowledged',
        offline: false,
        receiptOutcome: 'committed',
        localApplied: 1,
      ),
      '主库已确认',
    );
    expect(
      describeSyncResult(
        status: 'rejected',
        offline: false,
        receiptOutcome: null,
        localApplied: 0,
      ),
      '写入失败',
    );
    expect(
      describeSyncResult(
        status: 'acknowledged',
        offline: false,
        receiptOutcome: null,
        localApplied: 1,
      ),
      '结果待核实',
    );
  });
}

PaperRow _row(
  int index, {
  String? name,
  String? gender,
  String? ageText,
  String? phone,
  String? visitDate,
  ToothCross? tooth,
  String? visitItem,
  String? receivableText,
  String? receivedText,
  String? appointmentDate,
  String? appointmentItem,
  String? materialName,
  String? specification,
  String? quantityText,
  String? unit,
  String? unitPriceText,
}) {
  return PaperRow(
    imageId: 'img',
    rowIndex: index,
    name: name,
    gender: gender,
    ageText: ageText,
    phone: phone,
    visitDate: visitDate,
    tooth: tooth,
    visitItem: visitItem,
    receivableText: receivableText,
    receivedText: receivedText,
    appointmentDate: appointmentDate,
    appointmentItem: appointmentItem,
    materialName: materialName,
    specification: specification,
    quantityText: quantityText,
    unit: unit,
    unitPriceText: unitPriceText,
  );
}

PatientMatch _none(PaperRow row) =>
    const PatientMatch(MatchKind.none, [], '没有同名患者');
