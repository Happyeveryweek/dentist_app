import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/widgets/compact_dental_chart.dart';
import 'package:dentist_app/features/ai_assistant/widgets/draft_detail_view.dart';
import 'package:dentist_app/features/ai_assistant/widgets/field_choice_tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _rawKeys = [
  'db',
  'conflicts',
  'fills',
  'newSlots',
  'existingJson',
  'itemNameBase',
  'itemSourceBase',
  'chargeItemUncertain',
  'chargeItemPaper',
  'processingFee',
  'tooth',
  'patientId',
  'dentalJson',
  'baseJson',
  'baseAction',
  'baseReason',
  'waitingPatient',
  'receivableBlank',
  'receivedBlank',
  'positions',
  'groups',
  'crosses',
  'topLeft',
  'paperDate',
  'medicalRecordNumber',
  'firstVisitDate',
];

List<DraftItem> _items() {
  final dental = jsonEncode({
    'date-1': '2026-10-20',
    'chart1-top-left-1': '6',
    'chart1-top-right-1': '',
    'chart1-bottom-left-1': '',
    'chart1-bottom-right-1': '',
    'chart1-note-1': '补牙',
  });
  return [
    DraftItem(
      id: 'group-1',
      label: '患者 1',
      kind: 'patient',
      action: DraftAction.update,
      source: 'img-1 第 0 行、img-1 第 1 行',
      groupKey: 'group-1',
      fields: {
        'name': '测试1',
        'gender': '男',
        'age': '35',
        'phone': '222',
        'address': '新地址',
        'patientId': 7,
        'visitDate': '2026-10-20',
        'db': {
          'name': '测试1',
          'phone': '111',
          'address': '老地址',
          'medicalRecordNumber': 'MR001',
          'firstVisitDate': '2026-01-02',
        },
        'conflicts': [
          {'key': 'address', 'label': '地址', 'db': '老地址', 'paper': '新地址'},
          {'key': 'phone', 'label': '电话', 'db': '111', 'paper': '222'},
        ],
        'fills': ['age'],
        'resolution': {
          'fields': {'address': 'db', 'phone': 'paper'},
        },
        'baseAction': 'update',
      },
    ),
    DraftItem(
      id: 'group-1-tooth',
      label: '患者 1 牙位',
      kind: 'tooth',
      action: DraftAction.append,
      source: 'img-1 第 0 行',
      groupKey: 'group-1',
      fields: {
        'date': '2026-10-20',
        'dentalJson': dental,
        'baseJson': dental,
        'newSlots': ['1:1'],
        'existingJson': '',
        'positions': ['1:1'],
        'groups': ['1'],
      },
    ),
    DraftItem(
      id: 'charge-1',
      label: '收费 1',
      kind: 'charge',
      action: DraftAction.create,
      source: 'img-1 第 0 行',
      groupKey: 'group-1',
      fields: {
        'patientId': 7,
        'itemName': '根管治疗第一次',
        'itemSource': '收费项目',
        'itemNameBase': '根管治疗第一次',
        'itemSourceBase': '收费项目',
        'chargeItemUncertain': false,
        'chargeItemPaper': '根管治疗第一次',
        'itemPrice': 800.0,
        'totalPrice': 500.0,
        'receivableBlank': false,
        'receivedBlank': false,
        'processingFee': 0,
        'quantity': 1,
        'paymentMethod': '微信',
        'chargeDate': '2026-10-20',
        'waitingPatient': false,
      },
    ),
    DraftItem(
      id: 'appointment-1',
      label: '预约 1',
      kind: 'appointment',
      action: DraftAction.create,
      source: 'img-1 第 0 行',
      groupKey: 'group-1',
      fields: {
        'patientId': 7,
        'date': '2026-10-27',
        'paperDate': '10.27',
        'time': '09:10',
        'item': '复查',
        'tooth': {
          'topLeft': '6',
          'topRight': '',
          'bottomLeft': '',
          'bottomRight': '',
        },
        'waitingPatient': false,
      },
    ),
  ];
}

Future<List<String>> _texts(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: DraftDetailView(
            items: _items(),
            rowOffsets: const {'img-1': 1},
            showDebug: false,
          ),
        ),
      ),
    ),
  );
  return [
    for (final w in tester.widgetList<Text>(find.byType(Text)))
      w.data ?? w.textSpan?.toPlainText() ?? '',
  ];
}

void main() {
  testWidgets('明细不出现英文字段名、原始 JSON、800.0、布尔值', (tester) async {
    final texts = await _texts(tester);
    final all = texts.join('\n');
    for (final key in _rawKeys) {
      expect(
        RegExp('\\b$key\\b').hasMatch(all),
        isFalse,
        reason: '出现了内部字段 $key',
      );
    }
    expect(all, isNot(contains('{')));
    expect(all, isNot(contains('[')));
    expect(all, isNot(contains('800.0')));
    expect(RegExp(r'\b(true|false|null)\b').hasMatch(all), isFalse);
    expect(all, isNot(contains('第 0 行')));
  });

  testWidgets('明细字段为中文标签，金额 ¥，行号从 1 开始，牙位为十字', (tester) async {
    final texts = await _texts(tester);
    for (final label in [
      '姓名',
      '性别',
      '年龄',
      '电话',
      '地址',
      '病历号',
      '初诊日期',
      '本次就诊',
      '收费项目',
      '项目来源',
      '应收',
      '实收',
      '支付方式',
      '收费日期',
      '日期',
      '时间',
      '预约项目',
      '牙位',
    ]) {
      expect(texts, contains(label), reason: label);
    }
    expect(texts, contains('¥800'));
    expect(texts, contains('¥500'));
    expect(texts, contains('来源：img-1 第 1 行、img-1 第 2 行'));
    expect(texts, contains('2026-01-02'));
    expect(texts, contains('MR001'));
    expect(find.byType(CompactDentalChart), findsNWidgets(2));
    final tags =
        tester
            .widgetList<FieldChoiceTag>(find.byType(FieldChoiceTag))
            .map((t) => t.status)
            .toSet();
    expect(tags, {'keep', 'update', 'fill'});
  });

  test('displayRowText 统一把 0 起的行号转成 1 起', () {
    const offsets = {'img-1': 1, 'img-2': 0};
    expect(
      displayRowText('img-1 第 0 行、img-2 第 3 行', offsets),
      'img-1 第 1 行、img-2 第 3 行',
    );
    expect(displayRowText('收费项目（已并入第 2、3 行）', offsets), '收费项目（已并入第 3、4 行）');
    expect(displayRowText('img-1 第 1 行', const {'img-1': 0}), 'img-1 第 1 行');
    expect(
      rowDisplayOffsets([
        const PaperRow(imageId: 'a', rowIndex: 0),
        const PaperRow(imageId: 'b', rowIndex: 1),
      ]),
      {'a': 1, 'b': 0},
    );
  });
}
