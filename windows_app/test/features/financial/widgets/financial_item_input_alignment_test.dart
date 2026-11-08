import 'dart:ui' as ui;
import 'dart:io';
import 'package:dentist_app_windows/features/financial/widgets/financial_record_edit_dialog.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_form_dialog.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_item_editor.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_detail_editing_item_row.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

String _testFont = 'NotoSansSC';
ThemeData _testTheme() {
  final platform = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  try {
    return AppTheme.lightTheme;
  } finally {
    debugDefaultTargetPlatformOverride = platform;
  }
}

const _delegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void expectCenteredInputs(WidgetTester tester) {
  final fields = find.byType(TextField).evaluate().where((element) {
    final hint = (element.widget as TextField).decoration?.hintText;
    return hint == '收费项目' || hint == '0';
  });
  expect(fields, hasLength(4));
  for (final element in fields) {
    final field = find.byWidget(element.widget);
    final container =
        find.ancestor(of: field, matching: find.byType(Container)).first;
    final editable = tester
        .state<EditableTextState>(
          find.descendant(of: field, matching: find.byType(EditableText)),
        )
        .renderEditable;
    expect(editable.text?.style?.fontFamily, _testFont,
        reason: '必须使用已加载的真实字体，避免测试替代字形掩盖偏移');
    final textCenter =
        editable.localToGlobal(editable.size.center(Offset.zero));
    final frameCenter = tester.getCenter(container);
    expect(textCenter.dx, closeTo(frameCenter.dx, 0.5));
    expect(textCenter.dy, closeTo(frameCenter.dy, 0.5), reason: '收费项文字应位于外框中央');
    final text = (element.widget as TextField).controller?.text ?? '';
    if (text.isNotEmpty) {
      final boxes = editable.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length));
      final paintedText = boxes
          .map((box) => box.toRect())
          .reduce((a, b) => a.expandToInclude(b));
      final paintedCenter = editable.localToGlobal(paintedText.center);
      expect(paintedCenter.dy, closeTo(frameCenter.dy, 1),
          reason: '检查实际文字位置，不能只检查 RenderEditable 外框');
      final caret =
          editable.getLocalRectForCaret(TextPosition(offset: text.length));
      final frame = tester.getRect(container);
      expect(editable.localToGlobal(caret.topLeft).dy,
          greaterThanOrEqualTo(frame.top));
      expect(editable.localToGlobal(caret.bottomRight).dy,
          lessThanOrEqualTo(frame.bottom));
    }
    final decorator = tester.widget<InputDecorator>(
      find.descendant(of: field, matching: find.byType(InputDecorator)),
    );
    expect(decorator.decoration.filled, isFalse,
        reason: '使用外框底色，避免主题填充生成偏移的内层输入框');
  }
}

Future<void> expectInkCentered(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('financial-paint')));
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 3));
  if (image == null) throw StateError('无法渲染输入框');
  final data = await tester
      .runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba));
  if (data == null) throw StateError('无法读取输入框渲染图');
  final origin = boundary.localToGlobal(Offset.zero);
  for (final element in find.byType(TextField).evaluate()) {
    final hint = (element.widget as TextField).decoration?.hintText;
    if (hint != '收费项目' && hint != '0') continue;
    final field = find.byWidget(element.widget);
    final frame = tester
        .getRect(
            find.ancestor(of: field, matching: find.byType(Container)).first)
        .shift(-origin);
    var top = image.height;
    var bottom = -1;
    for (var y = ((frame.top + 4) * 3).ceil();
        y < ((frame.bottom - 4) * 3).floor();
        y++) {
      for (var x = ((frame.left + 6) * 3).ceil();
          x < ((frame.right - 6) * 3).floor();
          x++) {
        final index = (y * image.width + x) * 4;
        if (data.getUint8(index) < 110 &&
            data.getUint8(index + 1) < 110 &&
            data.getUint8(index + 2) < 110 &&
            data.getUint8(index + 3) > 200) {
          if (y < top) top = y;
          if (y > bottom) bottom = y;
        }
      }
    }
    expect(bottom, greaterThanOrEqualTo(top));
    expect((top + bottom + 1) / 6, closeTo(frame.center.dy, 1.5),
        reason: '真实字体的可见笔画像素应居中，不能只检查行框和选区');
  }
  image.dispose();
}

