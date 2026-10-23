import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/features/patients/widgets/dental_quadrant_selector.dart';
import 'package:dentist_app/features/patients/widgets/tooth_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final treatment in [true, false]) {
    for (final width in [320.0, 400.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          '象限选择、输入和清空互不污染：treatment=$treatment width=$width scale=$scale',
          (tester) async {
            SharedPreferences.setMockInitialValues({});
            await tester.binding.setSurfaceSize(Size(width, 850));
            addTearDown(() => tester.binding.setSurfaceSize(null));
            final original = DentalChartData(
              teeth: {
                DentalQuadrant.topLeft: '7',
                DentalQuadrant.topRight: '2',
                DentalQuadrant.bottomLeft: '6E',
              },
              treatment: '保留治疗项目',
            );
            DentalChartData? result;
            await tester.pumpWidget(
              MaterialApp(
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(scale)),
                      child: child ?? const SizedBox.shrink(),
                    ),
                home: Builder(
                  builder:
                      (context) => Scaffold(
                        body: TextButton(
                          child: const Text('打开'),
                          onPressed: () async {
                            result = await ToothPickerSheet.show(
                              context,
                              chart: original,
                              chartNumber: 1,
                              initialQuadrant: DentalQuadrant.bottomLeft,
                              showTreatment: treatment,
                            );
                          },
                        ),
                      ),
                ),
              ),
            );
            await tester.tap(find.text('打开'));
            await tester.pumpAndSettle();
            DentalQuadrantSelector selector() =>
                tester.widget<DentalQuadrantSelector>(
                  find.byType(DentalQuadrantSelector),
                );
            Future<void> tapKey(String key) async {
              final finder = find.byKey(ValueKey(key));
              await tester.ensureVisible(finder);
              await tester.pumpAndSettle();
              await tester.tap(finder);
              await tester.pumpAndSettle();
            }

            expect(selector().selected, DentalQuadrant.bottomLeft);
            expect(find.text('上一象限'), findsNothing);
            expect(find.text('下一象限'), findsNothing);
            expect(find.byKey(const ValueKey('picker-next')), findsNothing);
            expect(find.byType(Scrollbar), findsNothing);
            expect(
              find.byKey(const ValueKey('picker-done')).hitTestable(),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('picker-close')).hitTestable(),
              findsOneWidget,
            );
            expect(selector().teeth[DentalQuadrant.bottomLeft], '6E');
            expect(
              find.byKey(const ValueKey('treatment-input')),
              treatment ? findsOneWidget : findsNothing,
            );
            await tapKey('tooth-5');
            expect(selector().teeth[DentalQuadrant.bottomLeft], '65E');
            final extra = find.byKey(const ValueKey('extra-input'));
            await tester.ensureVisible(extra);
            await tester.enterText(extra, 'E残根');
            await tester.pump();
            expect(selector().teeth[DentalQuadrant.bottomLeft], '65E残根');
            await tapKey('select-top-right');
            expect(selector().selected, DentalQuadrant.topRight);
            await tapKey('tooth-3');
            expect(selector().teeth[DentalQuadrant.topRight], '23');
            await tapKey('select-bottom-left');
            await tapKey('clear-quadrant');
            expect(selector().teeth[DentalQuadrant.bottomLeft], '');
            expect(selector().teeth[DentalQuadrant.topLeft], '7');
            expect(selector().teeth[DentalQuadrant.topRight], '23');
            await tapKey('picker-done');
            expect(result?.tooth(DentalQuadrant.bottomLeft), '');
            expect(result?.tooth(DentalQuadrant.topRight), '23');
            expect(result?.treatment, '保留治疗项目');
            expect(original.tooth(DentalQuadrant.bottomLeft), '6E');
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final treatment in [true, false]) {
    testWidgets('键盘弹出时完成和关闭固定可用，关闭不保存：$treatment', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final original = DentalChartData(teeth: {DentalQuadrant.topLeft: '7'});
      DentalChartData? result;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(viewInsets: const EdgeInsets.only(bottom: 300)),
                child: child ?? const SizedBox.shrink(),
              ),
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await ToothPickerSheet.show(
                        context,
                        chart: original,
                        chartNumber: 1,
                        showTreatment: treatment,
                      );
                      closed = true;
                    },
                    child: const Text('打开'),
                  ),
                ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final done = find.byKey(const ValueKey('picker-done'));
      final close = find.byKey(const ValueKey('picker-close'));
      final initialDone = tester.getRect(done);
      expect(initialDone.bottom, lessThanOrEqualTo(500));
      expect(done.hitTestable(), findsOneWidget);
      final tooth = find.byKey(const ValueKey('tooth-6'));
      await tester.ensureVisible(tooth);
      await tester.tap(tooth);
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('picker-content')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(done), initialDone);
      expect(close.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(result, isNull);
      expect(original.tooth(DentalQuadrant.topLeft), '7');
      expect(tester.takeException(), isNull);
    });
  }
}
