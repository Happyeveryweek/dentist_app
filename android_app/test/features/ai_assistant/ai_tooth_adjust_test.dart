import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/tooth_review.dart';
import 'package:dentist_app/features/ai_assistant/widgets/tooth_adjust_sheet.dart';
import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ToothAdjustCross _cross({
  String ref = 'img-1#2',
  String tl = '',
  String tr = '',
  String bl = '',
  String br = '',
}) => ToothAdjustCross(
  ref: ref,
  rowLabel: '第2行',
  teeth: {
    DentalQuadrant.topLeft: tl,
    DentalQuadrant.topRight: tr,
    DentalQuadrant.bottomLeft: bl,
    DentalQuadrant.bottomRight: br,
  },
  needsCheck: true,
);

PaperRow _row(int index, ToothCross tooth) => PaperRow(
  imageId: 'img-1',
  rowIndex: index,
  name: '张建国',
  visitItem: '根管治疗',
  tooth: tooth,
);

void main() {
  group('调整牙位暂存', () {
    test('默认选中第一个有字的象限；移到空象限', () {
      final d = ToothAdjustDraft([_cross(bl: '45')]);
      expect(d.selected, DentalQuadrant.bottomLeft);
      expect(d.moveNeedsConfirm(DentalQuadrant.bottomRight), isFalse);
      d.moveTo(DentalQuadrant.bottomRight);
      expect(d.text(DentalQuadrant.bottomLeft), '');
      expect(d.text(DentalQuadrant.bottomRight), '45');
      expect(d.selected, DentalQuadrant.bottomRight);
      expect(d.cross.changed, isTrue);
      expect(d.result()['img-1#2'], {
        'topLeft': '',
        'topRight': '',
        'bottomLeft': '',
        'bottomRight': '45',
      });
    });

    test('移到有内容的象限需确认，合并后去重排序', () {
      final d = ToothAdjustDraft([_cross(bl: '45', br: '6')]);
      d.selected = DentalQuadrant.bottomLeft;
      expect(d.moveNeedsConfirm(DentalQuadrant.bottomRight), isTrue);
      expect(d.mergedText(DentalQuadrant.bottomRight), '456');
      d.moveTo(DentalQuadrant.bottomRight);
      expect(d.text(DentalQuadrant.bottomRight), '456');
      expect(d.text(DentalQuadrant.bottomLeft), '');
    });

    test('点选恒牙、乳牙与清空', () {
      final d = ToothAdjustDraft([_cross()]);
      d.selected = DentalQuadrant.bottomRight;
      d.toggleDigit(5);
      d.toggleDigit(4);
      expect(d.text(DentalQuadrant.bottomRight), '45');
      d.toggleDigit(5);
      expect(d.text(DentalQuadrant.bottomRight), '4');
      d.selected = DentalQuadrant.topLeft;
      d.toggleDigit(1);
      d.toggleDigit(2);
      expect(d.text(DentalQuadrant.topLeft), '21'); // 左侧 8→1
      d.selected = DentalQuadrant.topRight;
      d.toggleLetter('D');
      d.toggleLetter('E');
      expect(d.text(DentalQuadrant.topRight), 'DE');
      d.clearSelected();
      expect(d.text(DentalQuadrant.topRight), '');
    });

    test('多个十字分别编辑', () {
      final d = ToothAdjustDraft([
        _cross(ref: 'img-1#2', tl: '76'),
        _cross(ref: 'img-1#3', bl: '3'),
      ]);
      d.selectCross(1);
      d.selected = DentalQuadrant.bottomLeft;
      d.moveTo(DentalQuadrant.bottomRight);
      final result = d.result();
      expect(result['img-1#2']!['topLeft'], '76');
      expect(result['img-1#3']!['bottomRight'], '3');
      expect(result['img-1#3']!['bottomLeft'], '');
    });
  });

  group('写回识别行', () {
    test('保存：写入象限并清掉确认提示', () {
      final rows = [
        _row(
          2,
          const ToothCross(
            topLeft: '76',
            bottomRight: '45',
            uncertain: true,
            checkReason: toothCheckLone,
          ),
        ),
        _row(3, const ToothCross(bottomLeft: '3', checkReason: toothCheckLone)),
      ];
      final next = applyToothEdits(rows, {
        'img-1#2': {
          'topLeft': '76',
          'topRight': '',
          'bottomLeft': '45',
          'bottomRight': '',
        },
      });
      final tooth = next.first.tooth!;
      expect(tooth.bottomLeft, '45');
      expect(tooth.bottomRight, '');
      expect(tooth.needsCheck, isFalse);
      expect(next.last.tooth!.checkReason, toothCheckLone);
    });

    test('确认无误：只清指定行，象限不变', () {
      final rows = [
        _row(5, const ToothCross(bottomLeft: '8', checkReason: toothCheckLone)),
        _row(6, const ToothCross(topLeft: '5', uncertain: true)),
      ];
      final next = confirmToothRows(rows, {'img-1#5', 'img-1#6'});
      expect(next.first.tooth!.needsCheck, isFalse);
      expect(next.first.tooth!.bottomLeft, '8');
      expect(next.last.tooth!.needsCheck, isFalse);
      final partial = confirmToothRows(rows, {'img-1#5'});
      expect(partial.last.tooth!.needsCheck, isTrue);
    });
  });

  testWidgets('调整页：移到右下后保存返回结果', (tester) async {
    Map<String, Map<String, String>>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await ToothAdjustSheet.show(
                      context,
                      title: '患者 2 · 第2行  张建国',
                      draft: ToothAdjustDraft([
                        ToothAdjustCross(
                          ref: 'img-1#2',
                          rowLabel: '第2行',
                          teeth: {
                            DentalQuadrant.topLeft: '76',
                            DentalQuadrant.topRight: '',
                            DentalQuadrant.bottomLeft: '45',
                            DentalQuadrant.bottomRight: '',
                          },
                          needsCheck: true,
                        ),
                      ]),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
        ),
      ),
    );
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('调整牙位'), findsOneWidget);
    expect(find.text('点象限选中后编辑 · 已选：左上'), findsOneWidget);
    expect(find.text('无裁剪图'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-bottomLeft')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移到右下').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-save')));
    await tester.pumpAndSettle();
    expect(saved!['img-1#2']!['bottomRight'], '45');
    expect(saved!['img-1#2']!['bottomLeft'], '');
  });
}
