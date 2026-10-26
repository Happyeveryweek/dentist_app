import 'package:dentist_app_windows/features/materials/widgets/material_form_dialog.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _CaptureProvider extends MaterialProvider {
  MaterialInfo? saved;
  @override
  Future<bool> updateMaterial(MaterialInfo material) async {
    saved = material;
    return false;
  }
}

void main() {
  testWidgets('仅修改材料名称保留表单未提供的规格、最低库存和创建时间', (tester) async {
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
    final provider = _CaptureProvider();
    addTearDown(provider.dispose);
    final original = MaterialInfo(
        id: 1,
        materialName: '旧名称',
        materialType: '其他',
        unit: null,
        specification: '0.5g',
        minStock: 7,
        createdAt: DateTime(2026, 1, 2));
    await tester.pumpWidget(ChangeNotifierProvider<MaterialProvider>.value(
        value: provider,
        child: MaterialApp(
            theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
            home: Scaffold(
                body: MaterialFormDialog(
                    material: original,
                    materialTypes: const ['其他'],
                    onSuccess: () {},
                    fixMaybeDecoded: (value) => value ?? '')))));
    await tester.enterText(find.byType(TextField).first, '新名称');
    await tester.tap(find.text('保存修改'));
    await tester.pump();
    final saved = provider.saved;
    expect(saved, isNotNull);
    expect(saved?.materialName, '新名称');
    expect(saved?.specification, '0.5g');
    expect(saved?.minStock, 7);
    expect(saved?.createdAt, original.createdAt);
    expect(saved?.materialCode, isNull);
    expect(saved?.description, isNull);
    expect(saved?.unit, isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
