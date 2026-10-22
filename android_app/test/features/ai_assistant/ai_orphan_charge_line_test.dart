import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 19);

PaperRow _row(
  int index, {
  String? name = '王测试',
  String? gender = '女',
  String? ageText = '30',
  String? visitDate = '2026-10-19',
  String? chargeItem,
  String? receivableText,
  String? receivedText,
  String? paymentMethod = '微信',
  bool continuesPrevious = false,
}) {
  return PaperRow(
    imageId: 'img',
    rowIndex: index,
    name: name,
    gender: gender,
    ageText: ageText,
    visitDate: visitDate,
    chargeItem: chargeItem,
    receivableText: receivableText,
    receivedText: receivedText,
    paymentMethod: paymentMethod,
    continuesPrevious: continuesPrevious,
  );
}

PaperRow _orphan(int index, String text, {String? name, String? date}) =>
    PaperRow(
      imageId: 'img',
      rowIndex: index,
      name: name,
      visitDate: date,
      chargeItem: text,
    );

EntryDraft _draft(List<PaperRow> rows, {VisitScope? scope, String? start}) {
  final visitScope = scope ?? VisitScope(anchorDate: _today);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: visitScope, startName: start),
    scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
    visitScope: visitScope,
    matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
  );
}

List<DraftItem> _kind(EntryDraft draft, String kind) =>
    draft.items.where((item) => item.kind == kind).toList();

bool _blocked(EntryDraft draft) =>
    !planSubmit(
      draft,
      shownVersion: draft.version,
      displayed: true,
      partial: false,
    ).allowed;

void _carry(EntryDraft previous, EntryDraft next) {
  final map = matchPreviousItems(previous, next);
  for (final item in next.items) {
    final old = map[item];
    if (old == null) continue;
    carryResolution(old, item);
    if (old.skipped) {
      item.skipped = true;
      item.action = DraftAction.skip;
    }
  }
}

List<PaperRow> _sheet({String tail = '2026,11,12'}) => [
  _row(1, chargeItem: '补缴日期', receivableText: '300', receivedText: '300'),
  _orphan(2, tail, name: '王测试', date: '2026-10-19'),
];

