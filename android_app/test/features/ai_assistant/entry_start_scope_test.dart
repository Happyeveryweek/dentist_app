import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/patient_row_duplicates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 11, 5);
  PaperRow row(
    int index,
    String name, {
    String image = 'z',
    bool voided = false,
  }) => PaperRow(
    imageId: image,
    rowIndex: index,
    name: name,
    voided: voided,
    visitDate: '2026-11-08',
    appointmentDate: '2026-12-01',
  );
  test('姓名、阿拉伯数字、中文行号和双条件句式', () {
    for (final text in ['从第五行往下录入', '从第 5 行往下', '录入第5行往下', '从第五行开始往下']) {
      expect(visitStartRow(text), 5, reason: text);
      expect(visitStartName(text), isNull, reason: text);
    }
    expect(visitStartRow('从第二十三行往下'), 23);
    expect(visitStartName('从王测试往下录入'), '王测试');
    expect(visitStartName('从王测试开始往下录入'), '王测试');
    for (final text in ['从第五行的王测试往下录入', '从第5行王测试往下录入', '从第五行的王测试开始往下录入']) {
      expect(visitStartRow(text), 5, reason: text);
      expect(visitStartName(text), '王测试', reason: text);
    }
  });
  for (final appointment in [false, true]) {
    test('${appointment ? '预约' : '患者财务'}共用起点，双条件必须同时匹配', () {
      final rows = [row(1, '其他'), row(5, '王测试'), row(7, '末行')];
      ScopedRows scope({String? name, int? index}) => applyVisitScope(
        rows: rows,
        scope: VisitScope(
          anchorDate: today,
          allDates: true,
          startRowIndex: index,
        ),
        startName: name,
        appointmentBook: appointment,
      );
      expect(scope(name: '王测试').included.map((e) => e.rowIndex), [5, 7]);
      expect(scope(index: 5).included.map((e) => e.rowIndex), [5, 7]);
      expect(scope(name: '王测试', index: 5).included.map((e) => e.rowIndex), [
        5,
        7,
      ]);
      for (final result in [
        scope(name: '不存在'),
        scope(index: 0),
        scope(index: 4),
        scope(index: 99),
        scope(name: '王测试', index: 7),
      ]) {
        expect(result.included, isEmpty);
        expect(result.missingDate, isEmpty);
        expect(result.startError, isNotNull);
        expect(excludeDuplicateRows(result, {}).startError, result.startError);
      }
    });
  }
  test('重名先拦截，行号消歧；多图行号有歧义不能默选', () {
    final rows = [row(1, '王测试'), row(5, '王测试'), row(7, '末行')];
    final ambiguous = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today, allDates: true),
      startName: '王测试',
    );
    expect(ambiguous.included, isEmpty);
    expect(ambiguous.startChoices, hasLength(2));
    final exact = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today, allDates: true, startRowIndex: 5),
      startName: '王测试',
    );
    expect(exact.included.map((e) => e.rowIndex), [5, 7]);
    final pages = [row(5, '甲'), row(5, '乙', image: 'a')];
    final conflict = applyVisitScope(
      rows: pages,
      scope: VisitScope(anchorDate: today, allDates: true, startRowIndex: 5),
    );
    expect(conflict.startError, contains('多张图片'));
    final named = applyVisitScope(
      rows: pages,
      scope: VisitScope(anchorDate: today, allDates: true, startRowIndex: 5),
      startName: '甲',
    );
    expect(named.included.map((e) => e.name), ['甲', '乙']);
  });
  test('作废起点不扩大范围；行号不压缩；明确日期与起点交集', () {
    final rows = [row(1, '甲'), row(5, '乙', voided: true), row(8, '丙')];
    final invalid = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today, allDates: true, startRowIndex: 5),
    );
    expect(invalid.startError, isNotNull);
    final dated = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today, startRowIndex: 8),
    );
    expect(dated.included, isEmpty);
    expect(dated.outOfScope, 1);
  });
}
