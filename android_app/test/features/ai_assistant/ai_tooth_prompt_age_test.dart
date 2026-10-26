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
    expect(paperInstructions, contains('系统新建患者时默认年龄为 0（表示未填写）'));
    expect(paperInstructions, contains('关联已有患者时保留数据库原年龄'));
    expect(paperSchema().toString(), isNot(contains('bbox')));
    expect(paperInstructions, contains('只许数字和字母'));
    expect(paperInstructions, contains('不要按图片像素的上下左右'));
    expect(paperInstructions, contains('字迹清楚、能分清象限时 tooth.uncertain=false'));
    expect(
      paperInstructions,
      contains(
        'topLeft=""、topRight=""、bottomLeft="21"、bottomRight="12567"、note="胶托排牙"',
      ),
    );
    expect(paperInstructions, contains('绝不能把「补交」读成或改写成「补牙」'));
    expect(paperInstructions, contains('不能抄邻行的 visitItem／tooth'));
    expect(
      paperInstructions,
      contains(
        'topLeft=""、topRight="1"、bottomLeft=""、bottomRight=""、note="隐形义齿"',
      ),
    );
    expect(
      paperInstructions,
      contains(
        'topLeft="7"、topRight=""、bottomLeft=""、bottomRight=""、note="纯钛钢冠"',
      ),
    );
    expect(
      paperInstructions,
      contains('visitItem=null、tooth.note=""、chargeItem 照抄补交欠费原文'),
    );
  });

  test('入库剥掉象限里的逗号和空格，不改数字顺序；note 原样保留', () {
    expect(compactToothQuadrant('2,5,6,7'), '2567');
    expect(compactToothQuadrant('1 2 5 6 7'), '12567');
    expect(compactToothQuadrant('1，2、5'), '125');
    expect(compactToothQuadrant('ED'), 'ED');
    expect(compactToothQuadrant(null), '');

    final fromJson = toothCrossFromJson({
      'topLeft': '1',
      'topRight': '1,2,5,6,7',
      'bottomLeft': '2 1',
      'bottomRight': '',
      'note': '胶托排牙',
    });
    expect(fromJson.topLeft, '1');
    expect(fromJson.topRight, '12567');
    expect(fromJson.bottomLeft, '21');
    expect(fromJson.bottomRight, '');
    expect(fromJson.note, '胶托排牙');

    final doc = parseRecognition({
      'rows': [
        {
          'imageId': 'img-1',
          'rowIndex': 2,
          'tooth': {
            'topLeft': '2',
            'topRight': '1',
            'bottomLeft': '1',
            'bottomRight': '2,5,6,7',
            'note': '隐形义齿',
            'uncertain': true,
          },
        },
      ],
    });
    final tooth = doc.rows.single.tooth!;
    expect(tooth.topLeft, '2');
    expect(tooth.topRight, '1');
    expect(tooth.bottomLeft, '1');
    expect(tooth.bottomRight, '2567');
    expect(tooth.note, '隐形义齿');
    expect(tooth.uncertain, isTrue);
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
