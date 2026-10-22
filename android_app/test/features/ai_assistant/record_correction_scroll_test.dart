import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';

/// 复现草稿页结构：对话流在上、记录卡片在下，单条补充往对话流里追加
/// 用户补充 / 进度块 / 助手回复，同时卡片上出现状态行。
class _Harness extends StatefulWidget {
  const _Harness({super.key, required this.filter, required this.scroll});
  final bool filter;
  final ScrollController scroll;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final lines = <AiChatLine>[
    for (var i = 0; i < 6; i++) AiChatLine('assistant', '消息 $i'),
  ];
  int? scopedStart;
  final scoped = Set<AiChatLine>.identity();
  String? status;

  void startCorrection() => setState(() {
    scopedStart = lines.length;
    lines.add(const AiChatLine('user', '补充 · 王新客：性别是男'));
    lines.add(const AiChatLine('assistant', '进度'));
    status = '正在按补充修改这条…';
  });

  void finishCorrection() => setState(() {
    lines.add(const AiChatLine('assistant', '已更新 王新客 的资料'));
    scoped.addAll(lines.skip(scopedStart!));
    scopedStart = null;
    status = '已更新：患者 2 性别：女 → 男';
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: widget.scroll,
      children: [
        for (var i = 0; i < lines.length; i++)
          if (!widget.filter ||
              !chatLineHiddenInDraft(
                lines[i],
                index: i,
                scopedStart: scopedStart,
                scoped: scoped,
              ))
            SizedBox(height: 140, child: Text(lines[i].text)),
        for (var i = 0; i < 3; i++) const SizedBox(height: 260),
        Column(
          key: const ValueKey('card-王新客'),
          children: [
            const SizedBox(height: 120, child: Text('王新客')),
            if (status != null) SizedBox(height: 30, child: Text(status!)),
            const SizedBox(height: 200),
          ],
        ),
        const SizedBox(height: 1500),
      ],
    );
  }
}

Future<(double, double)> _run(
  WidgetTester tester, {
  required bool filter,
}) async {
  final scroll = ScrollController();
  final key = GlobalKey<_HarnessState>();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: _Harness(key: key, filter: filter, scroll: scroll)),
    ),
  );
  scroll.jumpTo(1200);
  await tester.pump();
  final card = find.byKey(const ValueKey('card-王新客'));
  final before = tester.getTopLeft(card).dy;
  key.currentState!.startCorrection();
  await tester.pump();
  key.currentState!.finishCorrection();
  await tester.pump();
  await tester.pump();
  // 卡片被推出缓存区时连组件都不在树上了（旧补偿拿不到卡片位置，直接失效）。
  if (card.evaluate().isEmpty) return (before, double.infinity);
  expect(find.text('已更新：患者 2 性别：女 → 男'), findsOneWidget);
  return (before, tester.getTopLeft(card).dy);
}

void main() {
  test('单条补充产生的对话行在草稿页隐藏，普通对话照常显示', () {
    const plain = AiChatLine('user', '全部录入');
    const scopedUser = AiChatLine('user', '补充 · 王新客：性别是男');
    expect(chatLineHiddenInDraft(plain, index: 0), isFalse);
    expect(chatLineHiddenInDraft(scopedUser, index: 0), isTrue);
    expect(chatLineHiddenInDraft(plain, index: 5, scopedStart: 3), isTrue);
    expect(chatLineHiddenInDraft(plain, index: 2, scopedStart: 3), isFalse);
  });

  testWidgets('复现：消息插在卡片上方时，补充完成后卡片被推走', (tester) async {
    final (before, after) = await _run(tester, filter: false);
    expect((after - before).abs(), greaterThan(100));
  });

  testWidgets('修复：单条补充完成后卡片在视口里的位置不变', (tester) async {
    final (before, after) = await _run(tester, filter: true);
    expect(after, moreOrLessEquals(before, epsilon: 2));
  });
}
