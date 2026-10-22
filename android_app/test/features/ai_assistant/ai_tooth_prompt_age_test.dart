import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/tooth_review.dart';
import 'package:flutter_test/flutter_test.dart';

PaperRow _row(int index, ToothCross tooth, {bool voided = false}) => PaperRow(
  imageId: 'img-1',
  rowIndex: index,
  name: '患者$index',
  visitItem: '补牙',
  voided: voided,
  tooth: tooth,
);

void main() {
  test('提示词含单象限右下示例与物理行号规则，不再要求位置框', () {
    expect(paperInstructions, contains('bottomRight="45"（不能填成 bottomLeft）'));
    expect(paperInstructions, contains('bottomRight="8"'));
    expect(
      paperInstructions,
      contains('topLeft="76"、topRight=""、bottomLeft=""、bottomRight="45"'),
    );
    expect(paperInstructions, contains('空白行和被划掉作废的行也占一个行号'));
    expect(paperInstructions, isNot(contains('bbox')));
    expect(paperSchema().toString(), isNot(contains('bbox')));
  });

  test('旧会话里的 bbox 等字段被忽略，年龄“7岁”规整成 7', () {
    final doc = parseRecognition({
      'rows': [
        {
          'imageId': 'img-1',
          'rowIndex': 1,
          'ageText': '7岁',
          'tooth': {
            'topLeft': '',
            'topRight': '',
            'bottomLeft': '',
            'bottomRight': '8',
            'note': '',
            'uncertain': false,
            'bbox': [0.2, 0.1, 0.3, 0.12],
          },
        },
      ],
    });
    expect(doc.rows.single.tooth!.bottomRight, '8');
    expect(doc.rows.single.ageText, '7');
  });

  test('年龄：7岁、7 岁、全角、周岁都按 7', () {
    expect(parsePaperAge('7岁'), 7);
    expect(parsePaperAge('7 岁'), 7);
    expect(parsePaperAge('７'), 7);
    expect(parsePaperAge('7周岁'), 7);
    expect(parsePaperAge('28'), 28);
    expect(parsePaperAge('七岁'), isNull);
    expect(parsePaperAge(''), isNull);
    expect(
      newPatientFieldError(
        name: '刘小美',
        gender: '女',
        ageText: '7岁',
        phone: null,
      ),
      isNull,
    );
  });

  test('只有一个象限有数字的行提示确认；作废行、范围外的行不提示', () {
    final rows = [
      _row(1, const ToothCross(bottomLeft: '8')),
      _row(2, const ToothCross(topLeft: '1', topRight: '1')),
      _row(3, const ToothCross(topLeft: '5'), voided: true),
      _row(4, const ToothCross(bottomRight: '3')),
    ];
    final flagged = flagLoneQuadrantTeeth(rows, {
      'img-1#1',
      'img-1#2',
      'img-1#3',
    });
    expect(flagged[0].tooth!.checkReason, toothCheckLone);
    expect(toothCheckLone, '只有一个象限有数字，请对照原图确认');
    expect(flagged[1].tooth!.checkReason, isNull);
    expect(flagged[2].tooth!.checkReason, isNull);
    expect(flagged[3].tooth!.checkReason, isNull);
  });

  test('修订沿用确认提示；象限改了或用户说过牙位就去掉', () {
    final before = [
      _row(2, const ToothCross(bottomRight: '45', checkReason: toothCheckLone)),
      _row(5, const ToothCross(bottomLeft: '8', checkReason: toothCheckLone)),
    ];
    final next = [
      _row(2, const ToothCross(bottomRight: '45')),
      _row(5, const ToothCross(bottomRight: '8')),
    ];
    final carried = carryToothReview(before, next);
    expect(carried.first.tooth!.checkReason, toothCheckLone);
    expect(carried.last.tooth!.checkReason, isNull);
    final reviewed = carryToothReview(
      before,
      next,
      reviewed: toothReviewedRefs(next, '患者2的牙位没问题'),
    );
    expect(reviewed.first.tooth!.checkReason, isNull);
    expect(toothReviewedRefs(next, '患者2电话改一下'), isEmpty);
  });
}
