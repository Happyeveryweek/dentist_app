import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 19);

PaperRow _row(
  int index, {
  String? name = '王测试',
  String? gender = '女',
  String? ageText = '30',
  String? visitDate = '2026-10-19',
  ToothCross? tooth,
  String? visitItem,
  String? chargeItem,
  String? receivableText,
  String? receivedText,
  String? paymentMethod,
  String? appointmentDate,
  String? appointmentItem,
  bool continuesPrevious = false,
  List<String> uncertainFields = const [],
}) {
  return PaperRow(
    imageId: 'img',
    rowIndex: index,
    name: name,
    gender: gender,
    ageText: ageText,
    visitDate: visitDate,
    tooth: tooth,
    visitItem: visitItem,
    chargeItem: chargeItem,
    receivableText: receivableText,
    receivedText: receivedText,
    paymentMethod: paymentMethod,
    appointmentDate: appointmentDate,
    appointmentItem: appointmentItem,
    continuesPrevious: continuesPrevious,
    uncertainFields: uncertainFields,
  );
}

PatientMatch _none(PaperRow row) =>
    const PatientMatch(MatchKind.none, [], '没有同名患者');

PatientMatch _existing(PaperRow row) => PatientMatch(MatchKind.unique, [
  PatientCandidate(id: 7, name: row.name!, gender: '女', age: 30, revision: 1),
], '姓名一致且没有身份冲突');

EntryDraft _draft(
  List<PaperRow> rows, {
  Set<AiScope> scopes = const {
    AiScope.patient,
    AiScope.finance,
    AiScope.appointment,
  },
  PatientMatch Function(PaperRow row) matchOf = _none,
  String? Function(int id)? dental,
}) {
  final scope = VisitScope(anchorDate: _today);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: scope),
    scopes: scopes,
    visitScope: scope,
    matchOf: matchOf,
    dentalJsonOf: dental ?? (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
  );
}

List<DraftItem> _kind(EntryDraft draft, String kind) =>
    draft.items.where((item) => item.kind == kind).toList();

