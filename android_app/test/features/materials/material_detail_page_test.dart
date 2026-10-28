import 'package:dentist_app/features/materials/widgets/material_detail_sheet.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/features/materials/widgets/material_ui_style.dart';
import 'package:dentist_app/widgets/list_card_icon_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('材料单位为 NULL 时显示未设置，不显示默认单位或 null', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MaterialDetailPage(
          material: DentalMaterial(materialName: '历史材料', unit: null),
          onEdit: () async => false,
          onDelete: () async => false,
        ),
      ),
    );
    expect(find.text('未设置'), findsWidgets);
    expect(find.text('null'), findsNothing);
    expect(find.text('个'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('材料详情展示名称、分组信息和编辑删除', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MaterialDetailPage(
          material: DentalMaterial(
            materialName: '阿莫西林胶囊',
            materialCode: 'M001',
            materialType: '药品',
            unit: '盒',
            defaultPrice: 12,
            stockQuantity: 3,
            supplier: '华南医药',
            description: '口服抗生素',
            createdAt: DateTime(2026, 8, 8, 9, 30),
          ),
          onEdit: () async => false,
          onDelete: () async => false,
        ),
      ),
    );

    expect(find.text('材料详情'), findsOneWidget);
    expect(find.text('阿莫西林胶囊'), findsOneWidget);
    expect(find.text('M001'), findsWidgets);
    expect(find.text('基本信息'), findsOneWidget);
    expect(find.text('材料概览'), findsOneWidget);
    expect(find.text('¥36'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('材料描述'), 150);
    expect(find.text('材料描述'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('记录时间'), 200);
    expect(find.text('记录时间'), findsOneWidget);
    expect(find.byTooltip('编辑材料'), findsOneWidget);
    expect(find.byTooltip('删除材料'), findsOneWidget);
    final deleteButton = tester.widget<ListCardIconAction>(
      find.widgetWithIcon(ListCardIconAction, Icons.delete_outline),
    );
    expect(deleteButton.iconColor, MaterialUiStyle.danger);
    expect(
      tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
      Colors.white,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情保留小数价格，顶部编辑仍调用原回调', (tester) async {
    var edits = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MaterialDetailPage(
          material: DentalMaterial(
            materialName: '牙胶尖',
            defaultPrice: 12.5,
            stockQuantity: 18,
          ),
          onEdit: () async {
            edits++;
            return false;
          },
          onDelete: () async => false,
        ),
      ),
    );
    expect(find.text('¥12.5'), findsOneWidget);
    expect(find.text('¥225'), findsOneWidget);
    await tester.tap(find.byTooltip('编辑材料'));
    await tester.pump();
    expect(edits, 1);
    expect(find.text('材料详情'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('详情在 320 宽度和 $scale 倍字体下无溢出', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child ?? const SizedBox(),
              ),
          home: MaterialDetailPage(
            material: DentalMaterial(
              materialName: '很长的材料名称与规格测试',
              materialType: '根管治疗器械',
              defaultPrice: 9999999.99,
              stockQuantity: 9999999,
            ),
            onEdit: () async => false,
            onDelete: () async => false,
          ),
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
