import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 10, 20);

PaperRow _row(int index, String name, {String? received, bool cont = false}) =>
    PaperRow(
      imageId: 'img-1',
      rowIndex: index,
      name: name,
      gender: '女',
      ageText: '30',
      phone: '1380000000$index',
      address: '测试地址',
      visitDate: '2026-10-20',
      visitItem: '洁牙',
      receivableText: received,
      receivedText: received,
      paymentMethod: received == null ? null : '微信',
      continuesPrevious: cont,
    );

EntryDraft _draft(List<PaperRow> rows) {
  final scope = VisitScope(anchorDate: _today);
  return buildPatientDraft(
    scoped: applyVisitScope(rows: rows, scope: scope),
    scopes: const {AiScope.patient, AiScope.finance, AiScope.appointment},
    visitScope: scope,
    matchOf: (_) => const PatientMatch(MatchKind.none, [], '没有同名患者'),
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
    selectedPatientIds: const {},
  );
}

DraftItem _head(EntryDraft draft, String name) => draft.items.firstWhere(
  (item) => item.kind == 'patient' && item.fields['name'] == name,
);

void main() {
  group('逐条录入', () {
    test('单条录入只提交这一条记录的患者、收费', () {
      final draft = _draft([_row(1, '张一', received: '100'), _row(2, '李二')]);
      final zhang = _head(draft, '张一');
      final scoped = recordDraft(draft, zhang.groupKey!);
      expect(scoped.items.every((i) => i.groupKey == zhang.groupKey), isTrue);
      expect(recordHasIssues(scoped.items), isFalse);
      final plan = planSubmit(
        scoped,
        shownVersion: scoped.version,
        displayed: true,
        partial: false,
      );
      expect(plan.allowed, isTrue);
      expect(plan.ready.map((i) => i.groupKey).toSet(), {zhang.groupKey});
      expect(plan.ready.any((i) => i.kind == 'charge'), isTrue);
    });

    test('回执成功的记录被标为已录入，之后的版本和全部录入都排除它', () {
      final draft = _draft([_row(1, '张一', received: '100'), _row(2, '李二')]);
      final zhang = _head(draft, '张一');
      final scoped = recordDraft(draft, zhang.groupKey!);
      final plan = planSubmit(
        scoped,
        shownVersion: scoped.version,
        displayed: true,
        partial: false,
      );
      final lines = [for (final item in plan.ready) '${item.label}：主库已确认。已回查'];
      final records = recordsFromResults(
        draft: draft,
        submittedItems: plan.ready,
        results: lines,
        at: _today,
      );
      expect(records, hasLength(1));
      expect(records.single.name, '张一');
      expect(records.single.charges, 1);
      final submitted = {for (final r in records) r.key: r};

      // 修订后重建的新版草稿：张一仍然锁定，不进入全部录入。
      final next = _draft([_row(1, '张一', received: '100'), _row(2, '李二')]);
      lockSubmittedRecords(next, submitted);
      final nextZhang = _head(next, '张一');
      expect(isSubmittedItem(nextZhang), isTrue);
      final all = planSubmit(
        next,
        shownVersion: next.version,
        displayed: true,
        partial: true,
      );
      expect(all.ready.any((i) => i.groupKey == nextZhang.groupKey), isFalse);
      expect(all.ready.any((i) => i.kind == 'patient'), isTrue);
    });

    test('有失败回执的记录不标为已录入', () {
      final draft = _draft([_row(1, '张一', received: '100')]);
      final zhang = _head(draft, '张一');
      final items = recordItems(draft, zhang.groupKey!);
      final records = recordsFromResults(
        draft: draft,
        submittedItems: items,
        results: [
          for (final item in items)
            '${item.label}：${item.kind == 'charge' ? '写入失败' : '已保存'}。',
        ],
        at: _today,
      );
      expect(records, isEmpty);
    });

    test('折叠：已录入默认折叠，可展开；未录入默认展开，可手动折叠', () {
      expect(
        recordCollapsed(key: 'a', submitted: true, expanded: {}, collapsed: {}),
        isTrue,
      );
      var (expanded, collapsed) = toggleRecordCollapse(
        key: 'a',
        submitted: true,
        expanded: {},
        collapsed: {},
      );
      expect(
        recordCollapsed(
          key: 'a',
          submitted: true,
          expanded: expanded,
          collapsed: collapsed,
        ),
        isFalse,
      );
      expect(
        recordCollapsed(
          key: 'b',
          submitted: false,
          expanded: {},
          collapsed: {},
        ),
        isFalse,
      );
      (expanded, collapsed) = toggleRecordCollapse(
        key: 'b',
        submitted: false,
        expanded: expanded,
        collapsed: collapsed,
      );
      expect(collapsed, contains('b'));
      (expanded, collapsed) = toggleRecordCollapse(
        key: 'b',
        submitted: false,
        expanded: expanded,
        collapsed: collapsed,
      );
      expect(collapsed, isNot(contains('b')));
    });
  });

  group('补充只改这一条', () {
    test('限定记录时其他行保持原样，模型删掉的行也补回', () {
      final previous = [_row(1, '张一'), _row(2, '李二'), _row(3, '王三')];
      final revised = [
        const PaperRow(
          imageId: 'img-1',
          rowIndex: 1,
          name: '张一',
          paymentMethod: '现金',
        ),
        const PaperRow(imageId: 'img-1', rowIndex: 2, name: '李二改'),
      ];
      final rows = protectRevisedRows(
        previous: previous,
        next: revised,
        locked: const {},
        onlyRefs: {'img-1#1'},
      );
      expect(rows.map((r) => r.name), ['张一', '李二', '王三']);
      expect(rows.first.paymentMethod, '现金');
      expect(rows[1], same(previous[1]));
      expect(rows[2], same(previous[2]));
    });

    test('已录入的行在任何修订里都不变', () {
      final previous = [_row(1, '张一'), _row(2, '李二')];
      final rows = protectRevisedRows(
        previous: previous,
        next: [
          const PaperRow(imageId: 'img-1', rowIndex: 1, name: '张一改'),
          const PaperRow(imageId: 'img-1', rowIndex: 2, name: '李二改'),
        ],
        locked: {'img-1#1'},
      );
      expect(rows.map((r) => r.name), ['张一', '李二改']);
    });
  });

  group('会话持久化', () {
    AiSessionDocument doc() => AiSessionDocument(
      sessionId: 's1',
      accountUserId: 1,
      databaseUuid: 'db',
      mode: AiSessionMode.patient,
      scopes: const {AiScope.patient},
      anchorDate: _today,
    );

    test('图片消息只存本机相对路径，可以还原', () {
      const image = AiSessionImage(
        id: 'img-1',
        sha256: 'abc',
        relativePath: 'images/abc.jpg',
        mimeType: 'image/jpeg',
      );
      final document =
          doc()
            ..messages = [
              imagesMessage([image]),
            ];
      final loaded = parseAiSession(jsonEncode(document.toJson()))!;
      final line = loaded.messages.single;
      expect(line.role, aiImagesRole);
      expect(line.text, isNot(contains('base64')));
      final restored = imagesOfMessage(line);
      expect(restored.single.relativePath, 'images/abc.jpg');
      expect(restored.single.sha256, 'abc');
      // 坏数据不抛错
      expect(imagesOfMessage(const AiChatLine(aiImagesRole, '{bad')), isEmpty);
    });

    test('已录入记录与折叠状态随会话保存', () {
      final record = SubmittedRecord(
        key: patientIdentityKey('张一', ['img-1#1']),
        name: '张一',
        refs: const ['img-1#1'],
        lines: const ['患者 1：已保存。'],
        at: _today,
        charges: 2,
        appointments: 1,
      );
      final document =
          doc()
            ..submittedRecords = {record.key: record}
            ..expandedRecords = {record.key}
            ..collapsedRecords = {'other'};
      final loaded = parseAiSession(jsonEncode(document.toJson()))!;
      final restored = loaded.submittedRecords[record.key]!;
      expect(restored.name, '张一');
      expect(restored.refs, ['img-1#1']);
      expect(restored.charges, 2);
      expect(restored.appointments, 1);
      expect(loaded.expandedRecords, {record.key});
      expect(loaded.collapsedRecords, {'other'});
    });

    test('进度消息可还原，失败时标出出错步骤', () {
      final progress = const AiProgress([
        AiProgressStep('正在识别图片', AiStepState.active),
      ]).advance('正在解析').fail('格式不对');
      final restored = AiProgress.of(progress.toLine())!;
      expect(restored.steps.map((s) => s.state), [
        AiStepState.done,
        AiStepState.error,
      ]);
      expect(restored.error, '格式不对');
      expect(restored.running, isFalse);
    });
  });
}
