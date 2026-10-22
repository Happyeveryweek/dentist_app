import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 20);

PaperRow _row(
  int index,
  String name, {
  bool continues = false,
  String? receivableText,
  String? receivedText,
  String? appointmentItem,
}) => PaperRow(
  imageId: 'img',
  rowIndex: index,
  name: name,
  gender: '女',
  ageText: '30',
  visitDate: '2026-10-20',
  continuesPrevious: continues,
  receivableText: receivableText,
  receivedText: receivedText,
  appointmentItem: appointmentItem,
);

PatientMatch _many(PaperRow row) => PatientMatch(MatchKind.many, [
  PatientCandidate(id: 1, name: row.name!, gender: '女', age: 30, revision: 1),
  PatientCandidate(
    id: 2,
    name: '${row.name}1',
    gender: '女',
    age: 30,
    revision: 1,
  ),
], '有同名或相近患者');

EntryDraft _draft(
  List<PaperRow> rows, {
  Map<String, int> selected = const {},
  PatientMatch Function(PaperRow row) matchOf = _many,
}) {
  final scope = VisitScope(anchorDate: _today);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: scope),
    scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
    visitScope: scope,
    matchOf: matchOf,
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
    selectedPatientIds: selected,
  );
}

DraftItem _patient(EntryDraft draft, String name) => draft.items.firstWhere(
  (item) => item.kind == 'patient' && item.fields['name'] == name,
);

void main() {
  group('用户处理按稳定标识沿用', () {
    final selection = {
      patientIdentityKey('王乙', ['img#2']): 2,
    };

    test('前面插入新行导致编号变化，选择仍跟着原患者', () {
      final draft = _draft([
        _row(0, '李新'),
        _row(1, '王甲'),
        _row(2, '王乙'),
      ], selected: selection);
      final wang = _patient(draft, '王乙');
      expect(wang.label, '患者 3');
      expect(wang.fields['patientId'], 2);
      expect(_patient(draft, '王甲').action, DraftAction.choose);
      expect(_patient(draft, '李新').action, DraftAction.choose);
    });

    test('分组多了续行，同名且来源行有交集时沿用', () {
      final draft = _draft([
        _row(1, '王甲'),
        _row(2, '王乙'),
        _row(3, '王乙', continues: true),
      ], selected: selection);
      expect(_patient(draft, '王乙').fields['patientId'], 2);
    });

    test('姓名被修订后目标不存在，丢弃选择重新询问', () {
      final draft = _draft([_row(1, '王甲'), _row(2, '王丙')], selected: selection);
      expect(_patient(draft, '王丙').action, DraftAction.choose);
    });

    test('一个旧选择对应多个新分组时有歧义，重新询问', () {
      final old = {
        patientIdentityKey('王乙', ['img#2', 'img#3']): 2,
      };
      final result = assignPatientSelections(old, [
        ('王乙', ['img#2']),
        ('王乙', ['img#3']),
      ]);
      expect(result, [null, null]);
      final exact = assignPatientSelections(old, [
        ('王乙', ['img#2', 'img#3']),
      ]);
      expect(exact.single?.$2, 2);
    });

    test('补的预约日期按来源行对应，不按“预约 N”编号', () {
      final before = _draft([
        _row(1, '王甲'),
        _row(2, '王乙', appointmentItem: '复查'),
      ]);
      final oldAppointment = before.items.firstWhere(
        (item) => item.kind == 'appointment',
      );
      oldAppointment.fields['resolution'] = {'date': '2026-10-27'};
      final after = _draft([
        _row(0, '李新', appointmentItem: '拔牙'),
        _row(1, '王甲'),
        _row(2, '王乙', appointmentItem: '复查'),
      ]);
      final map = matchPreviousItems(before, after);
      final appointments =
          after.items.where((item) => item.kind == 'appointment').toList();
      expect(map[appointments[0]], isNull);
      expect(map[appointments[1]], same(oldAppointment));
      carryResolution(oldAppointment, appointments[1]);
      expect(appointments[1].fields['date'], '2026-10-27');
      expect(appointments[0].fields['date'], isNull);
    });

    test('跳过也按标识沿用；被删掉的行不再对应', () {
      final before = _draft([_row(1, '王甲'), _row(2, '王乙')]);
      final after = _draft([_row(2, '王乙')]);
      final map = matchPreviousItems(before, after);
      expect(map[_patient(after, '王乙')], same(_patient(before, '王乙')));
      expect(map.values, isNot(contains(_patient(before, '王甲'))));
    });
  });

  group('固定句式修改写回识别行', () {
    test('改实收后写回行；后续修订的值不被旧指令改回；最新一句话为准', () {
      PatientMatch noMatch(PaperRow row) =>
          const PatientMatch(MatchKind.none, [], '无');
      var rows = [_row(1, '王甲', receivableText: '200', receivedText: '200')];
      final draft = _draft(rows, matchOf: noMatch);
      final charge = draft.byLabel('收费 1')!;
      final outcome = applyDraftCommand(draft, '收费 1 实收 300');
      expect(outcome.changed, isTrue);
      rows = bakeDraftEdits(rows, [charge]);
      expect(rows.single.receivedText, '300');
      // 模型修订把实收改成 350：重建草稿后保持 350，不会被旧指令改回 300。
      rows = [rebuildRow(rows.single, receivedText: '350')];
      final revised = _draft(rows, matchOf: noMatch);
      expect(revised.byLabel('收费 1')!.fields['totalPrice'], 350);
      applyDraftCommand(revised, '收费 1 实收 400');
      rows = bakeDraftEdits(rows, [revised.byLabel('收费 1')!]);
      expect(rows.single.receivedText, '400');
    });

    test('改电话写回首行', () {
      final rows = [_row(1, '王甲')];
      final draft = _draft(
        rows,
        matchOf: (_) => const PatientMatch(MatchKind.none, [], '无'),
      );
      applyDraftCommand(draft, '第 1 条电话改成 13800138000');
      final baked = bakeDraftEdits(rows, [draft.byLabel('患者 1')!]);
      expect(baked.single.phone, '13800138000');
    });
  });

  test('跨午夜但未识别：今天刷新为当前日期', () {
    expect(
      refreshedAnchorDate(DateTime(2026, 10, 20), DateTime(2026, 10, 21, 0, 5)),
      DateTime(2026, 10, 21),
    );
    expect(
      refreshedAnchorDate(DateTime(2026, 10, 20), DateTime(2026, 10, 20, 23)),
      isNull,
    );
  });
}
