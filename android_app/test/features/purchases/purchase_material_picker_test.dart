import 'dart:async';

import 'package:dentist_app/features/purchases/widgets/purchase_item_dialog.dart';
import 'package:dentist_app/features/purchases/widgets/purchase_material_picker.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/models/purchase_item.dart';
import 'package:dentist_app/providers/material_provider.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _materials = [
  DentalMaterial(
    id: -1,
    materialName: '印模材',
    materialCode: 'M-0301',
    materialType: '耗材',
    specification: '藻酸盐 · 500g',
    unit: '桶',
    defaultPrice: 0,
    stockQuantity: 8,
    supplier: '华康',
  ),
  DentalMaterial(
    id: 2,
    materialName: '磨头',
    materialCode: 'M-0302',
    materialType: '器械',
    specification: '金刚砂 · 细粒',
    unit: '个',
    defaultPrice: 12,
    stockQuantity: 36,
    supplier: '康达',
  ),
];

class _Materials extends MaterialProvider {
  List<DentalMaterial> data = _materials;
  bool failLoad = false;
  bool failSearch = false;
  bool ready = true;
  Completer<List<DentalMaterial>>? loading;
  final pending = <String, Completer<List<DentalMaterial>>>{};
  final queries = <String>[];

  @override
  Future<bool> ensureReady() async => ready;

  @override
  Future<List<DentalMaterial>> getAllMaterials({
    bool forceRefresh = false,
  }) async {
    if (failLoad) throw StateError('isolated load failure');
    if (loading case final loading?) return loading.future;
    return data;
  }

