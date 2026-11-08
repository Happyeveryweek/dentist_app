import 'package:dentist_app/features/ai_assistant/widgets/compact_dental_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('竖线贴合象限文字实际高度，长牙号缩小后竖线同步缩短', (tester) async {
    for (final scale in [1.0, 2.0]) {
      for (final editing in [false, true]) {
        final heights = <double>[];
        for (final value in ['5', '12345678ABCDE']) {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: SizedBox(
                    width: 104,
                    child: CompactToothCross(
                      cross: DentalCross(value, value, value, value, '拔除'),
                      size: editing ? 102 : null,
                      digitStyle:
                          editing
                              ? const TextStyle(fontSize: 16, height: 1.1)
                              : null,
                    ),
                  ),
                ),
              ),
            ),
          );
          final line = tester.getRect(
            find.byKey(const ValueKey('compact-cross-vertical-line')),
          );
          heights.add(line.height);
          final paragraphs =
              tester
                  .renderObjectList<RenderParagraph>(
                    find.descendant(
                      of: find.text(value),
                      matching: find.byType(RichText),
                    ),
                  )
                  .toList();
          expect(paragraphs, hasLength(4));
          final tops = [
            for (final p in paragraphs) p.localToGlobal(Offset.zero).dy,
          ];
          final bottoms = [
            for (final p in paragraphs)
              p.localToGlobal(p.size.bottomRight(Offset.zero)).dy,
          ];
          final top = tops.reduce((a, b) => a < b ? a : b);
          final bottom = bottoms.reduce((a, b) => a > b ? a : b);
          expect(line.top, lessThanOrEqualTo(top));
          expect(line.bottom, greaterThanOrEqualTo(bottom));
          expect(top - line.top, lessThanOrEqualTo(4));
          expect(line.bottom - bottom, lessThanOrEqualTo(4));
          expect(find.text('拔除'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        expect(heights.last, lessThan(heights.first));
      }
    }
  });

  for (final width in [104.0, 140.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('多牙位在 $width 宽、$scale 倍字体下完整单行缩放', (tester) async {
        const values = ['87654321', '12345678', 'EDCBA', '12345678ABCDE'];
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SizedBox(
                  width: width,
                  child: const CompactToothCross(
                    cross: DentalCross(
                      '87654321',
                      '12345678',
                      'EDCBA',
                      '12345678ABCDE',
                      '拔除',
                    ),
                    size: 102,
                    digitStyle: TextStyle(fontSize: 16, height: 1.1),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final value in values) {
          final text = find.text(value);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: text, matching: find.byType(RichText)),
          );
          expect(
            paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: value.length),
            ),
            hasLength(1),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          final fitted = find.ancestor(
            of: text,
            matching: find.byType(FittedBox),
          );
          expect(fitted, findsOneWidget);
          final box = tester.renderObject<RenderBox>(fitted);
          final start = paragraph.localToGlobal(Offset.zero, ancestor: box);
          final end = paragraph.localToGlobal(
            paragraph.size.bottomRight(Offset.zero),
            ancestor: box,
          );
          expect(start.dx, greaterThanOrEqualTo(-0.01));
          expect(start.dy, greaterThanOrEqualTo(-0.01));
          expect(end.dx, lessThanOrEqualTo(box.size.width + 0.01));
          expect(end.dy, lessThanOrEqualTo(box.size.height + 0.01));
        }
        expect(find.text('拔除'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('紧凑十字：四个象限与就诊项目', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 104,
            child: CompactToothCross(
              cross: DentalCross('76', '', '', '45', '根管治疗'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('76'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);
    expect(find.text('根管治疗'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
