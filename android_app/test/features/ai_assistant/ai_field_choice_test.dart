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
    expect(parseFieldChoices('姓名保留库里的，地址用纸上的'), {
      'name': 'db',
      'address': 'paper',
    });
    expect(parseFieldChoices('第2行支付方式现金'), isEmpty);
    expect(isOnlyFieldChoices('测试1 地址保留旧的', names: ['测试1']), isTrue);
    expect(isOnlyFieldChoices('地址保留旧的，另外应收改300'), isFalse);
  });

  test('toggle_all_compare_statuses_sync_card: 保留/更新/补上/不补 值+色标对齐将写入', () {
    final item = DraftItem(
      id: 'p1',
      label: '患者 3',
      kind: 'patient',
      action: DraftAction.update,
      source: 'img#1',
      fields: {
        'name': '纸上错名',
        'gender': '女',
        'age': '72',
        'phone': '',
        'address': '杨湾',
        'patientId': 3,
        'db': {
          'name': '王喜妞',
          'gender': '女',
          'age': 0,
          'phone': '13800000000',
          'address': '杨湾',
          'medicalRecordNumber': '588',
        },
        'conflicts': [
          {'key': 'name', 'label': '姓名', 'db': '王喜妞', 'paper': '纸上错名'},
        ],
        'fills': ['age'],
      },
    );
    String shown(Object? v) {
      final t = v?.toString().trim() ?? '';
      return t.isEmpty ? '未填写' : t;
    }

    // 默认：姓名保留库中、年龄补上纸面
    expect(patientCardFieldTagStatus(item, 'name'), 'keep');
    expect(patientFieldWillWriteShown(item, 'name', format: shown), '王喜妞');
    expect(patientCardFieldTagStatus(item, 'age'), 'fill');
    expect(patientFieldWillWriteShown(item, 'age', format: shown), '72');
    expect(patientCardFieldTagStatus(item, 'gender'), 'keep');
    expect(patientCardFieldTagStatus(item, 'phone'), 'keep');
    expect(patientCardFieldTagStatus(item, 'address'), 'keep');
    expect(patientCardFieldTagStatus(item, 'medicalRecordNumber'), 'keep');

    // 更新：姓名改用纸上
    applyFieldChoices(item, {'name': 'paper'});
    expect(patientCardFieldTagStatus(item, 'name'), 'update');
    expect(patientFieldWillWriteShown(item, 'name', format: shown), '纸上错名');

    // 再保留
    applyFieldChoices(item, {'name': 'db'});
    expect(patientCardFieldTagStatus(item, 'name'), 'keep');
    expect(patientFieldWillWriteShown(item, 'name', format: shown), '王喜妞');

    // 不补年龄
    applyFieldChoices(item, {'age': 'db'});
    expect(patientCardFieldTagStatus(item, 'age'), 'nofill');
    expect(
      patientFieldWillWriteShown(item, 'age', format: shown, empty: '未填写'),
      '未填写',
    );

    // 再补上
    applyFieldChoices(item, {'age': 'paper'});
    expect(patientCardFieldTagStatus(item, 'age'), 'fill');
    expect(patientFieldWillWriteShown(item, 'age', format: shown), '72');
  });

  test('已关联卡片色标：相同字段也标保留，冲突/补上跟对比一致，拟新增无标', () {
    final linked = DraftItem(
      id: 'p1',
      label: '患者 1',
      kind: 'patient',
      action: DraftAction.update,
      source: 'img#1',
      fields: {
        'name': '李麦官',
        'gender': '男',
        'age': '0',
        'phone': '15036145828',
        'address': '业李庄',
        'patientId': 1,
        'db': {
          'name': '李麦官',
          'gender': '男',
          'age': 0,
          'phone': '15036145828',
          'address': '小李庄',
          'medicalRecordNumber': '1551',
        },
        'conflicts': [
          {'key': 'address', 'label': '地址', 'db': '小李庄', 'paper': '业李庄'},
        ],
        'fills': <String>[],
      },
    );
    expect(patientCardFieldTagStatus(linked, 'name'), 'keep');
    expect(patientCardFieldTagStatus(linked, 'gender'), 'keep');
    expect(patientCardFieldTagStatus(linked, 'age'), 'keep');
    expect(patientCardFieldTagStatus(linked, 'phone'), 'keep');
    expect(patientCardFieldTagStatus(linked, 'address'), 'keep');
    expect(patientCardFieldTagStatus(linked, 'medicalRecordNumber'), 'keep');

    applyFieldChoices(linked, {'address': 'paper'});
    expect(patientCardFieldTagStatus(linked, 'address'), 'update');

    linked.fields['fills'] = ['age'];
    linked.fields['resolution'] = null;
    expect(patientCardFieldTagStatus(linked, 'age'), 'fill');
    applyFieldChoices(linked, {'age': 'db'});
    expect(patientCardFieldTagStatus(linked, 'age'), 'nofill');

    final created = DraftItem(
      id: 'p2',
      label: '患者 2',
      kind: 'patient',
      action: DraftAction.create,
      source: 'img#2',
      fields: {'name': '新患者', 'age': '30'},
    );
    expect(patientCardFieldTagStatus(created, 'name'), isNull);
    expect(patientCardFieldTagStatus(created, 'age'), isNull);
  });

  test('已关联基本信息展示将写入值：保留库名、补上年龄、改选择后即时变化', () {
    final item = DraftItem(
      id: 'p1',
      label: '患者 1',
      kind: 'patient',
      action: DraftAction.update,
      source: 'img#1',
      groupKey: 'g1',
      fields: {
        'name': '樊拽斗',
        'gender': '男',
        'age': '72',
        'phone': null,
        'address': '大樊庄',
        'patientId': 1842,
        'db': {
          'name': '樊挖斗',
          'gender': '男',
          'age': 0,
          'phone': '',
          'address': '大樊庄',
          'medicalRecordNumber': '1867',
        },
        'conflicts': [
          {'key': 'name', 'label': '姓名', 'db': '樊挖斗', 'paper': '樊拽斗'},
        ],
        'fills': ['age'],
      },
    );
    String shown(Object? v) {
      final t = v?.toString().trim() ?? '';
      return t.isEmpty ? '未填写' : t;
    }

    expect(patientFieldStatus(item, 'name'), 'keep');
    expect(patientFieldStatus(item, 'age'), 'fill');
    expect(
      patientFieldWillWriteShown(item, 'name', format: shown),
      '樊挖斗',
      reason: '默认保留库中姓名',
    );
    expect(
      patientFieldWillWriteShown(item, 'age', format: shown),
      '72',
      reason: '默认补上纸上年龄',
    );

    applyFieldChoices(item, {'name': 'paper', 'age': 'db'});
    expect(patientFieldStatus(item, 'name'), 'update');
    expect(patientFieldStatus(item, 'age'), 'nofill');
    expect(
      patientFieldWillWriteShown(item, 'name', format: shown),
      '樊拽斗',
      reason: '改用纸上后基本信息同步',
    );
    expect(
      patientFieldWillWriteShown(item, 'age', format: shown, empty: '未填写'),
      '未填写',
      reason: '不补后基本信息同步',
    );
  });

  test('拟新增仍显示纸面识别值', () {
    final item = DraftItem(
      id: 'p2',
      label: '患者 2',
      kind: 'patient',
      action: DraftAction.create,
      source: 'img#2',
      fields: {'name': '新患者甲', 'age': '30', 'gender': '女'},
    );
    String shown(Object? v) {
      final t = v?.toString().trim() ?? '';
      return t.isEmpty ? '未填写' : t;
    }

    expect(patientFieldWillWriteShown(item, 'name', format: shown), '新患者甲');
    expect(patientFieldWillWriteShown(item, 'age', format: shown), '30');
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
