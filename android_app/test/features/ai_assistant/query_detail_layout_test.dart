import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/widgets/query_result_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    for (final width in [320.0, 400.0]) {
      testWidgets('查询详情 $width 宽度、$scale 倍字号：分组显示和中文支付方式', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child ?? const SizedBox.shrink(),
                ),
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      child: const Text('查看患者'),
                      onPressed:
                          () => showQueryRecordSheet(
                            context: context,
                            record: const QueryRecord(
                              kind: 'patient',
                              title: '测试患者',
                              patientId: 1,
                            ),
                            load:
                                (_) async => {
                                  'patient': {
                                    'id': 1,
                                    'name': '测试患者',
                                    'gender': '女',
                                    'age': 30,
                                    'first_visit_date': '2026-10-22 00:00:00',
                                    'dental_condition': jsonEncode({
                                      'date-1': '2026-10-22',
                                      'chart1-top-left-1': '6',
                                      'chart1-note-1': '复诊',
                                    }),
                                  },
                                  'charges': [
                                    {
                                      'item_name': '根管治疗及复诊项目',
                                      'charge_date': '2026-10-22',
                                      'item_price': 200,
                                      'total_price': 100,
                                      'payment_method': 'wechat',
                                    },
                                    {
                                      'item_name': '补牙',
                                      'charge_date': '2026-10-22',
                                      'item_price': 80,
                                      'total_price': 80,
                                      'payment_method': 'cash',
                                    },
                                    {
                                      'item_name': '检查',
                                      'charge_date': '2026-10-22',
                                      'item_price': 50,
                                      'total_price': 50,
                                      'payment_method': 'alipay',
                                    },
                                  ],
                                  'appointments': [
                                    {
                                      'date': '2026-10-23',
                                      'time': '10:30',
                                      'status': '待就诊',
                                      'doctor': '测试医生',
                                      'items': ['复诊'],
                                      'notes': '预约备注内容应完整换行显示',
                                    },
                                  ],
                                },
                          ),
                    ),
                  ),
            ),
          ),
        );
        await tester.tap(find.text('查看患者'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final scrollable = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(
          find.text('支付方式：微信'),
          180,
          scrollable: scrollable,
        );
        expect(find.text('支付方式：微信'), findsOneWidget);
        expect(find.textContaining('wechat'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('支付方式：支付宝'),
          180,
          scrollable: scrollable,
        );
        expect(find.text('支付方式：现金'), findsOneWidget);
        expect(find.text('支付方式：支付宝'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('预约备注内容应完整换行显示'),
          180,
          scrollable: scrollable,
          maxScrolls: 15,
        );
        expect(find.text('项目：复诊'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
