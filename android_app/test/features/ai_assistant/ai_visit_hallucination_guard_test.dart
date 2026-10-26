import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:flutter_test/flutter_test.dart';

PaperRow _row({
  String? visitItem,
  String? chargeItem,
  String rawText = '',
  String? receivedText,
  String? receivableText,
  String? paymentMethod,
  ToothCross? tooth,
  String? name = '姜女',
  String? gender = '女',
  String? ageText,
  String? visitDate = '2026-10-11',
}) => PaperRow(
  imageId: 'img-1',
  rowIndex: 6,
  rawText: rawText,
  name: name,
  gender: gender,
  ageText: ageText,
  visitDate: visitDate,
  visitItem: visitItem,
  chargeItem: chargeItem,
  receivedText: receivedText,
  receivableText: receivableText,
  paymentMethod: paymentMethod,
  tooth: tooth,
);

PatientMatch _none(PaperRow row) =>
    const PatientMatch(MatchKind.none, [], '没有同名患者');

void main() {
  final today = DateTime(2026, 10, 24);

  test('提示词禁止把补交写成补牙，并含本页 few-shot', () {
    expect(paperInstructions, contains('绝不能把「补交」读成或改写成「补牙」'));
    expect(paperInstructions, contains('补交20240925欠费'));
    expect(
      paperInstructions,
      contains('bottomLeft="21"、bottomRight="12567"、note="胶托排牙"'),
    );
    expect(
      paperInstructions,
      isNot(
        contains(
          'topLeft="1"、topRight="12567"、bottomLeft="21"、bottomRight=""、note="胶托排牙"',
        ),
      ),
    );
    expect(paperInstructions, contains('不能抄邻行的 visitItem／tooth'));
  });

  test('补交欠费行：模型填的补牙被清除，不进牙位备注', () {
    final row = _row(
      visitItem: '补牙',
      chargeItem: '补交20240925欠费',
      receivedText: '150',
      paymentMethod: '现金',
      tooth: const ToothCross(
        topLeft: '',
        topRight: '',
        bottomLeft: '',
        bottomRight: '',
        note: '补牙',
      ),
    );
    expect(looksLikeHallucinatedVisitItem(row), isTrue);
    final cleared = clearHallucinatedVisitItem(row);
    expect(cleared.visitItem, isNull);
    expect(cleared.tooth, isNull);
    expect(cleared.uncertainFields, contains('visitItem'));
    expect(cleared.chargeItem, '补交20240925欠费');
  });

  test('空就诊 + 补交欠费：草稿不建空牙位，收费名用收费项目而非补牙', () {
    final scoped = applyVisitScope(
      rows: [
        _row(
          visitItem: '补牙',
          chargeItem: '补交20240925欠费',
          receivedText: '150',
          paymentMethod: '现金',
          tooth: const ToothCross(
            topLeft: '',
            topRight: '',
            bottomLeft: '',
            bottomRight: '',
            note: '补牙',
          ),
        ),
      ],
      scope: VisitScope(anchorDate: today, allDates: true),
    );
    expect(scoped.included, hasLength(1));
    expect(scoped.included.single.visitItem, isNull);
    expect(scoped.included.single.tooth, isNull);

    final draft = buildPatientDraft(
      scoped: scoped,
      scopes: const {AiScope.patient, AiScope.finance},
      visitScope: VisitScope(anchorDate: today, allDates: true),
      matchOf: _none,
      dentalJsonOf: (_) => null,
      existingCharges: const [],
      existingAppointments: const [],
    );
    expect(draft.items.where((i) => i.kind == 'tooth'), isEmpty);
    final charge = draft.items.singleWhere((i) => i.kind == 'charge');
    expect(charge.fields['itemName'], '补交20240925欠费');
    expect(charge.fields['itemName'], isNot('补牙'));
    expect(charge.fields['itemName'], isNot(defaultChargeItemName));
  });

  test('真实就诊项目胶托排牙不被误清', () {
    final row = _row(
      name: '张中林',
      gender: '男',
      ageText: '79',
      visitDate: '2026-10-08',
      visitItem: '胶托排牙',
      receivedText: '500',
      paymentMethod: '微信',
      tooth: const ToothCross(
        topLeft: '',
        topRight: '',
        bottomLeft: '21',
        bottomRight: '12567',
        note: '胶托排牙',
      ),
    );
    expect(looksLikeHallucinatedVisitItem(row), isFalse);
    expect(clearHallucinatedVisitItem(row).visitItem, '胶托排牙');
  });

  test('收费项目就是补牙时保留', () {
    final row = _row(
      visitItem: '补牙',
      chargeItem: '补牙',
      receivedText: '200',
      paymentMethod: '微信',
    );
    expect(looksLikeHallucinatedVisitItem(row), isFalse);
  });
}
