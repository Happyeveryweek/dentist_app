import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/widgets/query_result_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final kind in [
    'purchase',
    'appointment',
    'charge',
    'material',
    'debt',
    'summary',
  ]) {
    for (final scale in [1.0, 2.0]) {
      for (final width in [320.0, 400.0]) {
        testWidgets('$kind 卡片及详情 $width 宽、$scale 倍字号：长文本和金额完整可读', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final patientRelated =
              kind == 'appointment' || kind == 'charge' || kind == 'debt';
          final record = QueryRecord(
            kind: kind,
            title: '很长的供应商或患者材料名称需要自动换行完整展示',
            patientId: patientRelated ? 1 : null,
            subtitle: '2026-10-22',
            amount:
                kind == 'purchase' || kind == 'charge' || kind == 'debt'
                    ? '¥123456789012345.67'
                    : null,
            badge: kind == 'appointment' ? '已取消' : null,
            fields: const [
              ['项目说明', '很长的项目说明与备注文字应完整换行显示'],
              ['支付方式', '微信'],
            ],
            detailSections:
                patientRelated
                    ? const []
                    : const [
                      QueryDetailSection(
                        title: '测试材料明细',
                        fields: [
                          ['数量', '100 支'],
                          ['单价', '¥8'],
                          ['小计', '¥800'],
                        ],
                      ),
                    ],
          );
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
                      body: ListView(
                        children: [
                          QueryRecordCard(
                            index: 1,
                            record: record,
                            onOpen:
                                () => showQueryRecordSheet(
                                  context: context,
                                  record: record,
                                  // 删除患者或副本尚未包含患者时，仍能查看本条查询快照。
                                  load: (_) async => null,
                                ),
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text(record.title));
          await tester.pumpAndSettle();
          expect(find.text('本条${queryKindLabel(kind)}'), findsOneWidget);
          expect(tester.takeException(), isNull);
          final bodyScroll = find.byType(Scrollable).last;
          if (patientRelated) {
            await tester.scrollUntilVisible(
              find.textContaining('本地副本中找不到'),
              200,
              scrollable: bodyScroll,
              maxScrolls: 30,
            );
            expect(find.byType(CircularProgressIndicator), findsNothing);
          } else {
            await tester.scrollUntilVisible(
              find.text('100 支', findRichText: true),
              200,
              scrollable: bodyScroll,
              maxScrolls: 30,
            );
            expect(find.text('100 支', findRichText: true), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('返回对话'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('旧采购会话明细缺失时明确提示重新查询', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => TextButton(
                child: const Text('查看'),
                onPressed:
                    () => showQueryRecordSheet(
                      context: context,
                      record: const QueryRecord(
                        kind: 'purchase',
                        title: '旧采购结果',
                      ),
                      load: (_) async => null,
                    ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.textContaining('历史结果未保存采购明细'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