void main() {
  group('只有收费项目的行', () {
    test('识别规则：只认收费项目，可重复上一行的日期和姓名', () {
      final prior = _row(1, receivableText: '1');
      expect(isOrphanChargeRow(_orphan(2, 'x'), prior), isTrue);
      expect(
        isOrphanChargeRow(
          _orphan(2, 'x', name: '王测试', date: '2026-10-19'),
          prior,
        ),
        isTrue,
      );
      expect(isOrphanChargeRow(_orphan(2, 'x', name: '李四'), prior), isFalse);
      expect(
        isOrphanChargeRow(_orphan(2, 'x', date: '2026-10-18'), prior),
        isFalse,
      );
      expect(
        isOrphanChargeRow(
          _row(
            2,
            name: null,
            gender: null,
            ageText: null,
            visitDate: null,
            paymentMethod: null,
            chargeItem: 'x',
            receivedText: '5',
          ),
          prior,
        ),
        isFalse,
      );
      expect(isOrphanChargeRow(_orphan(2, ' '), prior), isFalse);
    });

    test('不静默丢弃：挂到上一行收费上，未处理前拦截提交', () {
      final draft = _draft(_sheet());
      final charge = _kind(draft, 'charge').single;
      expect(_kind(draft, 'patient'), hasLength(1));
      final checks = pendingChecks(charge);
      expect(checks, ['orphanLine:img#2']);
      expect(
        checkMessage(charge, checks.single),
        '第2行只有收费项目「2026,11,12」，是否为上一行换行？',
      );
      expect(charge.action, DraftAction.incomplete);
      expect(charge.fields['itemName'], '补缴日期');
      expect(_blocked(draft), isTrue);
    });

    test('并入上一条：原样接在收费项目后面', () {
      final draft = _draft(_sheet());
      final charge = _kind(draft, 'charge').single;
      expect(
        resolveDraftItem(draft, charge.id, {
          'orphan': {'img#2': 'merge'},
        }),
        isTrue,
      );
      expect(charge.fields['itemName'], '补缴日期2026,11,12');
      expect(pendingChecks(charge), isEmpty);
      expect(charge.action, DraftAction.create);
      expect(_blocked(draft), isFalse);
    });

    test('忽略：收费项目保持原样', () {
      final draft = _draft(_sheet());
      final charge = _kind(draft, 'charge').single;
      resolveDraftItem(draft, charge.id, {
        'orphan': {'img#2': 'ignore'},
      });
      expect(charge.fields['itemName'], '补缴日期');
      expect(pendingChecks(charge), isEmpty);
      expect(_blocked(draft), isFalse);
    });

    test('非法选择被拒绝', () {
      final draft = _draft(_sheet());
      final charge = _kind(draft, 'charge').single;
      expect(
        resolveDraftItem(draft, charge.id, {
          'orphan': {'img#2': 'x'},
        }),
        isFalse,
      );
      expect(
        resolveDraftItem(draft, charge.id, {
          'orphan': {'img#9': 'merge'},
        }),
        isFalse,
      );
    });

    test('重建草稿时按行标识沿用选择；文字变了重新询问', () {
      final first = _draft(_sheet());
      final charge = _kind(first, 'charge').single;
      resolveDraftItem(first, charge.id, {
        'orphan': {'img#2': 'merge'},
      });
      final same = _draft(_sheet());
      _carry(first, same);
      final carried = _kind(same, 'charge').single;
      expect(carried.fields['itemName'], '补缴日期2026,11,12');
      expect(pendingChecks(carried), isEmpty);

      final changed = _draft(_sheet(tail: '2026,11,13'));
      _carry(first, changed);
      expect(pendingChecks(_kind(changed, 'charge').single), [
        'orphanLine:img#2',
      ]);
    });

    test('范围内第一行：单独列出，只能忽略', () {
      final draft = _draft([
        _orphan(1, '补缴日期'),
        _row(2, receivableText: '100', receivedText: '100'),
      ]);
      final orphan = _kind(draft, 'orphan').single;
      final check = pendingChecks(orphan).single;
      expect(checkMessage(orphan, check), contains('前面没有可并入的收费'));
      expect(_blocked(draft), isTrue);
      expect(
        resolveDraftItem(draft, orphan.id, {
          'orphan': {'img#1': 'merge'},
        }),
        isFalse,
      );
      expect(
        resolveDraftItem(draft, orphan.id, {
          'orphan': {'img#1': 'ignore'},
        }),
        isTrue,
      );
      expect(orphan.skipped, isTrue);
      expect(_blocked(draft), isFalse);

      final next = _draft([
        _orphan(1, '补缴日期'),
        _row(2, receivableText: '100', receivedText: '100'),
      ]);
      _carry(draft, next);
      expect(_kind(next, 'orphan').single.skipped, isTrue);
    });

    test('从某人往下时，起点前的行不算上一行', () {
      final draft = _draft([
        _row(1, name: '甲', receivableText: '50', receivedText: '50'),
        _orphan(2, '续写'),
        _row(3, name: '乙', receivableText: '20', receivedText: '20'),
      ], start: '乙');
      expect(_kind(draft, 'orphan'), isEmpty);
      expect(_kind(draft, 'charge'), hasLength(1));
    });

    test('上一行没有收费：挂在该患者卡片下，只能忽略', () {
      final draft = _draft([_row(1, paymentMethod: null), _orphan(2, '补缴')]);
      final orphan = _kind(draft, 'orphan').single;
      expect(orphan.groupKey, _kind(draft, 'patient').single.groupKey);
      expect(orphanLinesOf(orphan).single['canMerge'], isFalse);
      expect(_blocked(draft), isTrue);
    });

    test('上一行不在今天范围内：一起忽略并计数', () {
      final scope = VisitScope(anchorDate: _today);
      final scoped = applyVisitScope(
        rows: [
          _row(
            1,
            visitDate: '2026-10-18',
            receivableText: '1',
            receivedText: '1',
          ),
          _orphan(2, '续写'),
        ],
        scope: scope,
      );
      expect(scoped.orphans, isEmpty);
      expect(scoped.outOfScope, 2);
    });
  });
}
