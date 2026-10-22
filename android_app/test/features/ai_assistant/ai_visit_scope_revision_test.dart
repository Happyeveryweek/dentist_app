import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 20);

PaperRow _row(int index, String? date, {String? name, String? pay}) => PaperRow(
  imageId: 'img-1',
  rowIndex: index,
  name: name ?? '患者$index',
  visitDate: date,
  paymentMethod: pay,
);

DraftItem _item(String label, Map<String, Object?> fields) => DraftItem(
  id: label,
  label: label,
  kind: label.startsWith('收费') ? 'charge' : 'patient',
  action: DraftAction.create,
  source: 'img-1',
  fields: fields,
);

void main() {
  group('手写日期解析', () {
    test('各种写法，缺年份补默认年', () {
      final want = DateTime(2026, 10, 20);
      for (final raw in [
        '2026-10-20',
        '2026/10/20',
        '2026.10.20',
        '2026年10月20日',
        '10.20',
        '10/20',
        '10-20',
        '10月20日',
        '10 月 20 号',
        '2026-10-20 08:00:00',
        '2026-10-20T08:00:00Z',
      ]) {
        expect(parseDateOnly(raw, defaultYear: 2026), want, reason: raw);
      }
      expect(parseDateOnly('2026-1-5'), DateTime(2026, 1, 5));
      expect(parseDateOnly('2.30', defaultYear: 2026), isNull);
      expect(parseDateOnly('13/1', defaultYear: 2026), isNull);
      expect(parseDateOnly('abc'), isNull);
    });

    test('规整成 YYYY-MM-DD，认不出的原样保留', () {
      expect(normalizePaperDate('10.20', year: 2026), '2026-10-20');
      expect(normalizePaperDate('看不清', year: 2026), '看不清');
      expect(normalizePaperDate(null, year: 2026), isNull);
      final row = normalizeRowDates(
        const PaperRow(
          imageId: 'a',
          rowIndex: 1,
          visitDate: '10/20',
          appointmentDate: '11月3日',
        ),
        year: 2026,
      );
      expect(row.visitDate, '2026-10-20');
      expect(row.appointmentDate, '2026-11-03');
    });
  });

  group('默认只识别今天', () {
    test('整页里非今天的行被忽略并计数', () {
      final scoped = applyVisitScope(
        rows: [
          _row(1, '10.19'),
          _row(2, '10.19'),
          _row(3, '10.20'),
          _row(4, '10月20日'),
          _row(5, null),
        ],
        scope: VisitScope(anchorDate: _today),
      );
      expect(scoped.included.map((r) => r.rowIndex), [3, 4]);
      expect(scoped.outOfScope, 2);
      expect(scoped.missingDate.single.rowIndex, 5);
    });

    test('只有明确说明才改范围', () {
      expect(explicitVisitScope('测试的支付方式是现金', today: _today), isNull);
      expect(explicitVisitScope('第5行应收改成300', today: _today), isNull);
      expect(explicitVisitScope('应收改成10.5', today: _today), isNull);
      expect(explicitVisitScope('全部数据都录入', today: _today)!.allDates, isTrue);
      expect(explicitVisitScope('识别所有记录', today: _today)!.allDates, isTrue);
      expect(
        explicitVisitScope('录入10月19日的', today: _today)!.explicitStart,
        DateTime(2026, 10, 19),
      );
      expect(
        explicitVisitScope('只识别10.19', today: _today)!.explicitStart,
        DateTime(2026, 10, 19),
      );
      expect(
        explicitVisitScope('录入2026-10-18', today: _today)!.explicitStart,
        DateTime(2026, 10, 18),
      );
      expect(
        explicitVisitScope('录入昨天的记录', today: _today)!.explicitStart,
        DateTime(2026, 10, 19),
      );
      final todayOnly = explicitVisitScope('只要今天的', today: _today)!;
      expect(todayOnly.allDates, isFalse);
      expect(todayOnly.explicitStart, isNull);
    });
  });

  group('对话修订', () {
    test('发给模型的行包含全部字段', () {
      final json = paperRowJson(
        const PaperRow(
          imageId: 'a',
          rowIndex: 2,
          name: '王新客',
          phone: '13800000000',
          address: '某路 1 号',
          receivableText: '300',
          paymentMethod: '微信',
          tooth: ToothCross(topLeft: '6', note: '补牙'),
        ),
      );
      expect(json['phone'], '13800000000');
      expect(json['address'], '某路 1 号');
      expect(json['receivableText'], '300');
      expect(json['paymentMethod'], '微信');
      expect((json['tooth'] as Map)['topLeft'], '6');
      expect(json.containsKey('appointmentItem'), isTrue);
    });

    test('模型漏掉的行保留，修改的行替换', () {
      final merged = mergeRevisedRows(
        [_row(1, '2026-10-20'), _row(2, '2026-10-20'), _row(3, '2026-10-20')],
        [_row(2, '2026-10-20', pay: '现金')],
      );
      expect(merged.map((r) => r.rowIndex), [1, 2, 3]);
      expect(merged[1].paymentMethod, '现金');
    });

    test('差异说明只列变化', () {
      final before = EntryDraft(
        version: 2,
        mode: AiSessionMode.patient,
        scopes: const {},
        items: [
          _item('患者 1', {'name': '王新客', 'address': '旧地址'}),
          _item('收费 1', {'paymentMethod': null, 'itemPrice': 200.0}),
        ],
      );
      final after = EntryDraft(
        version: 3,
        mode: AiSessionMode.patient,
        scopes: const {},
        items: [
          _item('患者 1', {'name': '王新客', 'address': '新地址'}),
          _item('收费 1', {'paymentMethod': '现金', 'itemPrice': 200.0}),
        ],
      );
      final diff = describeDraftChanges(before, after)!;
      expect(diff, contains('患者 1 地址：旧地址 → 新地址'));
      expect(diff, contains('收费 1 支付方式：空 → 现金'));
      expect(diff, isNot(contains('应收')));
      expect(describeDraftChanges(after, after), isNull);
      expect(describeDraftChanges(null, after), isNull);
    });
  });
}
