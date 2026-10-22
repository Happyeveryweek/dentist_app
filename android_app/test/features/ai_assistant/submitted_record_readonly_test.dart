import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:dentist_app/features/ai_assistant/widgets/field_choice_tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DraftItem _item(
  String id,
  String label,
  String kind,
  String group, {
  String? name,
}) => DraftItem(
  id: id,
  label: label,
  kind: kind,
  action: DraftAction.create,
  source: 'img-1#1',
  fields: {if (name != null) 'name': name},
  groupKey: group,
);

EntryDraft _draft() {
  final items = [
    _item('p1', '患者 1', 'patient', 'g1', name: '测试1'),
    _item('c1', '收费 1', 'charge', 'g1'),
    _item('p2', '患者 2', 'patient', 'g2', name: '测试2'),
    _item('c2', '收费 2', 'charge', 'g2'),
  ];
  // 测试1 已录入
  for (final i in items.where((i) => i.groupKey == 'g1')) {
    i.skipped = true;
    i.blockReason = recordSubmittedReason;
  }
  return EntryDraft(
    version: 1,
    mode: AiSessionMode.patient,
    scopes: const {AiScope.patient},
    items: items,
  );
}

void main() {
  group('已录入记录只读', () {
    test('同组的收费等条目也算锁定', () {
      final d = _draft();
      expect(recordLocked(d, const {}, d.byLabel('收费 1')!), isTrue);
      expect(recordLocked(d, const {}, d.byLabel('患者 1')!), isTrue);
      expect(recordLocked(d, const {}, d.byLabel('收费 2')!), isFalse);
    });

    test('resolveDraftItem 不改已录入条目', () {
      final d = _draft();
      expect(resolveDraftItem(d, 'c1', {'payment': '现金'}), isFalse);
    });

    test('聊天点名已录入记录会被拦下', () {
      final d = _draft();
      expect(lockedChatTarget(d, const {}, '收费 1 实收 50')?.id, 'c1');
      expect(lockedChatTarget(d, const {}, '测试1 地址用新的')?.id, 'p1');
      expect(lockedChatTarget(d, const {}, '第1条电话改成13800000000')?.id, 'p1');
    });

    test('点名未录入记录照常放行', () {
      final d = _draft();
      expect(lockedChatTarget(d, const {}, '测试2 地址用新的'), isNull);
      expect(lockedChatTarget(d, const {}, '收费 2 实收 50'), isNull);
      expect(lockedChatTarget(d, const {}, '全部录入'), isNull);
    });
  });

  testWidgets('只读切换按钮：不显示切换图标，点了不变', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: FieldChoiceSwitch(conflict: true, usePaper: true)),
      ),
    );
    expect(find.text('新'), findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz), findsNothing);
    expect(find.byType(InkWell), findsNothing);
  });
}
