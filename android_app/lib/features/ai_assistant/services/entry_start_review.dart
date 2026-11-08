import 'dart:convert';

import '../ai_rules.dart';
import 'ai_session_store.dart';
import 'visit_revision.dart';

String entryStartSignature(PaperRow row) => jsonEncode(paperRowJson(row));

class EntryStartReview {
  const EntryStartReview(this.reason, this.suggested, this.rows);
  final String reason;
  final List<PaperRow> suggested;
  final List<PaperRow> rows;
}

/// 仅推荐纸面起点，不匹配数据库患者，也不扩大已授权录入范围。
EntryStartReview? entryStartReview(AiSessionDocument document) {
  if (document.mode != AiSessionMode.patient ||
      document.entryCompleted ||
      (document.startName == null && document.startRowIndex == null)) {
    return null;
  }
  final pages = document.images.map((image) => image.id).toList();
  final (kept, _) = dropVoidedRows(document.rows, document.strikeChoices);
  final rows = [...kept]..sort((a, b) {
    final page = pages.indexOf(a.imageId).compareTo(pages.indexOf(b.imageId));
    return page == 0 ? a.rowIndex.compareTo(b.rowIndex) : page;
  });
  final selected = rows.where(
    (row) =>
        row.imageId == document.startImageId &&
        row.rowIndex == document.startRowIndex,
  );
  final signature = document.startConfirmedSignature;
  if (signature != null &&
      selected.any((row) => entryStartSignature(row) == signature)) {
    return null;
  }
  final scoped = applyVisitScope(
    rows: rows,
    scope: VisitScope(
      anchorDate: document.anchorDate,
      startImageId: document.startImageId,
      startRowIndex: document.startRowIndex,
    ),
    startName: document.startName,
    appointmentBook: isAppointmentBook(document.scopes),
  );
  if (signature == null &&
      scoped.startError == null &&
      scoped.startChoices.isEmpty) {
    return null;
  }
  final name = document.startName;
  final suggested =
      rows.where((row) {
        if (row.rowIndex == document.startRowIndex) return true;
        final recognized = blankToNull(row.name);
        return name != null &&
            recognized != null &&
            (name == recognized ||
                (name.length >= 3 &&
                    recognized.length >= 3 &&
                    patientNameEditDistance(name, recognized) <= 1));
      }).toList();
  return EntryStartReview(
    signature != null ? '原先确认的起始行内容已变化，请重新对照原图确认。' : '姓名或行号未能唯一对应，请对照原图选择实际起点。',
    suggested,
    rows,
  );
}
