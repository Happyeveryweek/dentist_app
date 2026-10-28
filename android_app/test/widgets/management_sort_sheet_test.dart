import 'package:dentist_app/features/appointments/widgets/appointment_sort_options.dart';
import 'package:dentist_app/features/financial/widgets/financial_sort_dialog.dart';
import 'package:dentist_app/features/patients/widgets/patient_sort_options.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/management_sort_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _modules = [
  ('patient', 'updated', 'age'),
  ('finance', 'updated_time', 'collected_amount'),
  ('appointment', 'time', 'status'),
];

Future<void> _mount(
  WidgetTester tester,
  String module,
  List<(String, bool)> applied, {
  bool ascending = false,
  double scale = 1,
}) async {
  var field = _modules.firstWhere((value) => value.$1 == module).$2;
  var direction = ascending;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink(),
          ),
      home: StatefulBuilder(
        builder: (context, setLocal) {
          void onApply(String next, bool nextAscending) {
            setLocal(() {
              field = next;
              direction = nextAscending;
            });
            applied.add((next, nextAscending));
          }

          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  switch (module) {
                    case 'patient':
                      PatientSortOptions.showDialogMenu(
                        context,
                        currentSort: field,
                        ascending: direction,
                        onApply: onApply,
                      );
                    case 'finance':
                      FinancialSortOptions.showDialogMenu(
                        context,
                        currentSort: field,
                        ascending: direction,
                        onApply: onApply,
                      );
                    case 'appointment':
                      AppointmentSortOptions.showDialogMenu(
                        context,
                        currentSort: field,
                        ascending: direction,
                        onApply: onApply,
                      );
                  }
                },
                child: const Text('打开排序'),
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _open(tester);
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('打开排序'));
  await tester.pumpAndSettle();
}

Finder _option(String field) => find.byKey(ValueKey('sort-option-$field'));

void main() {
  for (final module in _modules) {
    testWidgets('${module.$1} 当前字段往返切换方向并立即返回，再打开保留选择', (tester) async {
      final applied = <(String, bool)>[];
      await _mount(tester, module.$1, applied);
      expect(find.byType(ManagementSortSheet), findsOneWidget);
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      expect(find.text('降序'), findsOneWidget);
      await tester.tap(_option(module.$2));
      await tester.pumpAndSettle();
      expect(applied, [(module.$2, true)]);
      expect(find.byType(ManagementSortSheet), findsNothing);
      await _open(tester);
      expect(find.text('升序'), findsOneWidget);
      await tester.tap(_option(module.$2));
      await tester.pumpAndSettle();
      expect(applied, [(module.$2, true), (module.$2, false)]);
    });

    testWidgets('${module.$1} 换字段默认降序，重复点击新字段变升序', (tester) async {
      final applied = <(String, bool)>[];
      await _mount(tester, module.$1, applied, ascending: true);
      await tester.tap(_option(module.$3));
      await tester.pumpAndSettle();
      expect(applied, [(module.$3, false)]);
      await _open(tester);
      expect(
        find.descendant(of: _option(module.$3), matching: find.text('降序')),
        findsOneWidget,
      );
      await tester.tap(_option(module.$3));
      await tester.pumpAndSettle();
      expect(applied.last, (module.$3, true));
    });

    testWidgets('${module.$1} 关闭、遮罩和返回键不应用排序', (tester) async {
      final applied = <(String, bool)>[];
      await _mount(tester, module.$1, applied, ascending: true);
      await tester.tap(find.byTooltip('关闭排序'));
      await tester.pumpAndSettle();
      await _open(tester);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(ManagementSortSheet), findsNothing);
      await _open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(applied, isEmpty);
      await _open(tester);
      expect(find.text('升序'), findsOneWidget);
    });

    testWidgets('${module.$1} 关闭动画期间旧回调执行不重复应用且保留下层页面', (tester) async {
      final applied = <(String, bool)>[];
      await _mount(tester, module.$1, applied);
      final secondTap = tester.widget<InkWell>(_option(module.$3)).onTap;
      expect(secondTap, isNotNull);
      await tester.tap(_option(module.$2));
      secondTap?.call();
      await tester.pumpAndSettle();
      expect(applied, [(module.$2, true)]);
      expect(find.text('打开排序'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final width in [320.0, 400.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${module.$1} $width 宽、$scale 倍字体和键盘下选项可用', (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          final applied = <(String, bool)>[];
          await _mount(tester, module.$1, applied, scale: scale);
          expect(tester.takeException(), isNull);
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pumpAndSettle();
          await tester.ensureVisible(_option(module.$3));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(_option(module.$3));
          await tester.pumpAndSettle();
          expect(applied, [(module.$3, false)]);
        });
      }
    }
  }
}
