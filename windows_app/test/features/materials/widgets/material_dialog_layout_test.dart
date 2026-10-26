import 'package:dentist_app_windows/features/materials/widgets/material_detail_dialog.dart';
import 'package:dentist_app_windows/features/materials/widgets/material_form_dialog.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _StubProvider extends MaterialProvider {
  @override
  Future<String> getNextMaterialCode() async => 'M100';

  @override
  Future<bool> updateMaterial(MaterialInfo material) async => false;
}

void main() {
  setUp(() {
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
  });

  Widget wrap(Widget child) {
    final provider = _StubProvider();
    addTearDown(provider.dispose);
    return ChangeNotifierProvider<MaterialProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets('添加材料对话框：紫粉头 + 双列标签 + 添加按钮，无溢出', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(MaterialFormDialog(
      materialTypes: const ['其他', '耗材'],
      onSuccess: () {},
      fixMaybeDecoded: (v) => v ?? '',
    )));
    await tester.pump();

    expect(find.text('添加材料'), findsOneWidget);
    expect(find.text('材料名称'), findsOneWidget);
    expect(find.text('材料编码'), findsOneWidget);
    expect(find.text('材料类型'), findsOneWidget);
    expect(find.text('单价 (元)'), findsOneWidget);
    expect(find.text('数量'), findsOneWidget);
    expect(find.text('单位'), findsOneWidget);
    expect(find.text('供应商'), findsOneWidget);
    expect(find.text('描述'), findsOneWidget);
    expect(find.text('添加'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑材料对话框：保存修改按钮', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final material = MaterialInfo(
      id: 1,
      materialName: '树脂',
      materialCode: 'M012',
      materialType: '其他',
      unit: '个',
      stockQuantity: 1,
    );
    await tester.pumpWidget(wrap(MaterialFormDialog(
      material: material,
      materialTypes: const ['其他'],
      onSuccess: () {},
      fixMaybeDecoded: (v) => v ?? '',
    )));
    await tester.pump();
    expect(find.text('编辑材料'), findsOneWidget);
    expect(find.text('保存修改'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('查看材料对话框：只读灰底 + 关闭/复制编码/编辑', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final material = MaterialInfo(
      id: 2,
      materialName: '扳手',
      materialCode: 'M018',
      materialType: '器械',
      unit: '把',
      defaultPrice: 88,
      stockQuantity: 3,
      supplier: '某供应商',
      description: '说明',
    );
    await tester.pumpWidget(wrap(MaterialDetailDialog(
      material: material,
      onEdit: () {},
      fixMaybeDecoded: (v) => v ?? '',
    )));
    await tester.pump();

    expect(find.text('查看材料'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
    expect(find.text('复制编码'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('扳手'), findsOneWidget);
    expect(find.text('M018'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('material-detail-copy')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // 不在 Windows 桌面测试里 await Clipboard.getData（会挂起）；只断言无异常且按钮仍在。
    expect(find.byKey(const ValueKey('material-detail-copy')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
