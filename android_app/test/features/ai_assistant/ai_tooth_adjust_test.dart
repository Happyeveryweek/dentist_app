import 'dart:convert';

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
  String? note,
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
  note: note,
);

PaperRow _row(int index, ToothCross tooth) => PaperRow(
  imageId: 'img-1',
  rowIndex: index,
  name: '张建国',
  visitItem: '根管治疗',
  tooth: tooth,
);

void main() {
  test('编辑与草稿共用续行日期，保留独立收费日期和原始识别，不补当天', () {
    const first = PaperRow(
      imageId: 'img',
      rowIndex: 3,
      name: '患者甲',
      visitDate: '2026-10-27',
      tooth: ToothCross(topLeft: '5'),
    );
    for (final explicit in [true, false]) {
      final next = PaperRow(
        imageId: 'img',
        rowIndex: 4,
        continuesPrevious: explicit,
        tooth: const ToothCross(bottomLeft: '5'),
        chargeDate: '2026-11-05',
      );
      final rows = inheritPatientContinuations([first, next]);
      expect(rows.last.visitDate, '2026-10-27');
      expect(rows.last.name, '患者甲');
      expect(rows.last.chargeDate, '2026-11-05');
      expect(next.visitDate, isNull);
      expect(next.name, isNull);
    }
    final dated = inheritPatientContinuations([
      first,
      const PaperRow(
        imageId: 'img',
        rowIndex: 4,
        continuesPrevious: true,
        visitDate: '2026-11-06',
      ),
    ]);
    expect(dated.last.visitDate, '2026-11-06');
    final missing = inheritPatientContinuations([
      const PaperRow(imageId: 'img', rowIndex: 3, name: '患者甲'),
      const PaperRow(imageId: 'img', rowIndex: 4, continuesPrevious: true),
    ]);
    expect(missing.every((row) => row.visitDate == null), isTrue);
    final invalid = inheritPatientContinuations([
      first,
      const PaperRow(
        imageId: 'img',
        rowIndex: 4,
        continuesPrevious: true,
        visitDate: '看不清',
      ),
    ]);
    expect(invalid.last.visitDate, '看不清');
  });
  test('多行来源分隔符不属于图片ID，全部十字来源按原序解析', () {
    expect(sourceRowRefs('img-1 第 3 行、img-1 第 4 行、img-2 第 7 行'), [
      'img-1#3',
      'img-1#4',
      'img-2#7',
    ]);
    expect(sourceRowRefs('img-1 第 3 行'), ['img-1#3']);
    expect(sourceRowRefs('无来源'), isEmpty);
  });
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

    test('多个十字的横线内容独立暂存，支持清空且不更改原文', () {
      final d = ToothAdjustDraft([
        _cross(ref: 'img-1#2', tl: '2', note: '卡补'),
        _cross(ref: 'img-1#3', bl: '6', note: '根管治疗'),
      ]);
      d.cross.note = '树脂充填';
      expect(d.cross.changed, isTrue);
      expect(d.cross.originalNote, '卡补');
      d.selectCross(1);
      expect(d.cross.note, '根管治疗');
      d.cross.note = '';
      d.selectCross(0);
      expect(d.cross.note, '树脂充填');
      expect(d.result()['img-1#2']!['note'], '树脂充填');
      expect(d.result()['img-1#3']!['note'], '');
    });
  });

  group('写回识别行', () {
    test('横线内容修改或清空时同步治疗项目，未编辑行与收费保持原样', () {
      const row = PaperRow(
        imageId: 'img-1',
        rowIndex: 2,
        name: '张建国',
        visitDate: '2026-10-08',
        visitItem: '卡补',
        receivedText: '100',
        paymentMethod: '现金',
        tooth: ToothCross(topLeft: '2', note: '卡补'),
      );
      final other = _row(3, const ToothCross(bottomLeft: '6', note: '旧项目'));
      final next = applyToothEdits(
        [row, other],
        {
          'img-1#2': {'note': '树脂充填'},
        },
      );
      expect(next.first.tooth!.note, '树脂充填');
      expect(next.first.visitItem, '树脂充填');
      expect(next.first.tooth!.topLeft, '2');
      expect(next.first.visitDate, row.visitDate);
      expect(next.first.receivedText, '100');
      expect(next.first.paymentMethod, '现金');
      expect(identical(next.last, other), isTrue);
      final history = {
        'date-9': '2025/11/6 19:20:00.434',
        'chart1-bottom-left-9': '6',
        'chart1-note-9': '旧治疗不能改动',
      };
      final merged = mergeDentalCrosses(
        existingJson: jsonEncode(history),
        date: '2026-10-08',
        incoming: [next.first.tooth!],
      );
      final stored = jsonDecode(merged.json) as Map;
      for (final entry in history.entries) {
        expect(stored[entry.key], entry.value);
      }
      expect(stored.values, contains('树脂充填'));
      final cleared =
          applyToothEdits(next, {
            'img-1#2': {'note': ''},
          }).first;
      expect(cleared.tooth!.note, '');
      expect(cleared.visitItem, isNull);
      final quadrantsOnly =
          applyToothEdits(
            [row],
            {
              'img-1#2': {'topLeft': '3'},
            },
          ).first;
      expect(quadrantsOnly.tooth!.note, '卡补');
      expect(quadrantsOnly.visitItem, '卡补');
    });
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
    await tester.tap(find.byKey(const ValueKey('select-bottom-left')));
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

  testWidgets('横线内容可回填、修改、清空和取消；窄屏键盘下保存仍可见', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
                      title: '患者 1 · 第2行 张建国',
                      draft: ToothAdjustDraft([_cross(tl: '2', note: '卡补')]),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
        ),
      ),
    );
    final field = find.byKey(const ValueKey('tooth-adjust-note-img-1#2'));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(field).initialValue, '卡补');
    await tester.scrollUntilVisible(
      field.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, '树脂充填');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('tooth-adjust-save')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-save')));
    await tester.pumpAndSettle();
    expect(saved!['img-1#2']!['note'], '树脂充填');
    expect(saved!['img-1#2']!['topLeft'], '2');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      field.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, '');
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-save')));
    await tester.pumpAndSettle();
    expect(saved!['img-1#2']!['note'], '');
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      field.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, '取消的内容');
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-cancel')));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(tester.takeException(), isNull);
  });
}