  @override
  Future<List<DentalMaterial>> searchMaterials(String query) async {
    queries.add(query);
    if (pending[query] case final completer?) return completer.future;
    if (failSearch) throw StateError('isolated search failure');
    return data
        .where(
          (m) => [
            m.materialName,
            m.materialCode ?? '',
            m.supplier ?? '',
          ].any((text) => text.toLowerCase().contains(query.toLowerCase())),
        )
        .toList();
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Materials materials, {
  int? selectedId,
  double scale = 1,
  void Function(DentalMaterial?)? onResult,
  void Function(PurchaseItem?)? onItem,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<MaterialProvider>.value(
      value: materials,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox.shrink(),
            ),
        home: Scaffold(
          body: Builder(
            builder:
                (context) => Center(
                  child: TextButton(
                    onPressed: () async {
                      if (onItem != null) {
                        onItem(
                          await PurchaseItemDialog.show(
                            context,
                            isEditing: true,
                            item: PurchaseItem(
                              id: 9,
                              purchaseRecordId: 1,
                              materialId: 2,
                              materialName: '原材料',
                              unit: '盒',
                              quantity: 3,
                              unitPrice: 8,
                              totalPrice: 24,
                            ),
                          ),
                        );
                      } else {
                        onResult?.call(
                          await PurchaseMaterialPicker.show(
                            context,
                            selectedMaterialId: selectedId,
                          ),
                        );
                      }
                    },
                    child: const Text('打开'),
                  ),
                ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pump();
  // 不在加载中的测试里等待进度动画停止。
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _row(int id) => find.byKey(ValueKey('purchase-material-$id'));
Finder get _confirm => find.widgetWithText(FilledButton, '使用所选材料');
Finder get _search => find.byType(TextField);

void main() {
  testWidgets('白色底部弹窗初始未选择，点击材料仅高亮，确认零价格与负 ID 原样返回', (tester) async {
    final results = <DentalMaterial?>[];
    await _mount(tester, _Materials(), onResult: results.add);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('材料库 · 2 项'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.widget<FilledButton>(_confirm).onPressed, isNull);
    await tester.tap(_row(-1));
    await tester.pump();
    expect(results, isEmpty);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.tap(_row(2));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.tap(_row(-1));
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(results.single, same(_materials.first));
    expect(results.single?.defaultPrice, 0);
    expect(results.single?.id, -1);
  });

  for (final method in ['cancel', 'close', 'barrier', 'back']) {
    testWidgets('$method 不返回材料，重新打开恢复原选择', (tester) async {
      final results = <DentalMaterial?>[];
      await _mount(tester, _Materials(), selectedId: 2, onResult: results.add);
      await tester.tap(_row(-1));
      switch (method) {
        case 'cancel':
          await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
        case 'close':
          await tester.tap(find.byTooltip('关闭选择材料'));
        case 'barrier':
          await tester.tapAt(const Offset(5, 5));
        case 'back':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(results, [null]);
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已选 磨头'), findsOneWidget);
    });
  }

  testWidgets('名称、编码、供应商搜索与空结果清空，过滤不丢失暂选', (tester) async {
    await _mount(tester, _Materials(), onResult: (_) {});
    await tester.tap(_row(-1));
    for (final query in ['磨头', 'm-0302', '康达']) {
      await tester.enterText(_search, query);
      await tester.pumpAndSettle();
      expect(_row(2), findsOneWidget);
      expect(_row(-1), findsNothing);
    }
    expect(find.textContaining('已选 印模材'), findsOneWidget);
    await tester.enterText(_search, '不存在');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的材料'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '清空搜索'));
    await tester.pumpAndSettle();
    expect(_row(-1), findsOneWidget);
    expect(_row(2), findsOneWidget);
  });

  testWidgets('快速输入乱序返回与清空不覆盖最新结果，关闭后返回无异常', (tester) async {
    final materials = _Materials();
    final first = materials.pending['印'] = Completer();
    final second = materials.pending['磨'] = Completer();
    await _mount(tester, materials, onResult: (_) {});
    await tester.enterText(_search, '印');
    await tester.enterText(_search, '磨');
    second.complete([_materials.last]);
    await tester.pumpAndSettle();
    first.complete([_materials.first]);
    await tester.pumpAndSettle();
    expect(_row(-1), findsNothing);
    expect(_row(2), findsOneWidget);
    final third = materials.pending['稍后'] = Completer();
    await tester.enterText(_search, '稍后');
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    third.complete([]);
    await tester.pumpAndSettle();
    expect(_row(-1), findsOneWidget);
    final fourth = materials.pending['关闭'] = Completer();
    await tester.enterText(_search, '关闭');
    await tester.tap(find.byTooltip('关闭选择材料'));
    await tester.pumpAndSettle();
    fourth.complete([]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('加载失败可重试，搜索失败回退本地列表', (tester) async {
    final materials = _Materials()..failLoad = true;
    await _mount(tester, materials, onResult: (_) {});
    expect(find.text('加载材料失败，请重试'), findsOneWidget);
    materials.failLoad = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    materials.failSearch = true;
    await tester.enterText(_search, '华康');
    await tester.pumpAndSettle();
    expect(_row(-1), findsOneWidget);
    expect(_row(2), findsNothing);
  });

  testWidgets('初始化未完成有提示，空材料库不允许确认', (tester) async {
    final materials = _Materials()..ready = false;
    await _mount(tester, materials, onResult: (_) {});
    expect(find.text('材料库正在初始化，请稍后重试'), findsOneWidget);
    materials.ready = true;
    materials.data = [];
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('暂无材料'), findsOneWidget);
    expect(tester.widget<FilledButton>(_confirm).onPressed, isNull);
  });

  testWidgets('关闭过程中旧确认回调不能重复弹出下层页面', (tester) async {
    final results = <DentalMaterial?>[];
    await _mount(tester, _Materials(), onResult: results.add);
    await tester.tap(_row(-1));
    await tester.pump();
    final callback = tester.widget<FilledButton>(_confirm).onPressed;
    callback?.call();
    callback?.call();
    await tester.pumpAndSettle();
    expect(results.length, 1);
    expect(find.text('打开'), findsOneWidget);
  });

  testWidgets('采购项目实际入口确认后带入名称单价单位和 ID，保留数量', (tester) async {
    final items = <PurchaseItem?>[];
    await _mount(tester, _Materials(), onItem: items.add);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 磨头'), findsOneWidget);
    await tester.tap(_row(-1));
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(find.byType(PurchaseMaterialPicker), findsNothing);
    final fields =
        tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();
    expect(
      fields.map((field) => field.controller?.text),
      containsAll(['印模材', '0', '桶', '3']),
    );
    final save = find.widgetWithText(ElevatedButton, '更新');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(items.single?.materialId, -1);
    expect(items.single?.quantity, 3);
    expect(items.single?.unitPrice, 0);
    expect(items.single?.unit, '桶');
  });

  for (final width in [320.0, 400.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$width 宽、$scale 倍字体、键盘下列表可滚动且确认可见', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final materials =
            _Materials()
              ..data = List.generate(
                25,
                (i) => _materials.first.copyWith(
                  id: i + 10,
                  materialName: '长名称材料 $i',
                ),
              );
        await _mount(tester, materials, scale: scale, onResult: (_) {});
        expect(tester.takeException(), isNull);
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          _row(34),
          300,
          scrollable: find.byType(Scrollable).last,
        );
        final visibleRow = tester
            .getRect(_row(34))
            .intersect(tester.getRect(find.byType(ListView)));
        expect(visibleRow.height, greaterThan(0));
        await tester.tapAt(visibleRow.center);
        await tester.pumpAndSettle();
        expect(find.textContaining('已选 长名称材料 24'), findsOneWidget);
        expect(_confirm.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
