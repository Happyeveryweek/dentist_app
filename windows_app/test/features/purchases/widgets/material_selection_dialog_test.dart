import 'dart:ui' as ui;

import 'package:dentist_app_windows/features/purchases/widgets/material_selection_dialog.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/providers/purchase_provider.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../../support/semantics_update_recorder.dart';

class TestMaterials extends MaterialProvider {
  TestMaterials(this.choices);
  final List<MaterialInfo> choices;
  String? requestedType;

  @override
  Future<List<MaterialInfo>> getAllMaterialsInDataSource(String type,
      {bool forceRefresh = false}) async {
    requestedType = type;
    return choices;
  }
}

class TestPurchases extends PurchaseProvider {
  @override
  String get dataSourceType => 'mysql';
}

List<MaterialInfo> materialChoices() => List.generate(
    30,
    (index) => MaterialInfo(
          id: index + 1,
          materialName: ['印模材', '磨头', '模型教具', '牙椅套'][index % 4],
          materialCode: 'M${301 + index}',
          materialType: '牙科材料',
          unit: index == 0 ? null : '盒',
          defaultPrice: index == 0 ? 0 : 12.5,
        ));

Future<void> mountMaterialPicker(
    WidgetTester tester, List<MaterialInfo?> results,
    {List<MaterialInfo>? choices,
    Size viewport = const Size(1200, 900),
    double scale = 1,
    WindowsThemeVariant variant = WindowsThemeVariant.purplePinkGray}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await tester.binding.setSurfaceSize(viewport);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final materials = TestMaterials(choices ?? materialChoices());
  final purchases = TestPurchases();
  addTearDown(materials.dispose);
  addTearDown(purchases.dispose);
  final theme = AppTheme.resolve(variant);
  await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<MaterialProvider>.value(value: materials),
        ChangeNotifierProvider<PurchaseProvider>.value(value: purchases),
      ],
      child: MaterialApp(
        theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'NotoSansSC')),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink()),
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (context) => Dialog(
                              child: SizedBox(
                                  key: const Key('purchase-form'),
                                  width: 700,
                                  height: 640,
                                  child: Center(
                                      child: TextButton(
                                          onPressed: () async {
                                            results.add(
                                                await MaterialSelectionDialog
                                                    .show(context));
                                          },
                                          child: const Text('打开材料')))),
                            )),
                    child: const Text('采购表单')))),
      )));
  await tester.tap(find.text('采购表单'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开材料'));
  await tester.pumpAndSettle();
  expect(materials.requestedType, 'mysql');
}

void main() {
  final binding = SemanticsRecordingBinding();
  setUpAll(() async {
    final font = FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await font.load();
    await icons.load();
  });

  testWidgets('紧凑材料框居中并小于父表单，选择返回原对象和采购目标数据源', (tester) async {
    final choices = materialChoices();
    final results = <MaterialInfo?>[];
    await mountMaterialPicker(tester, results, choices: choices);
    final rect = tester
        .getRect(find.byKey(const ValueKey('purchase-material-picker-panel')));
    final parent = tester.getRect(find.byKey(const Key('purchase-form')));
    expect(rect.size, const Size(480, 440));
    expect(rect.center, parent.center);
    expect(parent.contains(rect.topLeft), isTrue);
    expect(parent.contains(rect.bottomRight), isTrue);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('单位'), findsOneWidget);
    expect(find.text('参考单价'), findsOneWidget);
    expect(find.text('未设置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('purchase-material-choice-2')));
    await tester.pumpAndSettle();
    expect(results.single, same(choices[1]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('名称和编码搜索、无结果、清空、重复输入和空材料表', (tester) async {
    await mountMaterialPicker(tester, <MaterialInfo?>[]);
    await tester.enterText(find.byType(TextField), 'm302');
    await tester.pumpAndSettle();
    expect(find.text('磨头'), findsOneWidget);
    expect(find.text('1 项材料 · 搜索结果'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('未找到匹配的材料'), findsOneWidget);
    for (var index = 0; index < 3; index++) {
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '印模材');
      await tester.pumpAndSettle();
      expect(find.text('8 项材料 · 搜索结果'), findsOneWidget);
    }
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await mountMaterialPicker(tester, <MaterialInfo?>[], choices: []);
    expect(find.text('暂无材料'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final method in ['cancel', 'close', 'escape', 'barrier']) {
    testWidgets('$method 取消只关闭材料选择，不关闭采购表单', (tester) async {
      final results = <MaterialInfo?>[];
      await mountMaterialPicker(tester, results);
      switch (method) {
        case 'cancel':
          await tester.tap(find.text('取消'));
        case 'close':
          await tester.tap(find.byTooltip('关闭'));
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'barrier':
          await tester.tapAt(const Offset(5, 5));
      }
      await tester.pumpAndSettle();
      expect(results, [null]);
      expect(find.byKey(const Key('purchase-form')), findsOneWidget);
    });
  }

  for (final variant in WindowsThemeVariant.values) {
    testWidgets('材料选择继承主题 ${variant.name}', (tester) async {
      await mountMaterialPicker(tester, <MaterialInfo?>[], variant: variant);
      expect(tester.widget<Dialog>(find.byType(Dialog).last).backgroundColor,
          variant.tokens.elevatedCardBackground);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(520, 540), const Size(400, 600)]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$size / $scale 倍字体可搜索、滚动和取消', (tester) async {
        await mountMaterialPicker(tester, <MaterialInfo?>[],
            viewport: size, scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.text('取消').hitTestable(), findsOneWidget);
        await tester.drag(find.byType(ListView), const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('材料提示悬停、搜索、关闭重开不提交孤立节点', (tester) async {
    binding.resetRecording();
    final semantics = tester.ensureSemantics();
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    try {
      await mountMaterialPicker(tester, <MaterialInfo?>[]);
      for (final message in ['印模材', '磨头']) {
        final target = find
            .byWidgetPredicate(
                (widget) => widget is Tooltip && widget.message == message)
            .hitTestable()
            .first;
        await mouse.moveTo(tester.getCenter(target));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 200));
        expect(binding.failures, isEmpty);
      }
      await tester.enterText(find.byType(TextField), 'M305');
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开材料'));
      await tester.pumpAndSettle();
      expect(binding.failures, isEmpty);
    } finally {
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      semantics.dispose();
    }
  });
}
