import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:flutter_test/flutter_test.dart';

DraftItem patient({Map<String, Object?>? resolution}) => DraftItem(
  id: 'p1',
  label: '患者 1',
  kind: 'patient',
  action: DraftAction.update,
  source: 'img#1',
  groupKey: 'g1',
  fields: {
    'name': '测试1',
    'patientId': 7,
    'baseAction': 'update',
    'conflicts': [
      {'key': 'address', 'label': '地址', 'db': '老地址', 'paper': '新地址'},
      {'key': 'phone', 'label': '电话', 'db': '111', 'paper': '222'},
    ],
    'fills': ['age'],
    if (resolution != null) 'resolution': resolution,
  },
);

EntryDraft draftOf(DraftItem item) => EntryDraft(
  version: 1,
  mode: AiSessionMode.patient,
  scopes: const {},
  items: [item],
);

void main() {
  test('parseFieldChoices 认出保留旧/用新/不补', () {
    expect(parseFieldChoices('地址保留旧的，电话用新的，年龄不补'), {
      'address': 'db',
      'phone': 'paper',
      'age': 'db',
    });
    expect(parseFieldChoices('性别更新'), {'gender': 'paper'});
    expect(parseFieldChoices('第2行支付方式现金'), isEmpty);
    expect(isOnlyFieldChoices('测试1 地址保留旧的', names: ['测试1']), isTrue);
    expect(isOnlyFieldChoices('地址保留旧的，另外应收改300'), isFalse);
  });

  test('状态：默认保留/更新/补充/不补', () {
    final item = patient();
    expect(patientFieldStatus(item, 'address'), 'keep', reason: '冲突默认保留旧值');
    expect(patientConflictHint(item), contains('默认保留旧值'));
    expect(patientFieldStatus(item, 'age'), 'fill');
    expect(patientFieldStatus(item, 'gender'), 'same');
    final ignored = <String>[];
    final changes = applyFieldChoices(item, {
      'address': 'db',
      'phone': 'paper',
      'age': 'db',
      'gender': 'paper',
    }, ignored: ignored);
    expect(patientFieldStatus(item, 'address'), 'keep');
    expect(patientFieldStatus(item, 'phone'), 'update');
    expect(patientFieldStatus(item, 'age'), 'nofill');
    expect(keepsDbValue(item, 'age'), isTrue, reason: '库里为空选保留旧 = 不补');
    expect(keepsDbValue(item, 'phone'), isFalse);
    expect(ignored, ['性别']);
    expect(changes.where((c) => c.contains('地址')), isEmpty, reason: '默认已是保留');
    expect(changes, contains('患者 1 电话：保留库里 → 用纸上'));
    expect(patientConflictHint(item), contains('已改用新值 1 项'));
    expect(changes, contains('患者 1 年龄：补上 → 不补'));
  });

  test('改选择只影响这一条，修订后按字段沿用，并出现在版本差异里', () {
    final before = patient(
      resolution: {
        'fields': {'address': 'paper', 'phone': 'db'},
      },
    );
    final other = patient()..fields['name'] = '测试2';
    applyFieldChoices(before, {'address': 'db'});
    expect(patientFieldStatus(other, 'address'), 'keep');

    final next = patient();
    (next.fields['conflicts'] as List)[1] = {
      'key': 'phone',
      'label': '电话',
      'db': '111',
      'paper': '333',
    };
    carryResolution(before, next);
    expect(patientFieldStatus(next, 'address'), 'keep');
    expect(patientFieldStatus(next, 'phone'), 'keep', reason: '纸上值变了回到默认保留旧值');

    final old = patient(
      resolution: {
        'fields': {'address': 'paper'},
      },
    );
    final now = patient(
      resolution: {
        'fields': {'address': 'db'},
      },
    );
    expect(
      describeDraftChanges(draftOf(old), draftOf(now)),
      contains('患者 1 地址：用纸上 → 保留库里'),
    );
  });
}
