import 'package:dentist_app_windows/features/materials/widgets/material_dropdown_container.dart';
import 'package:dentist_app_windows/features/materials/widgets/material_type_filter_dropdown.dart';
import 'package:dentist_app_windows/features/materials/widgets/material_unit_dropdown.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _types = ['全部', '药品', '牙科材料', '牙科器械', '其他'];
const _units = ['个', '瓶', '把', '盒', '包', '支', '片', '克', '毫升', '米', '桶'];
final _surface = find.byKey(const ValueKey('desktop-picker-surface'));

void main() {
  for (final kind in ['unit', 'type', 'filter']) {
    for (final below in [true, false]) {
      testWidgets('$kind 以完整控件对齐，${below ? '下方' : '上方'}展开并正确返回',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final controller = TextEditingController(text: '自定义单位');
        String? selected;
        final Widget input = switch (kind) {
          'unit' => MaterialUnitDropdown(
              controller: controller,
              options: _units,
              onSelected: (value) {
                selected = value;
                controller.text = value;
              }),
          'type' => MaterialDropdownContainer(
              value: '其他',
              items: _types.sublist(1),
              onChanged: (value) => selected = value),
          _ => MaterialTypeFilterDropdown(
              value: '其他',
              items: _types,
              onChanged: (value) => selected = value),
        };
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
          home: Scaffold(
              body: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Align(
                    alignment:
                        below ? Alignment.topLeft : Alignment.bottomRight,
                    child: SizedBox(
                        key: const Key('input'),
                        width: kind == 'filter' ? 150 : 300,
                        child: input),
                  ))),
        ));
        final anchor = tester.getRect(find.byKey(const Key('input')));
        await tester.tap(
            kind == 'unit' ? find.byTooltip('常用单位') : find.byWidget(input));
        await tester.pumpAndSettle();
        final panel = tester.getRect(_surface);
        expect(panel.overlaps(anchor), isFalse);
        if (kind == 'filter') {
          if (anchor.right >= panel.width + 16) {
            expect(panel.right, closeTo(anchor.right, 1));
          } else {
            expect(panel.left, closeTo(16, 1));
          }
        } else {
          expect(panel.left, closeTo(anchor.left, 1));
          expect(panel.width, closeTo(anchor.width, 1));
        }
        expect(below ? panel.top - anchor.bottom : anchor.top - panel.bottom,
            closeTo(8, 1));
        final label = kind == 'unit' ? '瓶' : '药品';
        await tester.tap(find.widgetWithText(OutlinedButton, label));
        await tester.pumpAndSettle();
        expect(selected, label);
        if (kind == 'unit') expect(controller.text, label);
        expect(_surface, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      });
    }
  }

  testWidgets('上下空间均不足时收缩菜单，取消保留手写单位', (tester) async {
    await tester.binding.setSurfaceSize(const Size(720, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = TextEditingController(text: '自定义单位');
    String? selected;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
          body: Center(
              child: SizedBox(
                  key: const Key('input'),
                  width: 300,
                  child: MaterialUnitDropdown(
                      controller: controller,
                      options: List.generate(33, (index) => '单位$index'),
                      onSelected: (value) => selected = value)))),
    ));
    await tester.tap(find.byTooltip('常用单位'));
    await tester.pumpAndSettle();
    expect(
        tester
            .getRect(_surface)
            .overlaps(tester.getRect(find.byKey(const Key('input')))),
        isFalse);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(controller.text, '自定义单位');
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