void main() {
  group('收费', () {
    test('收费项目优先，其次就诊项目，都空用综合收费', () {
      final draft = _draft([
        _row(
          1,
          chargeItem: '根管治疗',
          visitItem: '补牙',
          receivableText: '300',
          receivedText: '300',
          paymentMethod: '微信',
        ),
        _row(
          2,
          continuesPrevious: true,
          visitItem: '洁牙',
          receivableText: '100',
          receivedText: '100',
          paymentMethod: '现金',
        ),
        _row(
          3,
          continuesPrevious: true,
          receivableText: '50',
          receivedText: '50',
          paymentMethod: '支付宝',
        ),
      ]);
      final charges = _kind(draft, 'charge');
      expect(charges.map((c) => c.fields['itemName']), ['根管治疗', '洁牙', '综合收费']);
      expect(charges.map((c) => c.fields['paymentMethod']), [
        '微信',
        '现金',
        '支付宝',
      ]);
      expect(charges.every((c) => c.action == DraftAction.create), isTrue);
      // 同一患者同一天的多条收费归在同一个患者分组下（提交时挂同一主记录）。
      expect(charges.map((c) => c.groupKey).toSet(), hasLength(1));
    });

    test('支付方式没写要用户确认留空或选择，确认后才可提交', () {
      final draft = _draft([
        _row(1, visitItem: '补牙', receivableText: '200', receivedText: '200'),
      ]);
      final charge = _kind(draft, 'charge').single;
      expect(charge.action, DraftAction.incomplete);
      expect(pendingChecks(charge), ['payment']);
      expect(charge.blocksSubmit, isTrue);

      expect(resolveDraftItem(draft, charge.id, {'payment': ''}), isTrue);
      expect(charge.action, DraftAction.create);
      expect(charge.fields['paymentMethod'], isNull);
      expect(charge.blockReason, '已确认支付方式留空');

      expect(resolveDraftItem(draft, charge.id, {'payment': '微信'}), isTrue);
      expect(charge.fields['paymentMethod'], '微信');
      expect(resolveDraftItem(draft, charge.id, {'payment': '银行卡'}), isFalse);
    });

    test('收费项目换行原样合并，日期不当就诊/收费日期', () {
      final draft = _draft([
        _row(
          1,
          chargeItem: '补缴日期\n2023,11,12',
          receivableText: '100',
          receivedText: '100',
          paymentMethod: '现金',
        ),
      ]);
      final charge = _kind(draft, 'charge').single;
      expect(charge.fields['itemName'], '补缴日期2023,11,12');
      expect(charge.fields['chargeDate'], '2026-10-19');
      expect(pendingChecks(charge), isEmpty);
      expect(charge.action, DraftAction.create);
      expect(mergeChargeItemLines(' 补缴日期 \r\n 2026.11.12 '), '补缴日期2026.11.12');
      expect(mergeChargeItemLines(' \n '), isNull);
    });

    test('日期规范化不改收费项目', () {
      final row = normalizeRowDates(
        _row(1, visitDate: '10.19', chargeItem: '补缴日期2023,11,12'),
        year: 2026,
      );
      expect(row.visitDate, '2026-10-19');
      expect(row.chargeItem, '补缴日期2023,11,12');
    });

    test('收费项目拿不准要用户确认或修改', () {
      final draft = _draft([
        _row(
          1,
          chargeItem: '补缴日期2023,11,1?',
          receivableText: '100',
          receivedText: '100',
          paymentMethod: '微信',
          uncertainFields: const ['chargeItem'],
        ),
      ]);
      final charge = _kind(draft, 'charge').single;
      expect(pendingChecks(charge), ['chargeItem']);
      expect(charge.blocksSubmit, isTrue);
      expect(checkMessage(charge, 'chargeItem'), contains('补缴日期2023,11,1?'));
      expect(resolveDraftItem(draft, charge.id, {'chargeItem': '  '}), isFalse);
      expect(
        resolveDraftItem(draft, charge.id, {'chargeItem': '补缴日期2023,11,12'}),
        isTrue,
      );
      expect(pendingChecks(charge), isEmpty);
      expect(charge.action, DraftAction.create);
      expect(charge.fields['itemName'], '补缴日期2023,11,12');
    });

    test('收费项目确认原样，重建草稿时识别文字变了需重新确认', () {
      PaperRow row(String text) => _row(
        1,
        chargeItem: text,
        receivableText: '100',
        receivedText: '100',
        paymentMethod: '微信',
        uncertainFields: const ['chargeItem'],
      );
      final first = _draft([row('补缴日期')]);
      final charge = _kind(first, 'charge').single;
      expect(
        resolveDraftItem(first, charge.id, {'chargeItem': '补缴日期'}),
        isTrue,
      );
      final same = _kind(_draft([row('补缴日期')]), 'charge').single;
      carryResolution(charge, same);
      expect(pendingChecks(same), isEmpty);
      final changed = _kind(_draft([row('补缴日期2023')]), 'charge').single;
      carryResolution(charge, changed);
      expect(pendingChecks(changed), ['chargeItem']);
    });

    test('提示词写明收费项目换行规则', () {
      expect(paperInstructions, contains('补缴日期2023,11,12'));
      expect(paperInstructions, contains('只有收费项目会换行'));
    });
    test('支付方式看不清（uncertainFields）或写法不认识都按未写处理', () {
      final draft = _draft([
        _row(
          1,
          visitItem: '补牙',
          receivableText: '1',
          receivedText: '1',
          paymentMethod: '微信',
          uncertainFields: const ['paymentMethod'],
        ),
        _row(
          2,
          continuesPrevious: true,
          visitItem: '洁牙',
          receivableText: '1',
          receivedText: '1',
          paymentMethod: '刷卡',
        ),
      ]);
      final charges = _kind(draft, 'charge');
      expect(
        charges.every((c) => pendingChecks(c).contains('payment')),
        isTrue,
      );
      expect(charges[1].fields['paymentRaw'], '刷卡');
      expect(normalizePaperPaymentMethod('微信支付'), '微信');
      expect(normalizePaperPaymentMethod('alipay'), '支付宝');
      expect(normalizePaperPaymentMethod('现金 '), '现金');
      expect(paperPaymentStorage('微信'), 'wechat');
      expect(paperPaymentStorage('支付宝'), 'alipay');
      expect(paperPaymentStorage('现金'), 'cash');
      expect(paperPaymentStorage(null), isNull);
    });

    test('只写应收或只写实收都不拦截，空的一侧按 0 并标记留空', () {
      final draft = _draft([
        _row(1, visitItem: '补牙', receivableText: '500', paymentMethod: '微信'),
        _row(
          2,
          continuesPrevious: true,
          visitItem: '洁牙',
          receivedText: '80',
          paymentMethod: '现金',
        ),
      ]);
      final charges = _kind(draft, 'charge');
      expect(charges[0].action, DraftAction.create);
      expect(charges[0].fields['itemPrice'], 500);
      expect(charges[0].fields['totalPrice'], 0);
      expect(charges[0].fields['receivedBlank'], isTrue);
      expect(charges[1].action, DraftAction.create);
      expect(charges[1].fields['itemPrice'], 0);
      expect(charges[1].fields['receivableBlank'], isTrue);
      expect(charges[1].fields['totalPrice'], 80);
    });

    test('模型写 receivableText 进 uncertainFields 时也会拦截', () {
      final row = _row(
        1,
        visitItem: '补牙',
        receivableText: '5OO',
        receivedText: '500',
        paymentMethod: '微信',
        uncertainFields: const ['receivableText'],
      );
      expect(isUncertainField(row, 'receivable'), isTrue);
      final charge = _kind(_draft([row]), 'charge').single;
      expect(charge.action, DraftAction.incomplete);
      expect(charge.blockReason, contains('金额看不清'));
    });
  });

  group('牙位', () {
    test('十字为空只有就诊项目时，生成只有备注的十字', () {
      final draft = _draft([_row(1, visitItem: '复查')]);
      final tooth = _kind(draft, 'tooth').single;
      final data = jsonDecode(tooth.fields['dentalJson'] as String) as Map;
      expect(data['chart1-note-0'], '复查');
      expect(data['chart1-top-left-0'], '');
      expect(data['chart1-top-right-0'], '');
      expect(tooth.fields['positions'], ['第 1 个十字']);
      expect(tooth.fields['newSlots'], ['0:1']);
    });

    test('当天已有 3 个十字时新行被拦截，用户可替换或不录入', () {
      final existing = jsonEncode({
        'date-0': '2026-10-19',
        'chart1-top-left-0': '1',
        'chart2-top-left-0': '2',
        'chart3-top-left-0': '3',
      });
      final draft = _draft(
        [_row(1, tooth: const ToothCross(topRight: '45'), visitItem: '拔牙')],
        matchOf: _existing,
        dental: (_) => existing,
      );
      final tooth = _kind(draft, 'tooth').single;
      expect(tooth.action, DraftAction.incomplete);
      expect(pendingChecks(tooth), ['toothOverflow']);
      final unresolved =
          jsonDecode(tooth.fields['dentalJson'] as String) as Map;
      expect(unresolved.containsKey('date-1'), isFalse);
      expect((tooth.fields['occupied'] as List).length, 3);

      resolveDraftItem(draft, tooth.id, {
        'overflow': {'0': '0:2'},
      });
      expect(tooth.action, DraftAction.append);
      final replaced = jsonDecode(tooth.fields['dentalJson'] as String) as Map;
      expect(replaced['chart2-top-right-0'], '45');
      expect(replaced['chart2-note-0'], '拔牙');
      expect(replaced['chart1-top-left-0'], '1');

      final skipDraft = _draft(
        [_row(1, tooth: const ToothCross(topRight: '45'))],
        matchOf: _existing,
        dental: (_) => existing,
      );
      final skipped = _kind(skipDraft, 'tooth').single;
      resolveDraftItem(skipDraft, skipped.id, {
        'overflow': {'0': 'skip'},
      });
      expect(skipped.skipped, isTrue);
      expect(skipped.blocksSubmit, isFalse);
    });
  });

  group('预约', () {
    test('预约统一 09:10，牙位取本行十字', () {
      final draft = _draft([
        _row(
          1,
          tooth: const ToothCross(bottomLeft: '6'),
          visitItem: '补牙',
          appointmentDate: '2026-10-26',
          appointmentItem: '复查',
        ),
      ]);
      final appointment = _kind(draft, 'appointment').single;
      expect(appointment.fields['time'], '09:10');
      expect((appointment.fields['tooth'] as Map)['bottomLeft'], '6');
      expect(appointment.action, DraftAction.create);
      expect(appointmentDefaultHour, 9);
      expect(appointmentDefaultMinute, 10);
    });

    test('有预约项目没日期时拦截，补日期后放行', () {
      final draft = _draft([_row(1, appointmentItem: '取模')]);
      final appointment = _kind(draft, 'appointment').single;
      expect(appointment.action, DraftAction.incomplete);
      expect(pendingChecks(appointment), ['appointmentDate']);
      expect(resolveDraftItem(draft, appointment.id, {'date': 'bad'}), isFalse);
      expect(
        resolveDraftItem(draft, appointment.id, {'date': '2026-11-02'}),
        isTrue,
      );
      expect(appointment.fields['date'], '2026-11-02');
      expect(appointment.action, DraftAction.create);
    });
  });

  group('患者核实', () {
    test('新患者带就诊日期作为初诊日期', () {
      final draft = _draft([_row(1, visitItem: '补牙')]);
      final patient = _kind(draft, 'patient').single;
      expect(patient.action, DraftAction.create);
      expect(patient.fields['visitDate'], '2026-10-19');
    });

    test('只写基础名时列出加编号的相近患者', () {
      const numbered = PatientCandidate(
        id: 2,
        name: '王测试1',
        gender: '女',
        age: 30,
      );
      const prefixed = PatientCandidate(
        id: 3,
        name: '2王测试',
        gender: '女',
        age: 31,
      );
      const bracket = PatientCandidate(
        id: 5,
        name: '王测试（2）',
        gender: '女',
        age: 31,
      );
      const other = PatientCandidate(id: 4, name: '王测', gender: '男', age: 40);
      final match = matchPatients(
        name: '王测试',
        sameName: const [],
        similarNames: const [numbered, prefixed, bracket, other],
      );
      expect(match.kind, MatchKind.many);
      expect(match.candidates.map((c) => c.id), [2, 3, 5]);

      final draft = _draft([_row(1, visitItem: '补牙')], matchOf: (_) => match);
      final patient = _kind(draft, 'patient').single;
      expect(patient.action, DraftAction.choose);
      final candidates = patient.fields['candidates'] as List;
      expect(candidates.map((c) => (c as Map)['similar']), [true, true, true]);

      expect(isSimilarPatientName('王测试', '王测'), isFalse);
      expect(isSimilarPatientName('王测试', '王测试'), isFalse);
      expect(isSimilarPatientName('测试1', '测试2'), isFalse);
      expect(isSimilarPatientName('测试1', '测试'), isFalse);
      expect(isSimilarPatientName('测试', '测试12'), isTrue);
      expect(isSimilarPatientName('测试', '测试A'), isFalse);
    });

    test('唯一同名直接关联，不列相近患者', () {
      const exact = PatientCandidate(
        id: 30,
        name: '测试1',
        gender: '男',
        age: 0,
        phone: '',
        address: '测试1',
      );
      const others = [
        PatientCandidate(id: 31, name: '测试2', gender: '男', age: 0),
        PatientCandidate(id: 32, name: '测试3', gender: '男', age: 0),
        PatientCandidate(id: 35, name: '测试5', gender: '男', age: 0),
      ];
      final match = matchPatients(
        name: '测试1',
        phone: '13800000000',
        address: '北京',
        sameName: const [exact],
        similarNames: others,
      );
      expect(match.kind, MatchKind.unique);
      expect(match.candidates.map((c) => c.id), [30]);
      final draft = _draft([_row(1, visitItem: '补牙')], matchOf: (_) => match);
      final patient = _kind(draft, 'patient').single;
      expect(patient.action, isNot(DraftAction.choose));
      expect(patient.fields['patientId'], 30);
    });

    test('唯一同名但电话真实冲突时仍关联，只给提示', () {
      const exact = PatientCandidate(
        id: 1,
        name: '王测试',
        gender: '女',
        age: 30,
        phone: '13800000000',
      );
      final match = matchPatients(
        name: '王测试',
        phone: '13900000000',
        sameName: const [exact],
      );
      expect(match.kind, MatchKind.conflict);
      final draft = _draft([_row(1, visitItem: '补牙')], matchOf: (_) => match);
      final patient = _kind(draft, 'patient').single;
      expect(patient.action, isNot(DraftAction.choose));
      expect(patient.fields['patientId'], 1);
      expect(patient.fields['matchNotice'], isNotNull);
    });

    test('多位同名仍需选择，基础名有同名时也算精确', () {
      const a = PatientCandidate(id: 1, name: '测试', gender: '女', age: 30);
      const b = PatientCandidate(id: 2, name: '测试', gender: '男', age: 40);
      final many = matchPatients(name: '测试', sameName: const [a, b]);
      expect(many.kind, MatchKind.many);
      expect(many.candidates.map((c) => c.id), [1, 2]);
    });
  });
  test('重建草稿时沿用用户已做的处理', () {
    final rows = [
      _row(1, visitItem: '补牙', receivableText: '1', receivedText: '1'),
    ];
    final first = _draft(rows);
    final charge = _kind(first, 'charge').single;
    resolveDraftItem(first, charge.id, {'payment': '现金'});
    final rebuilt = _draft(rows);
    final next = _kind(rebuilt, 'charge').single;
    expect(next.action, DraftAction.incomplete);
    carryResolution(charge, next);
    expect(next.action, DraftAction.create);
    expect(next.fields['paymentMethod'], '现金');
  });

  test('结果页只统计真正写入的条目', () {
    final draft = _draft([
      _row(
        1,
        visitItem: '补牙',
        receivableText: '1',
        receivedText: '1',
        paymentMethod: '微信',
      ),
      _row(
        2,
        continuesPrevious: true,
        visitItem: '洁牙',
        receivableText: '1',
        receivedText: '1',
        paymentMethod: '微信',
      ),
    ]);
    _kind(draft, 'charge')[1].skipped = true;
    final results = [
      '患者 1：本地已保存／待同步。患者编号 9',
      '收费 1：主库已确认。财务主记录 3',
      '收费 2：未提交。跳过',
    ];
    expect(writtenCount(draft, results, 'patient'), 1);
    expect(writtenCount(draft, results, 'charge'), 1);
    for (final item in draft.items) {
      item.skipped = true;
      item.action = DraftAction.skip;
    }
    expect(writtenCount(draft, [...results, ...results], 'patient'), 1);
    expect(writtenCount(draft, [...results, ...results], 'charge'), 1);
    expect(writtenCount(draft, ['收费 1：写入失败。x'], 'charge'), 0);
  });

  test('识别结构、提示词包含收费项目和支付方式', () {
    final doc = parseRecognition({
      'rows': [
        {
          'imageId': 'img',
          'rowIndex': 1,
          'chargeItem': '根管 治疗',
          'paymentMethod': '支付宝',
        },
      ],
    });
    expect(doc.rows.single.chargeItem, '根管 治疗');
    expect(doc.rows.single.paymentMethod, '支付宝');
    final rowSchema =
        ((paperSchema()['properties'] as Map)['rows'] as Map)['items'] as Map;
    expect(
      (rowSchema['required'] as List),
      containsAll(['chargeItem', 'paymentMethod']),
    );
    expect(paperInstructions, contains('13 列'));
    expect(paperInstructions, contains('09:10'));
    expect(paperInstructions, contains('continuesPrevious'));
    expect(paperInstructions, contains('从左到右'));
  });

  group('同名唯一但资料冲突', () {
    PaperRow paper({String? phone, String? address, String? age = '30'}) =>
        PaperRow(
          imageId: 'img',
          rowIndex: 1,
          name: '测试1',
          gender: '女',
          ageText: age,
          phone: phone,
          address: address,
          visitDate: '2026-10-19',
        );
    PatientMatch Function(PaperRow) match({
      String? phone,
      String? address,
      int age = 30,
    }) =>
        (row) => PatientMatch(MatchKind.unique, [
          PatientCandidate(
            id: 7,
            name: '测试1',
            gender: '女',
            age: age,
            phone: phone,
            address: address,
            revision: 1,
          ),
        ], '姓名一致');

    test('库里和纸上都有且不同：不拦截，默认保留旧值，可逐项改用新值', () {
      final draft = _draft([
        paper(phone: '13900000002', address: '纸上地址'),
      ], matchOf: match(phone: '13900000001', address: '库里地址'));
      final head = _kind(draft, 'patient').single;
      expect(head.blocksSubmit, isFalse);
      expect(pendingChecks(head), isEmpty);
      expect(head.action, DraftAction.exists, reason: '默认全部保留 = 不写患者资料');
      expect(keepsDbValue(head, 'phone'), isTrue);
      expect(keepsDbValue(head, 'address'), isTrue);
      final conflicts = head.fields['conflicts'] as List;
      expect(conflicts.map((c) => (c as Map)['key']), ['phone', 'address']);
      expect(
        resolveDraftItem(draft, head.id, {
          'fields': {'phone': 'db'},
        }),
        isTrue,
      );
      expect(head.blocksSubmit, isFalse);
      resolveDraftItem(draft, head.id, {
        'fields': {'address': 'paper'},
      });
      expect(pendingChecks(head), isEmpty);
      expect(head.action, DraftAction.update);
      expect(keepsDbValue(head, 'phone'), isTrue);
      expect(keepsDbValue(head, 'address'), isFalse);
    });

    test('全部保留库里值且没有可补字段：不更新患者', () {
      final draft = _draft([
        paper(phone: '13900000002'),
      ], matchOf: match(phone: '13900000001'));
      final head = _kind(draft, 'patient').single;
      resolveDraftItem(draft, head.id, {
        'fields': {'phone': 'db'},
      });
      expect(head.action, DraftAction.exists);
      expect(head.blocksSubmit, isFalse);
    });

    test('库里为空不算冲突，直接由纸面补上', () {
      final draft = _draft([
        paper(phone: '13900000002', address: '纸上地址', age: '35'),
      ], matchOf: match(age: 0));
      final head = _kind(draft, 'patient').single;
      expect(head.fields['conflicts'], isEmpty);
      expect(head.fields['fills'], containsAll(['phone', 'address', 'age']));
      expect(head.action, DraftAction.update);
      expect(pendingChecks(head), isEmpty);
    });

    test('非法选择值被拒绝', () {
      final draft = _draft([
        paper(phone: '13900000002'),
      ], matchOf: match(phone: '13900000001'));
      final head = _kind(draft, 'patient').single;
      expect(
        resolveDraftItem(draft, head.id, {
          'fields': {'phone': 'x'},
        }),
        isFalse,
      );
    });
  });

  test('预约只带同一行的牙位：李明远 6 号种植一期带牙位，21 号拍片行无预约不带', () {
    final draft = _draft([
      _row(
        1,
        name: '李明远',
        gender: '男',
        tooth: const ToothCross(bottomLeft: '6'),
        visitItem: '种植一期',
        appointmentDate: '2026-10-26',
        appointmentItem: '种植一期',
      ),
      _row(
        2,
        name: '李明远',
        gender: '男',
        tooth: const ToothCross(topRight: '21'),
        visitItem: '拍片',
      ),
      _row(
        3,
        name: '赵无牙',
        appointmentDate: '2026-10-27',
        appointmentItem: '复查',
      ),
    ]);
    final appointments = [
      for (final item in draft.items)
        if (item.kind == 'appointment') item,
    ];
    expect(appointments, hasLength(2));
    final li = appointments.first;
    expect(li.fields['item'], '种植一期');
    final tooth = li.fields['tooth'] as Map;
    expect(tooth['bottomLeft'], '6');
    expect(tooth['topRight'], anyOf(isNull, isEmpty));
    final json = jsonDecode(appointmentTreatmentJson(li)) as Map;
    expect(json['teethData'], [
      {'topLeft': '', 'topRight': '', 'bottomLeft': '6', 'bottomRight': ''},
    ]);
    expect(
      jsonDecode(appointmentTreatmentJson(appointments.last))['teethData'],
      isEmpty,
    );
  });

  test('预约行牙位说明：沿用同一行的日期、就诊项目和牙位；续行不串行；无牙位返回空', () {
    final draft = _draft([
      _row(
        3,
        name: '李明远',
        gender: '男',
        visitDate: '2026-10-19',
        tooth: const ToothCross(bottomLeft: '6'),
        visitItem: '种植咨询',
        appointmentDate: '2026-11-03',
        appointmentItem: '种植一期',
      ),
      _row(
        4,
        name: null,
        gender: null,
        ageText: null,
        visitDate: null,
        tooth: const ToothCross(topRight: '21'),
        visitItem: '拍片',
        continuesPrevious: true,
      ),
      _row(
        5,
        name: '赵无牙',
        appointmentDate: '2026-10-27',
        appointmentItem: '复查',
      ),
    ]);
    final appointments = [
      for (final item in draft.items)
        if (item.kind == 'appointment') item,
    ];
    expect(appointments, hasLength(2));
    expect(appointmentToothLine(appointments.first), '牙位 左下6（沿用 10-19 种植咨询）');
    expect(appointmentToothLine(appointments.last), isNull);
    expect(toothCrossText({'topLeft': '21', 'bottomRight': '6'}), '左上21、右下6');
    // 旧会话里没有来源字段：只显示牙位。
    final legacy = DraftItem(
      id: 'a',
      label: '预约 9',
      kind: 'appointment',
      action: DraftAction.create,
      source: 'img 第 1 行',
      fields: {
        'tooth': {'bottomLeft': '6'},
      },
    );
    expect(appointmentToothLine(legacy), '牙位 左下6');
  });
}
