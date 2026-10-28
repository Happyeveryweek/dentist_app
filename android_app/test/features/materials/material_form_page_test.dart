import 'package:dentist_app/features/materials/widgets/material_form_sheet.dart';
import 'package:dentist_app/features/materials/widgets/material_ui_style.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/providers/material_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _MaterialProvider extends MaterialProvider {
  DentalMaterial? saved;
  @override
  Future<String> getNextMaterialCode() async => 'M329';
  @override
  Future<int> addMaterial(DentalMaterial material) async {
    saved = material;
    return 329;
  }

  @override
  Future<int> updateMaterial(DentalMaterial material) async {
    saved = material;
    return 1;
  }
}

Future<void> _open(
  WidgetTester tester,
  _MaterialProvider provider, {
  DentalMaterial? material,
  double scale = 1,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<MaterialProvider>.value(
      value: provider,
      child: MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child ?? const SizedBox(),
            ),
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<bool>(
                          builder: (_) => MaterialFormPage(material: material),
                        ),
                      ),
                  child: const Text('打开'),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('添加材料自动编码，数量价格联动且新增仍走 Provider', (tester) async {
    final provider = _MaterialProvider();
    addTearDown(provider.dispose);
    await _open(tester, provider);
    expect(find.text('M329'), findsOneWidget);
    expect(
      tester.widget<AppBar>(find.byType(AppBar).last).backgroundColor,
      Colors.white,
    );
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '新材料');
    await tester.enterText(fields.at(2), '3');
    await tester.enterText(fields.at(3), '12.5');
    await tester.pump();
    expect(find.text('¥37.5'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, '添加材料'));
    await tester.pumpAndSettle();
    expect(provider.saved?.materialName, '新材料');
    expect(provider.saved?.materialCode, 'M329');
    expect(provider.saved?.stockQuantity, 3);
    expect(provider.saved?.defaultPrice, 12.5);
    expect(find.text('打开'), findsOneWidget);
  });

  testWidgets('编辑只改可见字段并保留 NULL 单位、规格、最低库存', (tester) async {
    final provider = _MaterialProvider();
    addTearDown(provider.dispose);
    await _open(
      tester,
      provider,
      material: DentalMaterial(
        id: 9,
        materialName: '旧材料',
        unit: null,
        specification: '原规格',
        minStock: 5,
      ),
    );
    expect(find.text('单位 · 未设置'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '新名称');
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(provider.saved?.materialName, '新名称');
    expect(provider.saved?.unit, isNull);
    expect(provider.saved?.specification, '原规格');
    expect(provider.saved?.minStock, 5);
    expect(provider.saved?.id, 9);
  });

  testWidgets('选择非常用单位后可回显，取消不调用保存', (tester) async {
    final provider = _MaterialProvider();
    addTearDown(provider.dispose);
    await _open(
      tester,
      provider,
      material: DentalMaterial(materialName: '原材料', unit: '毫升'),
    );
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '毫升')).selected,
      isTrue,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, '盒'));
    await tester.pump();
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '盒')).selected,
      isTrue,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(provider.saved, isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('材料表单在 320 宽度和 $scale 倍字体下键盘打开仍可操作', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final provider = _MaterialProvider();
      addTearDown(provider.dispose);
      await _open(
        tester,
        provider,
        material: DentalMaterial(
          materialName: '材料',
          unit: '自定义长单位',
          materialType: '根管治疗器械',
        ),
        scale: scale,
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(ElevatedButton, '保存修改');
      expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(540));
      final button = tester.widget<ElevatedButton>(save);
      expect(
        button.style?.backgroundColor?.resolve({}),
        MaterialUiStyle.accent,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
