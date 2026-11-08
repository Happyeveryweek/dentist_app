import 'package:dentist_app_windows/features/financial/widgets/financial_form_dialog.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_record_edit_dialog.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_item_editor.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/providers/financial_provider.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Financials extends FinancialProvider {
  _Financials(this.record, this.items);
  FinancialRecord record;
  List<FinancialItem> items;
  final saved = <FinancialItem>[];
  @override
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int id) async =>
      List.of(items);
  @override
  Future<List<FinancialRecord>> getFinancialRecordsByPatientId(int id) async =>
      [record];
  @override
  Future<FinancialRecord?> getFinancialRecordById(int id) async => record;
  @override
  Future<int> addFinancialItem(FinancialItem item) async {
    saved.add(item);
    items.add(item);
    return 99;
  }

  @override
  Future<bool> updateFinancialItem(FinancialItem item) async {
    saved.add(item);
    items = items.map((old) => old.id == item.id ? item : old).toList();
    return true;
  }

  @override
  Future<bool> updateFinancialRecord(FinancialRecord value) async {
    record = value;
    return true;
  }

  @override
  Future<void> updatePatientFinancialSummary(int id) async {}
}

void main() {
  setUp(() {
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
  });
  for (final table in [false, true]) {
    for (final adding in [false, true]) {
      testWidgets(
          '${table ? '整单' : '单项'}${adding ? '新增' : '编辑'}使用共同编辑器并保留保存归属和历史字段',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(1300, 1300));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final created = DateTime(2020, 1, 2);
        final oldDate = DateTime(2022, 3, 4);
        final record = FinancialRecord(
            id: 7,
            patientId: 3,
            totalQuantity: 1,
            notes: '原备注',
            createdAt: created,
            updatedAt: created);
        final oldItem = FinancialItem(
            id: 11,
            financialRecordId: 7,
            itemName: '原项目',
            paymentMethod: null,
            itemPrice: 60,
            processingFee: 0,
            quantity: 1,
            totalPrice: 20,
            chargeDate: oldDate,
            createdAt: created,
            updatedAt: created);
        final provider = _Financials(record, [oldItem]);
        addTearDown(provider.dispose);
        final patient = Patient(
            id: 3,
            name: '测试患者',
            age: 30,
            gender: '女',
            phone: '',
            firstVisitDate: created);
        await tester.pumpWidget(ChangeNotifierProvider<FinancialProvider>.value(
            value: provider,
            child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(
                    body: Builder(
                        builder: (context) => TextButton(
                            onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => table
                                    ? FinancialRecordEditDialog(
                                        patient: patient,
                                        record: record,
                                        initialItems: [oldItem])
                                    : FinancialFormDialog(
                                        contextPatient: patient,
                                        record: adding ? null : record,
                                        item: adding ? null : oldItem,
                                        showNotesField: false,
                                        notifyOnSave: false)),
                            child: const Text('打开收费')))))));
        await tester.tap(find.text('打开收费'));
        await tester.pumpAndSettle();
        if (table) {
          await tester
              .tap(adding ? find.text('+ 添加收费项') : find.byTooltip('编辑').first);
          await tester.pumpAndSettle();
        }
        expect(find.byType(FinancialItemEditor), findsOneWidget);
        final name = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == '收费项目');
        final amounts = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == '0');
        await tester.enterText(name, '明确填写项目');
        for (var i = 0; i < 3; i++) {
          await tester.enterText(amounts.at(i), ['12.34', '7.89', '0.45'][i]);
        }
        await tester.pump();
        await tester.tap(table ? find.byTooltip('保存') : find.text('保存').last);
        await tester.pumpAndSettle();
        expect(provider.saved, hasLength(1));
        final saved = provider.saved.single;
        expect(saved.financialRecordId, 7);
        expect(saved.itemName, '明确填写项目');
        expect(saved.itemPrice, 12.34);
        expect(saved.totalPrice, 7.89);
        expect(saved.processingFee, .45);
        expect(provider.record.createdAt, created);
        expect(provider.record.notes, '原备注');
        if (adding) {
          expect(saved.id, isNull);
          expect(provider.items.first.createdAt, created);
          expect(provider.items.first.chargeDate, oldDate);
        } else {
          expect(saved.id, 11);
          expect(saved.createdAt, created);
          expect(saved.chargeDate, oldDate);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 4));
      });
    }
  }
}
