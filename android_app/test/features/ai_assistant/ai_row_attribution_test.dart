import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 21);

PaperRow _patient(int index, String name, {String image = 'img-1'}) => PaperRow(
  imageId: image,
  rowIndex: index,
  name: name,
  gender: '男',
  ageText: '56',
  phone: '13703715566',
  visitDate: '2026-10-21',
  tooth: const ToothCross(topLeft: '76', bottomRight: '45'),
  visitItem: '根管治疗',
  receivableText: '800',
  receivedText: '500',
  paymentMethod: '微信',
);

PaperRow _bare(int index, {String image = 'img-1'}) => PaperRow(
  imageId: image,
  rowIndex: index,
  tooth: const ToothCross(bottomLeft: '3'),
  visitItem: '洁牙',
);

EntryDraft _draft(
  List<PaperRow> rows, {
  Map<String, String> choices = const {},
}) {
  final scope = VisitScope(anchorDate: _today, strikeChoices: choices);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: scope),
    scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
    visitScope: scope,
    matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
  );
}

List<DraftItem> _patients(EntryDraft d) =>
    d.items.where((i) => i.kind == 'patient').toList();

void main() {
  group('续行兜底', () {
    test('只有牙位和就诊项目、模型漏标续行的行并入上一位患者', () {
      final draft = _draft([_patient(2, '张建国'), _bare(3)]);
      final patients = _patients(draft);
      expect(patients, hasLength(1));
      expect(patients.single.fields['name'], '张建国');
      expect(patients.single.source, contains('第 3 行'));
      expect(draft.items.where((i) => pendingChecks(i).isNotEmpty), isEmpty);
    });

    test('isBareContinuationRow 只认没有身份信息、有牙位或项目的行', () {
      expect(isBareContinuationRow(_bare(3)), isTrue);
      expect(isBareContinuationRow(_patient(2, '甲')), isFalse);
      expect(
        isBareContinuationRow(
          const PaperRow(imageId: 'img-1', rowIndex: 4, chargeItem: '药费'),
        ),
        isFalse,
      );
    });

    test('页首的无主行不显示成空白患者，给出“无法归属”待处理项', () {
      final draft = _draft([_bare(1), _patient(2, '王晓雨')]);
      final orphan =
          draft.items.where((i) => unattributedRowOf(i) != null).single;
      expect(orphan.fields['name'], isNot('未识别姓名'));
      expect(pendingChecks(orphan), ['unattributed:img-1#1']);
      expect(unattributedRowOf(orphan)!['canMerge'], isFalse);
      expect(checkMessage(orphan, 'unattributed:img-1#1'), contains('无法归属'));
      // 只剩王晓雨一位真正的患者。
      expect(
        _patients(draft).where((i) => unattributedRowOf(i) == null),
        hasLength(1),
      );
    });

    test('连续几行无主行逐行并入上一位', () {
      final rows = [
        _patient(1, '甲'),
        const PaperRow(imageId: 'img-1', rowIndex: 2, visitItem: '空行'),
        _bare(3),
      ];
      // 第 2 行本身也是无主行（只有项目），会被兜底并入甲；第 3 行紧跟第 2 行也并入。
      expect(_patients(_draft(rows)), hasLength(1));
    });

    test('用户选忽略后这一行不再出现；选并入后归到上一位', () {
      final rows = [_patient(1, '甲'), _patient(2, '乙'), _bare(4)];
      final first = _draft(rows);
      final orphan =
          first.items.where((i) => unattributedRowOf(i) != null).single;
      expect(unattributedRowOf(orphan)!['canMerge'], isTrue);
      expect(checkMessage(orphan, 'unattributed:img-1#4'), contains('并入上一位'));

      final ignored = _draft(rows, choices: {'img-1#4': rowFateIgnore});
      expect(ignored.items.where((i) => unattributedRowOf(i) != null), isEmpty);
      expect(_patients(ignored), hasLength(2));

      final merged = _draft(rows, choices: {'img-1#4': rowFateMerge});
      expect(merged.items.where((i) => unattributedRowOf(i) != null), isEmpty);
      final yi = _patients(merged).singleWhere((i) => i.fields['name'] == '乙');
      expect(yi.source, contains('第 4 行'));
    });

    test('整行作废后面的无主行要用户确认，不并到更上面的患者', () {
      const voided = PaperRow(
        imageId: 'img-1',
        rowIndex: 2,
        name: '赵一鸣',
        visitDate: '2026-10-21',
        voided: true,
      );
      final draft = _draft([_patient(1, '甲'), voided, _bare(3)]);
      expect(
        draft.items.any(
          (i) => pendingChecks(i).any((c) => c.startsWith('strikeRow:')),
        ),
        isTrue,
      );
    });
  });

  group('卡片标题行号', () {
    test('单行、跨行、多图', () {
      expect(paperRowsLabel('img-1 第 6 行', ['img-1']), '第6行');
      expect(paperRowsLabel('img-1 第 2 行、img-1 第 3 行', ['img-1']), '第2–3行');
      expect(paperRowsLabel('img-1 第 2 行、img-1 第 5 行', ['img-1']), '第2、5行');
      expect(paperRowsLabel('img-2 第 6 行', ['img-1', 'img-2']), '图2 第6行');
      expect(paperRowsLabel('', ['img-1']), '');
    });
  });

  group('识别提示词', () {
    test('包含牙位象限、续行、作废示例', () {
      expect(paperInstructions, contains('topRight="12"'));
      expect(paperInstructions, contains('bottomLeft="67"、bottomRight="67"'));
      expect(paperInstructions, contains('topLeft="1"、topRight="1"'));
      expect(paperInstructions, contains('topLeft="ED"、topRight="DE"'));
      expect(paperInstructions, contains('bottomLeft="3"'));
      expect(paperInstructions, contains('bottomRight="12567"'));
      expect(paperInstructions, contains('只许数字和字母'));
      expect(paperInstructions, contains('绝不能拆开'));
      expect(paperInstructions, contains('tooth.uncertain=true'));
      expect(paperInstructions, contains('tooth.uncertain=false'));
      expect(paperInstructions, contains('continuesPrevious=true'));
      expect(paperInstructions, contains('voided=true'));
    });
  });

  group('原始输出保存', () {
    test('rawResponses 随会话序列化', () {
      final raw = AiRawResponse(
        at: DateTime(2026, 10, 21, 17, 0),
        label: '首次识别',
        imageIds: const ['img-1'],
        text: '{"rows":[]}',
      );
      final back = AiRawResponse.fromJson(raw.toJson())!;
      expect(back.text, '{"rows":[]}');
      expect(back.imageIds, ['img-1']);
      expect(back.label, '首次识别');
    });
  });
}
