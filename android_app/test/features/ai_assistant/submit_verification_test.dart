import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:flutter_test/flutter_test.dart';

DraftItem _i(
  String id,
  String label,
  String kind,
  String group,
  String src, {
  String? name,
}) => DraftItem(
  id: id,
  label: label,
  kind: kind,
  action: DraftAction.create,
  source: src,
  fields: {if (name != null) 'name': name},
  groupKey: group,
);

EntryDraft _draft() => EntryDraft(
  version: 1,
  mode: AiSessionMode.patient,
  scopes: const {AiScope.patient},
  items: [
    // 草稿顺序故意打乱
    _i('p2', '患者 1', 'patient', 'g2', 'img-1 第 5 行', name: '乙'),
    _i('c2', '收费 1', 'charge', 'g2', 'img-1 第 5 行'),
    _i('p1', '患者 2', 'patient', 'g1', 'img-1 第 2 行', name: '甲'),
    _i('c1', '收费 2', 'charge', 'g1', 'img-1 第 2 行'),
    _i('p3', '患者 3', 'patient', 'g3', 'img-2 第 1 行', name: '丙'),
  ],
);

void main() {
  test('纸上编号按图片顺序和首行排序，与草稿标签无关', () {
    final d = _draft();
    final order = paperOrder(d, ['img-1', 'img-2']);
    expect(order[recordKeyOf(d.byLabel('患者 2')!)], 1);
    expect(order[recordKeyOf(d.byLabel('患者 1')!)], 2);
    expect(order[recordKeyOf(d.byLabel('患者 3')!)], 3);
  });

  test('编号在记录被锁定后不变', () {
    final d = _draft();
    final before = paperOrder(d, ['img-1', 'img-2']);
    d.byLabel('患者 2')!
      ..skipped = true
      ..blockReason = recordSubmittedReason;
    expect(paperOrder(d, ['img-1', 'img-2']), before);
  });

  test('收费/预约序号：单项不标，多项 1、2', () {
    expect(subItemLabel(0, 1), '');
    expect(subItemLabel(1, 3), '2');
  });

  group('只有回查通过才算已录入', () {
    test('全部成功状态才生成回执', () {
      final d = _draft();
      final ok = recordsFromResults(
        draft: d,
        submittedItems: [d.byLabel('患者 2')!, d.byLabel('收费 2')!],
        results: ['患者 2：主库已确认。患者编号 1', '收费 2：主库已确认。财务主记录 3'],
        at: DateTime(2026, 10, 20),
      );
      expect(ok, hasLength(1));
    });

    test('回查不一致或未知状态都不算录入', () {
      final d = _draft();
      for (final state in ['结果待核实', '写入失败', '奇怪状态']) {
        final done = recordsFromResults(
          draft: d,
          submittedItems: [d.byLabel('患者 2')!, d.byLabel('收费 2')!],
          results: ['患者 2：主库已确认。患者编号 1', '收费 2：$state。回查没有对上金额'],
          at: DateTime(2026, 10, 20),
        );
        expect(done, isEmpty, reason: state);
      }
    });

    test('少一项回执也不算录入', () {
      final d = _draft();
      final done = recordsFromResults(
        draft: d,
        submittedItems: [d.byLabel('患者 2')!, d.byLabel('收费 2')!],
        results: ['患者 2：主库已确认。患者编号 1'],
        at: DateTime(2026, 10, 20),
      );
      expect(done, isEmpty);
    });
  });

  test('结果汇总与提示文案', () {
    final d = _draft();
    final order = paperOrder(d, ['img-1', 'img-2']);
    final outcome = recordOutcome(
      draft: d,
      submittedItems: d.items,
      results: [
        '患者 2：主库已确认。患者编号 1',
        '收费 2：主库已确认。财务主记录 3',
        '患者 1：主库已确认。患者编号 2',
        '收费 1：结果待核实。回查没有对上金额',
        '患者 3：写入失败。缺少姓名',
      ],
      succeededKeys: {recordKeyOf(d.byLabel('患者 2')!)},
      order: order,
    );
    expect(outcome.succeeded.values.single, '患者1 甲');
    expect(outcome.failed, hasLength(2));
    final text = submitToastMessage(outcome);
    expect(text, startsWith('成功 1 条，失败 2 条'));
    expect(text, contains('患者2 乙：结果待核实（回查没有对上金额）'));

    expect(
      submitToastMessage(
        const RecordSubmitOutcome(succeeded: {'k': '患者3 测试'}, failed: {}),
      ),
      '患者3 测试 录入成功',
    );
    expect(
      submitToastMessage(
        const RecordSubmitOutcome(succeeded: {'a': 'x', 'b': 'y'}, failed: {}),
      ),
      '全部录入成功（2条）',
    );
    expect(
      submitToastMessage(
        const RecordSubmitOutcome(succeeded: {}, failed: {'a': ('x', '网络断开')}),
      ),
      '录入失败：网络断开',
    );
  });

  test('患者更新回查：写入字段不一致即失败', () {
    expect(
      patientWriteMismatch(
        {'phone': '138', 'age': 30, 'updated_at': 'x'},
        {'phone': '138', 'age': 30},
      ),
      isNull,
    );
    expect(patientWriteMismatch({'phone': '138'}, {'phone': '139'}), '电话');
  });
}
