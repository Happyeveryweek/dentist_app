import 'dart:async';

import 'package:dentist_app/features/purchases/widgets/purchase_record_dialog.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/models/purchase_item.dart';
import 'package:dentist_app/models/purchase_record.dart';
import 'package:dentist_app/providers/material_provider.dart';
import 'package:dentist_app/providers/purchase_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Materials extends MaterialProvider {
  @override
  Future<List<DentalMaterial>> getAllMaterials({
    bool forceRefresh = false,
  }) async => [];
}

class _Purchases extends PurchaseProvider {
  Completer<List<PurchaseItem>> pending = Completer<List<PurchaseItem>>();
  @override
  Future<List<PurchaseItem>> getPurchaseItemsByRecordId(int recordId) =>
      pending.future;
}

void main() {
  testWidgets('采购编辑等待或读取失败时不能将未加载明细当作空单，重试后恢复旧明细', (tester) async {
    final purchases = _Purchases();
    final materials = _Materials();
    addTearDown(purchases.dispose);
    addTearDown(materials.dispose);
    await tester.binding.setSurfaceSize(const Size(1000, 1300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PurchaseProvider>.value(value: purchases),
          ChangeNotifierProvider<MaterialProvider>.value(value: materials),
        ],
        child: MaterialApp(
          home: PurchaseRecordDialog(
            record: PurchaseRecord(
              id: 7,
              purchaseDate: DateTime(2024, 3, 5),
              totalQuantity: 1,
              totalAmount: 10,
              supplier: '原供应商',
              notes: '原备注',
              doctor: '原医生',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final update = find.widgetWithText(ElevatedButton, '更新');
    expect(tester.widget<ElevatedButton>(update).onPressed, isNull);
    purchases.pending.completeError(StateError('隔离明细读取失败'));
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(update).onPressed, isNull);
    expect(find.text('采购明细读取失败，请重试'), findsOneWidget);
    expect(find.text('删除空采购单？'), findsNothing);
    purchases.pending = Completer<List<PurchaseItem>>();
    await tester.tap(find.text('重试'));
    await tester.pump();
    purchases.pending.complete([
      PurchaseItem(
        id: 8,
        purchaseRecordId: 7,
        materialName: '原采购明细',
        quantity: 1,
        unitPrice: 10,
        totalPrice: 10,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('原采购明细'), findsOneWidget);
    expect(find.text('原备注'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(update).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
