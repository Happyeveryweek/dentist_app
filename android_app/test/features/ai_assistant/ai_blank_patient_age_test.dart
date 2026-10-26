import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:flutter_test/flutter_test.dart';

EntryDraft _draft(PaperRow row, {PatientCandidate? existing}) {
  final scope = VisitScope(anchorDate: DateTime(2026, 10, 23));
  return buildPatientDraft(
    scoped: applyVisitScope(rows: [row], scope: scope),
    scopes: const {AiScope.patient},
    visitScope: scope,
    matchOf:
        (_) =>
            existing == null
                ? const PatientMatch(MatchKind.none, [], '没有同名患者')
                : PatientMatch(MatchKind.unique, [existing], '唯一同名患者'),
    dentalJsonOf: (_) => null,
    existingCharges: const [],
    existingAppointments: const [],
  );
}

PaperRow _row(String? age, {bool uncertain = false}) => PaperRow(
  imageId: 'img-1',
  rowIndex: 1,
  name: '空年龄测试',
  gender: '女',
  ageText: age,
  visitDate: '2026-10-23',
  uncertainFields: uncertain ? const ['ageText'] : const [],
);

void main() {
  test('新患者空白年龄在预览中默认为 0，不再阻止录入', () {
    for (final age in [null, '', '  ']) {
      expect(
        newPatientFieldError(
          name: '空年龄测试',
          gender: '女',
          ageText: age,
          phone: null,
        ),
        isNull,
      );
      final patient = _draft(_row(age)).items.single;
      expect(patient.action, DraftAction.create);
      expect(patient.fields['age'], '0');
    }
  });
  test('纸面空年龄不会覆盖已有患者的年龄', () {
    final patient =
        _draft(
          _row(null),
          existing: const PatientCandidate(
            id: 1,
            name: '空年龄测试',
            gender: '女',
            age: 42,
          ),
        ).items.single;
    expect(patient.action, DraftAction.exists);
    expect(patient.fields['age'], isNull);
  });
  test('无效年龄及看不清的年龄不能当作空白默认 0', () {
    for (final age in ['七岁', '-1', '20?', '1.5']) {
      expect(_draft(_row(age)).items.single.action, DraftAction.incomplete);
    }
    expect(
      _draft(_row(null, uncertain: true)).items.single.action,
      DraftAction.incomplete,
    );
  });
  test('识别仍保留续行的空年龄，不干扰续行归属判断', () {
    final document = parseRecognition({
      'rows': [
        {
          'imageId': 'img-1',
          'rowIndex': 2,
          'name': null,
          'ageText': null,
          'continuesPrevious': true,
          'visitItem': '补牙',
        },
      ],
    });
    expect(document.rows.single.ageText, isNull);
    expect(document.rows.single.continuesPrevious, isTrue);
    expect(parsePaperAge(null), isNull);
  });
}
