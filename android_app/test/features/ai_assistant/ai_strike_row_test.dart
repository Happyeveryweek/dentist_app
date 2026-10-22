import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 20);

PaperRow _row(
  int index, {
  String? name,
  String? chargeItem = '补牙',
  bool continuesPrevious = false,
  bool voided = false,
  bool strikeUncertain = false,
  String? strikeNote,
}) => PaperRow(
  imageId: 'img',
  rowIndex: index,
  name: name,
  gender: name == null ? null : '女',
  ageText: name == null ? null : '30',
  visitDate: '2026-10-20',
  chargeItem: chargeItem,
  receivableText: '100',
  receivedText: '100',
  paymentMethod: '现金',
  continuesPrevious: continuesPrevious,
  voided: voided,
  strikeUncertain: strikeUncertain,
  strikeNote: strikeNote,
);

EntryDraft _draft(
  List<PaperRow> rows, {
  Map<String, String> choices = const {},
}) {
  final scope = VisitScope(anchorDate: _today, strikeChoices: choices);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: scope),
    scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
    visitScope: scope,
    matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
  );
}

List<DraftItem> _patients(EntryDraft d) =>
    d.items.where((i) => i.kind == 'patient').toList();

void main() {
  test('整行划掉的行不导入，也不生成待处理项', () {
    final scoped = applyVisitScope(
      rows: [
        _row(1, name: '甲'),
        _row(2, name: '乙', voided: true),
        _row(3, name: '丙'),
      ],
      scope: VisitScope(anchorDate: _today),
    );
    expect(scoped.included.map((r) => r.name), ['甲', '丙']);
    expect(scoped.voided.map((r) => r.rowIndex), [2]);
    final d = _draft([_row(1, name: '甲'), _row(2, name: '乙', voided: true)]);
    expect(_patients(d).map((p) => p.fields['name']), ['甲']);
    expect(d.items.where((i) => i.source.contains('第 2 行')), isEmpty);
    expect(d.items.expand(pendingChecks), isEmpty);
    expect(voidedRowsNote([2]), '已忽略划掉的第2行。');
    expect(voidedRowsNote(const []), '');
  });

  test('作废行不参与续行合并：下一条续行不会并到作废行，也不会默认并到更上面', () {
    final rows = [
      _row(1, name: '甲'),
      _row(2, name: '乙', voided: true),
      _row(3, chargeItem: '洁牙', continuesPrevious: true),
    ];
    final d = _draft(rows);
    final heads = _patients(d);
    // 续行的上一行被划掉：要用户确认，不能悄悄并给甲
    final pending = heads.expand(pendingChecks).toList();
    expect(pending, contains('strikeRow:img#3'));
    expect(heads.any((h) => h.fields['name'] == '乙'), isFalse);
    // 用户选忽略：整行去掉
    final ignored = _draft(rows, choices: {'img#3': 'ignore'});
    expect(ignored.items.where((i) => i.source.contains('第 3 行')), isEmpty);
    expect(ignored.items.expand(pendingChecks), isEmpty);
  });

  test('单格改写：模型给出改后的值，行照常导入', () {
    final d = _draft([_row(1, name: '改后名')]);
    expect(_patients(d).single.fields['name'], '改后名');
    expect(d.items.expand(pendingChecks), isEmpty);
  });

  test('拿不准整行作废还是单格改写：挂起待确认，不能提交；保留/忽略后放行', () {
    final rows = [
      _row(1, name: '甲'),
      _row(2, name: '乙', strikeUncertain: true, strikeNote: '姓名格有划线'),
    ];
    final d = _draft(rows);
    final yi = _patients(d).firstWhere((p) => p.fields['name'] == '乙');
    final checks = pendingChecks(yi);
    expect(checks, ['strikeRow:img#2']);
    expect(checkMessage(yi, checks.single), contains('第2行有划线'));
    expect(checkMessage(yi, checks.single), contains('姓名格有划线'));
    expect(recordHasIssues(recordItems(d, yi.groupKey ?? yi.id)), isTrue);
    expect(yi.action, DraftAction.incomplete);

    final kept = _draft(rows, choices: {'img#2': 'keep'});
    final keptYi = _patients(kept).firstWhere((p) => p.fields['name'] == '乙');
    expect(pendingChecks(keptYi), isEmpty);

    final dropped = _draft(rows, choices: {'img#2': 'ignore'});
    expect(_patients(dropped).map((p) => p.fields['name']), ['甲']);
  });

  test('识别结果解析 voided／strikeUncertain／strikeNote', () {
    Map<String, Object?> raw(int i, Map<String, Object?> extra) => {
      'imageId': 'img',
      'rowIndex': i,
      'rawText': '',
      ...extra,
    };
    final doc = parseRecognition({
      'rows': [
        raw(1, {'voided': true}),
        raw(2, {'strikeUncertain': true, 'strikeNote': '看不清'}),
        raw(3, {}),
      ],
    });
    expect(doc.rows[0].voided, isTrue);
    expect(doc.rows[1].strikeUncertain, isTrue);
    expect(doc.rows[1].strikeNote, '看不清');
    expect(doc.rows[2].voided || doc.rows[2].strikeUncertain, isFalse);
  });

  test('schema 与提示词包含划线规则', () {
    final schema = jsonEncode(paperSchema());
    for (final key in ['voided', 'strikeUncertain', 'strikeNote']) {
      expect(schema, contains(key));
    }
    expect(paperInstructions, contains('voided=true'));
    expect(paperInstructions, contains('strikeUncertain=true'));
    expect(paperInstructions, contains('横跨两个及以上格子'));
    expect(paperInstructions, contains('划线只在一个格子内'));
    expect(paperInstructions, contains('这一格里写的改正值'));
  });

  test('会话存档保留划线标记与用户选择', () {
    final doc =
        AiSessionDocument(
            sessionId: 's',
            accountUserId: 1,
            databaseUuid: 'db',
            mode: AiSessionMode.patient,
            scopes: const {AiScope.patient},
            anchorDate: _today,
          )
          ..rows = [
            _row(1, name: '甲', voided: true),
            _row(2, name: '乙', strikeUncertain: true, strikeNote: 'x'),
          ]
          ..strikeChoices = {'img#2': 'keep'};
    final loaded = parseAiSession(jsonEncode(doc.toJson()))!;
    expect(loaded.rows[0].voided, isTrue);
    expect(loaded.rows[1].strikeUncertain, isTrue);
    expect(loaded.rows[1].strikeNote, 'x');
    expect(loaded.strikeChoices, {'img#2': 'keep'});
  });
}
