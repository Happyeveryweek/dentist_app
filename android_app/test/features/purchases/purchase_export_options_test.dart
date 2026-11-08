import 'package:dentist_app/features/purchases/widgets/purchase_export_options_dialog.dart';
import 'package:dentist_app/features/purchases/widgets/purchase_ui_style.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _mount(
  WidgetTester tester, {
  double scale = 1,
  required ValueChanged<Map<String, bool>?> onResult,
}) async {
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
      home: Builder(
        builder:
            (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    onResult(
                      await PurchaseExportOptionsDialog.show(
                        context,
                        recordId: 46,
                        purchaseDate: DateTime(2026, 10, 28),
                      ),
                    );
                  },
                  child: const Text('打开导出选项'),
                ),
              ),
            ),
      ),
    ),
  );
  await tester.tap(find.text('打开导出选项'));
  await tester.pumpAndSettle();
}

Finder _option(String name) => find.byKey(ValueKey('purchase-export-$name'));

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(800, 600),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('采购导出 ${size.width}×${size.height} 字体 $scale：多选、固定操作区和原结果', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        Map<String, bool>? result;
        await _mount(tester, scale: scale, onResult: (value) => result = value);
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('导出采购记录'), findsOneWidget);
        expect(find.text('采购记录 #46 · 2026-10-28'), findsOneWidget);
        expect(
          tester.widget<CheckboxListTile>(_option('purchaseRecord')).value,
          isFalse,
        );
        expect(
          tester.widget<CheckboxListTile>(_option('purchaseSummary')).value,
          isTrue,
        );
        expect(
          tester.widget<CheckboxListTile>(_option('purchaseDetails')).value,
          isTrue,
        );
        final cancel = find.widgetWithText(OutlinedButton, '取消');
        final confirm = find.widgetWithText(ElevatedButton, '导出图片');
        final cancelRect = tester.getRect(cancel);
        final confirmRect = tester.getRect(confirm);
        expect(cancelRect.size, confirmRect.size);
        expect(cancelRect.height, greaterThanOrEqualTo(48));
        expect(confirmRect.bottom, lessThanOrEqualTo(size.height));
        expect(cancel.hitTestable(), findsOneWidget);
        expect(confirm.hitTestable(), findsOneWidget);
        expect(
          tester
              .widget<ElevatedButton>(confirm)
              .style
              ?.backgroundColor
              ?.resolve({}),
          PurchaseUiStyle.accent,
        );
        await tester.ensureVisible(_option('purchaseRecord'));
        await tester.tap(find.text('采购记录基本信息'));
        await tester.pumpAndSettle();
        expect(find.text('已选择 3 项内容'), findsOneWidget);
        await tester.ensureVisible(_option('purchaseDetails'));
        await tester.pumpAndSettle();
        expect(tester.getRect(confirm), confirmRect);
        expect(confirm.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(result, {
          'purchaseRecord': true,
          'purchaseSummary': true,
          'purchaseDetails': true,
        });
        expect(find.byType(PurchaseExportOptionsDialog), findsNothing);
      });
    }
  }

  for (final action in ['取消', '关闭', '遮罩', '返回']) {
    testWidgets('采购导出$action 不返回选项，重新打开仍用原默认选择', (tester) async {
      var called = false;
      Map<String, bool>? result;
      await _mount(
        tester,
        onResult: (value) {
          called = true;
          result = value;
        },
      );
      await tester.tap(find.text('采购记录基本信息'));
      await tester.pumpAndSettle();
      switch (action) {
        case '取消':
          await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
        case '关闭':
          await tester.tap(find.byTooltip('关闭导出选项'));
        case '遮罩':
          await tester.tapAt(const Offset(10, 10));
        case '返回':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(called, isTrue);
      expect(result, isNull);
      await tester.tap(find.text('打开导出选项'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckboxListTile>(_option('purchaseRecord')).value,
        isFalse,
      );
      expect(find.text('已选择 2 项内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('采购导出三项独立且允许全部不选，原三个布尔字段不变', (tester) async {
    Map<String, bool>? result;
    await _mount(tester, onResult: (value) => result = value);
    for (final key in ['purchaseSummary', 'purchaseDetails']) {
      await tester.ensureVisible(_option(key));
      await tester.tap(_option(key));
      await tester.pumpAndSettle();
    }
    expect(find.text('已选择 0 项内容'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, '导出图片'));
    await tester.pumpAndSettle();
    expect(result, {
      'purchaseRecord': false,
      'purchaseSummary': false,
      'purchaseDetails': false,
    });
    expect(tester.takeException(), isNull);
  });
}
