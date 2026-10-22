import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/features/ai_assistant/widgets/record_correction_status.dart';

Widget _host(RecordCorrectionStatus status, {VoidCallback? retry}) =>
    MaterialApp(
      home: Scaffold(
        body: RecordCorrectionBar(
          status: status,
          onRetry: retry,
          onDismiss: () {},
        ),
      ),
    );

void main() {
  testWidgets('进行中：显示进度和文案，没有重试', (tester) async {
    await tester.pumpWidget(
      _host(const RecordCorrectionStatus(RecordCorrectionState.running)),
    );
    expect(find.text('正在按补充修改这条…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('成功：显示改动摘要', (tester) async {
    await tester.pumpWidget(
      _host(
        const RecordCorrectionStatus(
          RecordCorrectionState.done,
          message: '收费 1 支付方式：空 → 现金',
        ),
      ),
    );
    expect(find.text('已更新：收费 1 支付方式：空 → 现金'), findsOneWidget);
  });

  testWidgets('失败：显示错误并可重试', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      _host(
        const RecordCorrectionStatus(
          RecordCorrectionState.failed,
          message: '网络超时',
          retryText: '支付方式是现金',
        ),
        retry: () => retried++,
      ),
    );
    expect(find.text('修改失败：网络超时'), findsOneWidget);
    await tester.tap(find.text('重试'));
    expect(retried, 1);
  });

  test('滚动锚定：卡片被上方新内容推下多少就补多少，并夹在范围内', () {
    expect(
      anchoredScrollOffset(
        current: 300,
        cardTopBefore: 120,
        cardTopAfter: 260,
        min: 0,
        max: 2000,
      ),
      440,
    );
    expect(
      anchoredScrollOffset(
        current: 300,
        cardTopBefore: 120,
        cardTopAfter: 260,
        min: 0,
        max: 400,
      ),
      400,
    );
    expect(
      anchoredScrollOffset(
        current: 10,
        cardTopBefore: 200,
        cardTopAfter: 50,
        min: 0,
        max: 400,
      ),
      0,
    );
  });

  testWidgets('上方插入消息后，按锚定补偿让卡片留在视口原位', (tester) async {
    final scroll = ScrollController();
    final card = GlobalKey();
    var extra = 0;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, s) {
              set = s;
              return ListView(
                controller: scroll,
                children: [
                  for (var i = 0; i < 10 + extra; i++)
                    SizedBox(height: 80, child: Text('消息 $i')),
                  SizedBox(key: card, height: 200, child: const Text('记录卡片')),
                  const SizedBox(height: 1200),
                ],
              );
            },
          ),
        ),
      ),
    );
    scroll.jumpTo(600);
    await tester.pump();
    double top() => tester.getTopLeft(find.byKey(card)).dy;
    final before = top();
    set(() => extra = 3);
    await tester.pump();
    final after = top();
    expect(after, isNot(before));
    final p = scroll.position;
    scroll.jumpTo(
      anchoredScrollOffset(
        current: p.pixels,
        cardTopBefore: before,
        cardTopAfter: after,
        min: p.minScrollExtent,
        max: p.maxScrollExtent,
      ),
    );
    await tester.pump();
    expect(top(), before);
  });
}
