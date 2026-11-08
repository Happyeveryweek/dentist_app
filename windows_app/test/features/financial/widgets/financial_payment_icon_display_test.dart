import 'package:dentist_app_windows/features/patients/widgets/patient_detail_financial_widgets.dart';
import 'dart:ui' as ui;
import 'package:dentist_app_windows/features/financial/widgets/financial_payment_method_icon.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../../support/semantics_update_recorder.dart';

Widget recordCard(List<FinancialItem> items, {int id = 1}) =>
    PatientFinancialRecordCard(
        record: FinancialRecord(
            id: id,
            patientId: 1,
            totalQuantity: items.length,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)),
        items: items,
        patient: Patient(
            id: 1,
            name: '测试患者',
            age: 30,
            gender: '女',
            phone: '',
            firstVisitDate: DateTime(2026)),
        patientTotalReceivable: 100,
        canViewRecords: true,
        onView: () {},
        onEdit: () {},
        onDelete: () {},
        onPermissionDenied: () {});
FinancialItem item(String? method, {int id = 1}) => FinancialItem(
    id: id,
    financialRecordId: 1,
    itemName: '项目$id',
    paymentMethod: method,
    itemPrice: 100,
    totalPrice: 50,
    processingFee: 0,
    quantity: 1,
    chargeDate: DateTime(2026, 11, 7),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));

void main() {
  final binding = SemanticsRecordingBinding();
  for (final method in [
    ('wechat', '微信', 'assets/icons/微信.png'),
    ('alipay', '支付宝', 'assets/icons/支付宝.png'),
    ('cash', '现金', 'assets/icons/现金.png'),
  ]) {
    testWidgets('${method.$2} 收费方式仅显示图标，表头名称明确', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: SingleChildScrollView(
                  child: recordCard([item(method.$1)])))));
      await tester.pumpAndSettle();
      expect(find.text('收费方式'), findsOneWidget);
      expect(find.text('方式'), findsNothing);
      expect(find.text(method.$2), findsNothing);
      final icons = find.byWidgetPredicate((w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName == method.$3);
      expect(icons, findsOneWidget);
      expect(tester.getSize(icons), const Size(20, 20));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('未填写或未选择收费方式时保持空白，不显示默认文字', (tester) async {
    for (final method in [null, '', '__none__']) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: FinancialPaymentMethodIcon(paymentMethod: method))));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.byType(Tooltip), findsNothing);
      expect(find.text('微信'), findsNothing);
    }
  });
  testWidgets('收费图标悬停、筛选、滚动及关闭重开保持语义节点可达', (tester) async {
    binding.resetRecording();
    final semantics = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(1250, 950));
    try {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      child: const Text('打开收费'),
                      onPressed: () {
                        var query = '';
                        showDialog<void>(
                            context: context,
                            builder: (dialogContext) => StatefulBuilder(
                                builder: (context, setState) => Dialog(
                                    child: SizedBox(
                                        width: 1100,
                                        height: 800,
                                        child: Column(children: [
                                          Row(children: [
                                            Expanded(
                                                child: TextField(
                                                    onChanged: (v) => setState(
                                                        () => query = v))),
                                            IconButton(
                                                onPressed: () => Navigator.pop(
                                                    dialogContext),
                                                icon: const Icon(Icons.close)),
                                          ]),
                                          Expanded(
                                              child: ListView(children: [
                                            for (var i = 0; i < 6; i++)
                                              if (query.isEmpty ||
                                                  '$i'.contains(query))
                                                recordCard([
                                                  item('wechat'),
                                                  item('alipay', id: 2),
                                                  item('cash', id: 3)
                                                ], id: i + 1),
                                          ])),
                                        ])))));
                      })))));
      await tester.tap(find.text('打开收费'));
      await tester.pumpAndSettle();
      final mouse =
          await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final name in ['微信', '支付宝', '现金']) {
        await mouse
            .moveTo(tester.getCenter(find.byTooltip(name).hitTestable().first));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 200));
        expect(binding.failures, isEmpty, reason: '悬停$name');
      }
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(binding.failures, isEmpty, reason: '滚动');
      await tester.enterText(find.byType(TextField), '0');
      await tester.pumpAndSettle();
      expect(binding.failures, isEmpty, reason: '筛选');
      await mouse.removePointer();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开收费'));
      await tester.pumpAndSettle();
      expect(binding.failures, isEmpty, reason: '关闭重开');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      semantics.dispose();
      await tester.binding.setSurfaceSize(null);
    }
  });
}
