import 'package:dentist_app_windows/features/financial/helpers/financial_item_input.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_item_editor.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_item_text_field.dart';
import 'package:dentist_app_windows/widgets/modern_date_picker.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('收费名称统一去空白判空，不改变合法名称', () {
    expect(FinancialItemInput.validateName('  \n '), '请输入收费项目名称');
    expect(FinancialItemInput.validateName('补牙'), isNull);
    expect(FinancialItemInput.validateName('  补牙  '), isNull);
  });
  test('金额读取保留既有空白、小数中间态及人民币格式语义', () {
    for (final value in ['', '.', '  ']) {
      expect(FinancialItemInput.parseAmount(value), 0);
    }
    expect(FinancialItemInput.parseAmount('  ¥ 12.50 '), 12.5);
    expect(FinancialItemInput.parseAmount('0.01'), .01);
    expect(FinancialItemInput.parseAmount('123.45'), 123.45);
  });
  for (final layout in FinancialItemEditorLayout.values) {
    testWidgets('${layout.name} 使用相同字段、默认值选中、金额格式和失焦补零', (tester) async {
      final values = [
        '2026-11-03',
        FinancialItemInput.defaultName,
        '0',
        '0',
        '0'
      ];
      final controllers =
          values.map((value) => TextEditingController(text: value)).toList();
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: FinancialItemEditor(
                  layout: layout,
                  chargeDateController: controllers[0],
                  itemNameController: controllers[1],
                  itemPriceController: controllers[2],
                  totalPriceController: controllers[3],
                  processingFeeController: controllers[4],
                  chargeDate: DateTime(2026, 11, 3),
                  onDateChanged: (_) {},
                  paymentMethod: null,
                  onPaymentMethodChanged: (_) {},
                  onSave: () {},
                  onCancel: () {}))));
      await tester.pumpAndSettle();
      expect(find.byType(FinancialItemTextField), findsNWidgets(4));
      final name = find.byWidgetPredicate(
          (w) => w is TextField && w.controller == controllers[1]);
      final amount = find.byWidgetPredicate(
          (w) => w is TextField && w.controller == controllers[2]);
      await tester.tap(name);
      await tester.pump();
      expect(controllers[1].selection,
          const TextSelection(baseOffset: 0, extentOffset: 4));
      await tester.enterText(name, '根管治疗');
      await tester.tap(amount);
      await tester.pump();
      expect(controllers[2].selection,
          const TextSelection(baseOffset: 0, extentOffset: 1));
      await tester.enterText(amount, '1.234');
      await tester.pump();
      expect(controllers[2].text, '0');
      await tester.enterText(amount, '12.50');
      await tester.pump();
      expect(FinancialItemInput.parseAmount(controllers[2].text), 12.5);
      await tester.enterText(amount, '');
      await tester.pump();
      await tester.tap(name);
      await tester.pump();
      expect(controllers[2].text, '0');
      expect(controllers[1].text, '根管治疗');
      await tester.pumpWidget(const SizedBox.shrink());
      for (final controller in controllers) {
        controller.dispose();
      }
      expect(tester.takeException(), isNull);
    });
    testWidgets('${layout.name} 日期选择从原日期打开，取消不改变草稿', (tester) async {
      final controllers = ['2022-03-04', '补牙', '1', '0', '0']
          .map((v) => TextEditingController(text: v))
          .toList();
      final original = DateTime(2022, 3, 4);
      DateTime? selected;
      await tester.binding.setSurfaceSize(const Size(1200, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: FinancialItemEditor(
                  layout: layout,
                  chargeDateController: controllers[0],
                  itemNameController: controllers[1],
                  itemPriceController: controllers[2],
                  totalPriceController: controllers[3],
                  processingFeeController: controllers[4],
                  chargeDate: original,
                  onDateChanged: (v) => selected = v,
                  paymentMethod: null,
                  onPaymentMethodChanged: (_) {},
                  onSave: () {},
                  onCancel: () {}))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2022-03-04'));
      await tester.pumpAndSettle();
      final picker = tester
          .widget<ModernDatePickerDialog>(find.byType(ModernDatePickerDialog));
      expect(picker.initialDate, original);
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(controllers[0].text, '2022-03-04');
      await tester.pumpWidget(const SizedBox.shrink());
      for (final controller in controllers) {
        controller.dispose();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
