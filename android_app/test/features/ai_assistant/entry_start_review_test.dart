import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/entry_start_review.dart';
import 'package:dentist_app/features/ai_assistant/widgets/entry_start_review_card.dart';

const rows = [
  PaperRow(
    imageId: 'photo',
    rowIndex: 5,
    name: '王测室',
    appointmentDate: '2026-12-01',
    visitDate: '2026-11-05',
    appointmentItem: '复查',
    visitItem: '补牙',
    tooth: ToothCross(bottomLeft: '6'),
  ),
  PaperRow(
    imageId: 'photo',
    rowIndex: 7,
    name: '王测试',
    appointmentDate: '2026-12-02',
  ),
  PaperRow(imageId: 'photo', rowIndex: 8, name: '赵其他'),
  PaperRow(imageId: 'photo', rowIndex: 9, name: '王测试', voided: true),
];
AiSessionDocument document({bool appointment = true}) => AiSessionDocument(
  sessionId: 'start-review',
  accountUserId: 1,
  databaseUuid: 'test',
  mode: AiSessionMode.patient,
  scopes:
      appointment ? {AiScope.appointment} : {AiScope.patient, AiScope.finance},
  anchorDate: DateTime(2026, 11, 5),
  rows: rows,
  startName: '王测试',
  startRowIndex: 5,
  images: const [
    AiSessionImage(
      id: 'photo',
      sha256: 'test',
      relativePath: 'test.png',
      mimeType: 'image/png',
    ),
  ],
);

void main() {
  for (final appointment in [false, true]) {
    test('${appointment ? '预约' : '患者财务'}冲突保留行号和姓名两类候选，不推荐作废行', () {
      final doc = document(appointment: appointment);
      final before = jsonEncode(doc.rows.map(entryStartSignature).toList());
      final review = entryStartReview(doc)!;
      expect(review.suggested.map((row) => row.rowIndex), [5, 7]);
      expect(review.rows.map((row) => row.rowIndex), [5, 7, 8]);
      expect(jsonEncode(doc.rows.map(entryStartSignature).toList()), before);
      doc.startRowIndex = null;
      doc.rows = [rows.first, rows[2]];
      expect(entryStartReview(doc)!.suggested.single.name, '王测室');
    });
  }
  test('无可靠候选可手选；精确唯一匹配保持原行为', () {
    final doc =
        document()
          ..startName = '不存在'
          ..startRowIndex = 50;
    expect(entryStartReview(doc)!.suggested, isEmpty);
    expect(entryStartReview(doc)!.rows, hasLength(3));
    doc.startName = '王测试';
    doc.startRowIndex = 7;
    expect(entryStartReview(doc), isNull);
  });
  test('确认签名跨会话保存，识别内容变化须重新确认', () {
    final doc =
        document()
          ..startName = null
          ..startImageId = 'photo'
          ..startConfirmedSignature = entryStartSignature(rows.first);
    final loaded = parseAiSession(jsonEncode(doc.toJson()))!;
    expect(entryStartReview(loaded), isNull);
    loaded.rows = [rows.first.copyWith(name: '新姓名'), ...rows.skip(1)];
    expect(entryStartReview(loaded)!.reason, contains('已变化'));
  });
  testWidgets('窄屏候选默认不选中，可看原图、手动选行后确认', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final doc = document();
    PaperRow? source, confirmed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: EntryStartReviewCard(
              review: entryStartReview(doc)!,
              imageIds: const ['photo'],
              appointment: true,
              busy: false,
              onSource: (row) => source = row,
              onConfirm: (row) => confirmed = row,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.ensureVisible(find.text('对照原图').first);
    await tester.tap(find.text('对照原图').first);
    expect(source?.rowIndex, 5);
    expect(confirmed, isNull);
    await tester.ensureVisible(find.text('图 1 · 第 5 行 · 王测室'));
    await tester.tap(find.text('图 1 · 第 5 行 · 王测室'));
    await tester.pump();
    await tester.ensureVisible(find.text('确认从选中行往下'));
    await tester.tap(find.text('确认从选中行往下'));
    expect(confirmed?.rowIndex, 5);
    expect(tester.takeException(), isNull);
  });
}
