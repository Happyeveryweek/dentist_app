import '../ai_rules.dart';

/// 牙位确认提示：单象限提醒、修订时沿用、【确认无误】与调整页保存。

const toothCheckLone = '只有一个象限有数字，请对照原图确认';

String _compact(String? text) => compactToothQuadrant(text);

List<String> _quadrants(ToothCross tooth) => [
  _compact(tooth.topLeft),
  _compact(tooth.topRight),
  _compact(tooth.bottomLeft),
  _compact(tooth.bottomRight),
];

/// 用户点【确认无误】：去掉这些行的牙位确认提示（含模型的 uncertain）。
List<PaperRow> confirmToothRows(List<PaperRow> rows, Set<String> refs) => [
  for (final row in rows)
    if (refs.contains(paperRowRef(row)) && row.tooth != null)
      row.copyWith(
        tooth: row.tooth!.copyWith(uncertain: false, clearCheck: true),
      )
    else
      row,
];

/// 调整页保存：按行写入象限及可编辑的横线内容，并去掉这一行的确认提示。
List<PaperRow> applyToothEdits(
  List<PaperRow> rows,
  Map<String, Map<String, String>> edits,
) => [
  for (final row in rows)
    if (edits[paperRowRef(row)] case final edit?)
      row.copyWith(
        visitItem: edit['note'],
        clearVisitItem: edit['note'] == '',
        tooth: (row.tooth ?? const ToothCross()).copyWith(
          topLeft: edit['topLeft'] ?? row.tooth?.topLeft ?? '',
          topRight: edit['topRight'] ?? row.tooth?.topRight ?? '',
          bottomLeft: edit['bottomLeft'] ?? row.tooth?.bottomLeft ?? '',
          bottomRight: edit['bottomRight'] ?? row.tooth?.bottomRight ?? '',
          note: edit['note'],
          uncertain: false,
          clearCheck: true,
        ),
      )
    else
      row,
];

/// 只有一个象限写了数字的行（[refs] 内）提示对照原图确认：单象限最容易把左右填反。
/// 已有提示的不覆盖。
List<PaperRow> flagLoneQuadrantTeeth(List<PaperRow> rows, Set<String> refs) => [
  for (final row in rows)
    if (refs.contains(paperRowRef(row)) && _isLone(row))
      row.copyWith(tooth: row.tooth!.copyWith(checkReason: toothCheckLone))
    else
      row,
];

bool _isLone(PaperRow row) {
  final tooth = row.tooth;
  if (row.voided || tooth == null || tooth.needsCheck) return false;
  return _quadrants(tooth).where((q) => q.isNotEmpty).length == 1;
}

/// 修订后的行沿用旧行的确认提示；象限被改过的行去掉提示
/// （用户已经按原图改过了）；[reviewed] 里的行是用户这次补充明确说到的，也去掉提示。
List<PaperRow> carryToothReview(
  List<PaperRow> previous,
  List<PaperRow> next, {
  Set<String> reviewed = const {},
}) {
  final old = {for (final row in previous) paperRowRef(row): row.tooth};
  return [
    for (final row in next)
      if (row.tooth case final tooth?)
        if (old[paperRowRef(row)] case final before?)
          row.copyWith(
            tooth: ToothCross(
              topLeft: tooth.topLeft,
              topRight: tooth.topRight,
              bottomLeft: tooth.bottomLeft,
              bottomRight: tooth.bottomRight,
              note: tooth.note,
              uncertain: tooth.uncertain,
              checkReason:
                  reviewed.contains(paperRowRef(row))
                      ? null
                      : tooth.checkReason ??
                          (_sameCross(tooth, before)
                              ? before.checkReason
                              : null),
            ),
          )
        else
          row
      else
        row,
  ];
}

/// 用户这次文字补充说到牙位的行：指定了记录就是这条记录的行；
/// 否则是补充里提到姓名的患者行（连同紧跟的续行）。没提“牙位”返回空。
Set<String> toothReviewedRefs(
  List<PaperRow> rows,
  String text, {
  Set<String>? recordRefs,
}) {
  if (!RegExp(r'牙位|象限|十字').hasMatch(text)) return const {};
  if (recordRefs != null) return recordRefs;
  final refs = <String>{};
  var inNamed = false;
  for (final row in rows) {
    final name = blankToNull(row.name);
    if (name != null) {
      inNamed = text.contains(name);
    } else if (!row.continuesPrevious) {
      inNamed = false;
    }
    if (inNamed) refs.add(paperRowRef(row));
  }
  return refs;
}

bool _sameCross(ToothCross a, ToothCross b) {
  final x = _quadrants(a);
  final y = _quadrants(b);
  for (var i = 0; i < 4; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}