void main() {
  setUpAll(() async {
    final windowsFont = File('C:/Windows/Fonts/msyh.ttc');
    final font = FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
    await font.load();
    final segoe = File('C:/Windows/Fonts/segoeui.ttf');
    if (await segoe.exists() && await windowsFont.exists()) {
      await (FontLoader('Segoe UI')
            ..addFont(segoe.readAsBytes().then(ByteData.sublistView)))
          .load();
      await (FontLoader('Microsoft YaHei')
            ..addFont(windowsFont.readAsBytes().then(ByteData.sublistView)))
          .load();
      _testFont = 'Segoe UI';
    }
  });
  for (final locale in [const Locale('zh', 'CN'), const Locale('en', 'US')]) {
    for (final (ratio, scale) in [(1.0, 1.0), (1.25, 1.0), (1.5, 1.25)]) {
      testWidgets('财务详情内联收费项居中 $locale DPI=$ratio 文字缩放=$scale', (tester) async {
        tester.view.physicalSize = Size(1200 * ratio, 1000 * ratio);
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final controllers = ['2026-11-03', '综合收费', '60', '0', '0']
            .map((text) => TextEditingController(text: text))
            .toList();
        await tester.pumpWidget(MaterialApp(
          locale: locale,
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: _delegates,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: RepaintBoundary(
                  key: const ValueKey('financial-paint'),
                  child: child ?? const SizedBox.shrink())),
          theme: _testTheme(),
          home: Scaffold(
              body: FinancialDetailEditingItemRow(
            chargeDateController: controllers[0],
            itemNameController: controllers[1],
            itemPriceController: controllers[2],
            totalPriceController: controllers[3],
            processingFeeController: controllers[4],
            paymentMethod: null,
            chargeDate: DateTime(2026, 11, 3),
            onDateChanged: (_) {},
            onPaymentMethodChanged: (_) {},
            onSave: () {},
            onCancel: () {},
          )),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(FinancialItemEditor), findsOneWidget);
        expectCenteredInputs(tester);
        await expectInkCentered(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        for (final controller in controllers) {
          controller.dispose();
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final adding in [true, false]) {
    testWidgets('${adding ? '添加' : '编辑'}收费项文字及悬停输入区居中', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final date = DateTime(2026, 11, 3);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
        localizationsDelegates: _delegates,
        builder: (context, child) => RepaintBoundary(
            key: const ValueKey('financial-paint'),
            child: child ?? const SizedBox.shrink()),
        theme: _testTheme(),
        home: Scaffold(
          body: FinancialRecordEditDialog(
            patient: Patient(
                id: 1,
                name: '测试患者',
                age: 30,
                gender: '男',
                phone: '',
                firstVisitDate: date),
            record: FinancialRecord(
                id: 1,
                patientId: 1,
                totalQuantity: 1,
                createdAt: date,
                updatedAt: date),
            initialItems: [
              FinancialItem(
                  id: 1,
                  financialRecordId: 1,
                  itemName: '综合收费',
                  itemPrice: 60,
                  processingFee: 0,
                  quantity: 1,
                  totalPrice: 0,
                  chargeDate: date,
                  createdAt: date,
                  updatedAt: date)
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(adding ? find.text('+ 添加收费项') : find.byTooltip('编辑'));
      await tester.pumpAndSettle();
      expect(find.byType(FinancialItemEditor), findsOneWidget);
      expectCenteredInputs(tester);
      await expectInkCentered(tester);
      final field = find.byType(TextField).first;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(field));
      await tester.tap(field);
      await tester.pump();
      expect(find.byType(FinancialItemEditor), findsOneWidget);
      expectCenteredInputs(tester);
      await tester.enterText(field, '补牙项目');
      await tester.pump();
      expect(find.byType(FinancialItemEditor), findsOneWidget);
      expectCenteredInputs(tester);
      await mouse.removePointer();
      expect(tester.takeException(), isNull);
    });
  }
  for (final adding in [true, false]) {
    testWidgets('独立财务${adding ? '新增' : '编辑'}表单的四个输入框文字上下居中', (tester) async {
      tester.view.physicalSize = const Size(1200, 1300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final date = DateTime(2026, 11, 3);
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          localizationsDelegates: _delegates,
          theme: _testTheme(),
          builder: (context, child) => RepaintBoundary(
              key: const ValueKey('financial-paint'),
              child: child ?? const SizedBox.shrink()),
          home: Scaffold(
              body: FinancialFormDialog(
            contextPatient: Patient(
                id: 1,
                name: '测试患者',
                age: 30,
                gender: '男',
                phone: '',
                firstVisitDate: date),
            record: adding
                ? null
                : FinancialRecord(
                    id: 1,
                    patientId: 1,
                    totalQuantity: 1,
                    createdAt: date,
                    updatedAt: date),
            item: adding
                ? null
                : FinancialItem(
                    id: 1,
                    financialRecordId: 1,
                    itemName: '补牙项目',
                    itemPrice: 60,
                    totalPrice: 20,
                    processingFee: 0,
                    quantity: 1,
                    chargeDate: date,
                    createdAt: date,
                    updatedAt: date),
          ))));
      await tester.pumpAndSettle();
      expect(find.byType(FinancialItemEditor), findsOneWidget);
      final fields = find.byType(TextField).evaluate().where((element) {
        final hint = (element.widget as TextField).decoration?.hintText;
        return hint == '收费项目' || hint == '0';
      }).toList();
      expect(fields, hasLength(4));
      for (final element in fields) {
        final field = find.byWidget(element.widget);
        final frame = tester.getRect(
            find.ancestor(of: field, matching: find.byType(Container)).first);
        final editable = tester
            .state<EditableTextState>(
                find.descendant(of: field, matching: find.byType(EditableText)))
            .renderEditable;
        expect(editable.localToGlobal(editable.size.center(Offset.zero)).dy,
            closeTo(frame.center.dy, .5));
        final text = (element.widget as TextField).controller?.text ?? '';
        final boxes = editable.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length));
        final rect = boxes
            .map((box) => box.toRect())
            .reduce((a, b) => a.expandToInclude(b));
        expect(editable.localToGlobal(rect.center).dy,
            closeTo(frame.center.dy, .5));
      }
      await expectInkCentered(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
