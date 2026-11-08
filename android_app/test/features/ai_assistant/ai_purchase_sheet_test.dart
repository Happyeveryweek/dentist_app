import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:flutter_test/flutter_test.dart';

PaperRow _line(
  int row, {
  String image = 'img-1',
  String? name,
  String? quantity,
  String? unit,
  String? price,
  String? type,
  bool voided = false,
  bool strikeUncertain = false,
  List<String> uncertain = const [],
}) => PaperRow(
  imageId: image,
  rowIndex: row,
  rawText: '$name $quantity $unit $price',
  materialName: name,
  quantityText: quantity,
  unit: unit,
  unitPriceText: price,
  materialType: type,
  voided: voided,
  strikeUncertain: strikeUncertain,
  strikeNote: strikeUncertain ? '数量格有划线' : null,
  uncertainFields: uncertain,
);

const _catalog = [
  MaterialCandidate(id: 4, name: '光固化树脂', type: '牙科材料', unit: '支'),
  MaterialCandidate(id: 5, name: '一次性手套', type: '防护用品', unit: '盒'),
  MaterialCandidate(id: 6, name: '一次性手套（大号）', type: '防护用品', unit: '盒'),
];

const _sheet = PurchaseSheet(
  imageId: 'img-1',
  purchaseDate: '2026-10-20',
  supplier: '华美牙科',
);

EntryDraft _build(
  List<PaperRow> rows, {
  List<PurchaseSheet> sheets = const [_sheet],
  List<String> images = const ['img-1'],
  Map<String, String> choices = const {},
  Map<String, String> strikes = const {},
}) {
  final (kept, _) = dropVoidedRows(rows, strikes);
  return buildPurchaseDraft(
    rows: kept,
    imageIds: images,
    sheets: sheets,
    choices: choices,
    materials: _catalog,
  );
}

List<DraftItem> _kind(EntryDraft draft, String kind) => [
  for (final item in draft.items)
    if (item.kind == kind) item,
];

void main() {
  test('明细跳过按来源行保存，共用材料仍保留，专用材料和问题行不再阻塞提交', () {
    final rows = [
      _line(1, name: '跳过专用材料', quantity: '2', unit: '盒', price: '10'),
      _line(2, name: '光固化树脂', quantity: '2', unit: '支', price: '20'),
      _line(3, name: '光固化树脂', quantity: '3', unit: '支', price: '20'),
      _line(4, name: '待补项', uncertain: ['quantity']),
    ];
    final draft = _build(
      rows,
      choices: {
        purchaseChoiceKey('skip', 'img-1#1'): 'true',
        purchaseChoiceKey('skip', 'img-1#3'): 'true',
        purchaseChoiceKey('skip', 'img-1#4'): 'true',
      },
    );
    expect(
      _kind(
        draft,
        'purchase',
      ).where((item) => !item.skipped).single.fields['rowRef'],
      'img-1#2',
    );
    expect(_kind(draft, 'purchaseSheet').single.fields['lineCount'], 1);
    final active =
        _kind(draft, 'material').where((item) => !item.skipped).single;
    expect(active.fields['name'], '光固化树脂');
    expect(active.fields['rowRefs'], ['img-1#2', 'img-1#3']);
    final plan = planSubmit(
      draft,
      shownVersion: draft.version,
      displayed: true,
      partial: false,
    );
    expect(plan.allowed, isTrue);
    expect(plan.ready.where((item) => item.kind == 'purchase'), hasLength(1));
    expect(plan.ready.any((item) => item.fields['name'] == '跳过专用材料'), isFalse);
    expect(recordHasIssues(draft.items), isFalse);
  });
  test('全部明细跳过不生成空单，撤销一行恢复原内容；提交锁定保留跳过标记', () {
    final rows = [
      _line(1, name: '光固化树脂', quantity: '2', unit: '支', price: '20'),
      _line(2, name: '一次性手套', quantity: '3', unit: '盒', price: '10'),
    ];
    final all = _build(
      rows,
      choices: {
        purchaseChoiceKey('skip', 'img-1#1'): 'true',
        purchaseChoiceKey('skip', 'img-1#2'): 'true',
      },
    );
    expect(_kind(all, 'purchaseSheet').single.skipped, isTrue);
    expect(
      planSubmit(
        all,
        shownVersion: all.version,
        displayed: true,
        partial: true,
      ).ready,
      isEmpty,
    );
    final restored = _build(
      rows,
      choices: {purchaseChoiceKey('skip', 'img-1#2'): 'true'},
    );
    final head = _kind(restored, 'purchaseSheet').single;
    expect(head.skipped, isFalse);
    expect(_kind(restored, 'purchase').first.fields['quantity'], 2);
    final record = SubmittedRecord(
      key: recordKeyOf(head),
      name: '测试采购单',
      refs: sourceRowRefs(head.source),
      lines: ['采购单 1：主库已确认。'],
      at: DateTime(2026, 11, 2),
    );
    lockSubmittedRecords(restored, {record.key: record});
    expect(isSubmittedItem(_kind(restored, 'purchase').first), isTrue);
    expect(
      _kind(restored, 'purchase').last.blockReason,
      purchaseLineSkippedReason,
    );
    expect(isSubmittedItem(_kind(restored, 'purchase').last), isFalse);
    final doc = AiSessionDocument(
      sessionId: 'skip',
      accountUserId: 1,
      databaseUuid: 'test',
      mode: AiSessionMode.purchase,
      scopes: {},
      anchorDate: DateTime(2026, 11, 2),
      draft: all,
      results: ['其它采购单：主库已确认。'],
      submittedRecords: {record.key: record},
    );
    expect(doc.entryCompleted, isFalse, reason: '全部跳过的草稿仍应允许撤销');
  });
  group('单头', () {
    test('日期、供应商照识别；备注按日期生成；医生在提交时取当前账号', () {
      final draft = _build([_line(1, name: '光固化树脂', quantity: '2', unit: '支')]);
      final head = _kind(draft, 'purchaseSheet').single;
      expect(head.label, '采购单 1');
      expect(head.fields['date'], '2026-10-20');
      expect(head.fields['supplier'], '华美牙科');
      expect(head.fields['notes'], '20261020采购单');
      expect(head.action, DraftAction.create);
      expect(pendingChecks(head), isEmpty);
      expect(purchaseRemark(DateTime(2026, 1, 5)), '20260105采购单');
    });

    test('供应商没写：挂起待补（阻塞录入），补上后放行', () {
      final rows = [_line(1, name: '光固化树脂', quantity: '2', unit: '支')];
      const noSupplier = PurchaseSheet(
        imageId: 'img-1',
        purchaseDate: '2026-10-20',
      );
      var draft = _build(rows, sheets: const [noSupplier]);
      var head = _kind(draft, 'purchaseSheet').single;
      expect(head.blocksSubmit, isTrue);
      expect(pendingChecks(head), ['sheetFix:supplier']);
      expect(checkMessage(head, 'sheetFix:supplier'), contains('供应商'));
      expect(recordHasIssues(recordItems(draft, head.groupKey!)), isTrue);
      draft = _build(
        rows,
        sheets: const [noSupplier],
        choices: {purchaseChoiceKey('supplier', 'img-1'): '新供应商'},
      );
      head = _kind(draft, 'purchaseSheet').single;
      expect(head.fields['supplier'], '新供应商');
      expect(head.blocksSubmit, isFalse);
    });

    test('日期没写或看不清：不猜，问用户；看不清时显示识别值', () {
      final rows = [_line(1, name: '光固化树脂', quantity: '2', unit: '支')];
      var draft = _build(
        rows,
        sheets: const [PurchaseSheet(imageId: 'img-1', supplier: '华美牙科')],
      );
      var head = _kind(draft, 'purchaseSheet').single;
      expect(head.fields['date'], isNull);
      expect(head.fields['notes'], isNull);
      expect(pendingChecks(head), ['sheetFix:date']);
      draft = _build(
        rows,
        sheets: const [
          PurchaseSheet(
            imageId: 'img-1',
            purchaseDate: '2026-10-28',
            supplier: '华美牙科',
            uncertainFields: ['purchaseDate'],
          ),
        ],
      );
      head = _kind(draft, 'purchaseSheet').single;
      expect(pendingChecks(head), ['sheetFix:date']);
      expect(checkMessage(head, 'sheetFix:date'), contains('2026-10-28'));
      draft = _build(
        rows,
        sheets: const [
          PurchaseSheet(
            imageId: 'img-1',
            purchaseDate: '2026-10-28',
            supplier: '华美牙科',
            uncertainFields: ['purchaseDate'],
          ),
        ],
        choices: {purchaseChoiceKey('date', 'img-1'): '2026-10-18'},
      );
      head = _kind(draft, 'purchaseSheet').single;
      expect(head.fields['date'], '2026-10-18');
      expect(head.fields['notes'], '20261018采购单');
      expect(pendingChecks(head), isEmpty);
    });
  });

  group('明细', () {
    test('名称、数量、单位必填；单价可空；照识别填写', () {
      final draft = _build([
        _line(1, name: '光固化树脂', quantity: '2', unit: '支'),
        _line(2, name: '棉签', unit: '包', price: '3.5'),
        _line(3, quantity: '1', unit: '盒', price: '10'),
        _line(4, name: '口杯', quantity: '1.5', price: '2'),
      ]);
      final lines = _kind(draft, 'purchase');
      expect(lines, hasLength(4));
      expect(lines[0].action, DraftAction.create);
      expect(lines[0].fields['unitPrice'], isNull);
      expect(lines[0].fields['totalPrice'], isNull);
      expect(pendingChecks(lines[0]), isEmpty);
      expect(pendingChecks(lines[1]), ['lineFix:quantity']);
      expect(pendingChecks(lines[2]), ['lineFix:name']);
      expect(pendingChecks(lines[3]), ['lineFix:quantity', 'lineFix:unit']);
      expect(checkMessage(lines[3], 'lineFix:quantity'), contains('1.5'));
      expect(lines.skip(1).every((l) => l.blocksSubmit), isTrue);
    });

    test('单价写了但看不清：问用户，可确认留空', () {
      var draft = _build([
        _line(1, name: '光固化树脂', quantity: '2', unit: '支', price: '1?'),
      ]);
      expect(pendingChecks(_kind(draft, 'purchase').single), [
        'lineFix:unitPrice',
      ]);
      draft = _build(
        [_line(1, name: '光固化树脂', quantity: '2', unit: '支', price: '1?')],
        choices: {purchaseChoiceKey('unitPrice', 'img-1#1'): ''},
      );
      final line = _kind(draft, 'purchase').single;
      expect(pendingChecks(line), isEmpty);
      expect(line.fields['unitPrice'], isNull);
    });

    test('模型标了看不清的字段：确认前挂起，确认原值后放行', () {
      final rows = [
        _line(
          1,
          name: '光固化树脂',
          quantity: '2',
          unit: '支',
          uncertain: ['quantityText'],
        ),
      ];
      expect(pendingChecks(_kind(_build(rows), 'purchase').single), [
        'lineFix:quantity',
      ]);
      final draft = _build(
        rows,
        choices: {purchaseChoiceKey('quantity', 'img-1#1'): '2'},
      );
      expect(pendingChecks(_kind(draft, 'purchase').single), isEmpty);
    });

    test('完全空白的行不生成明细', () {
      final draft = _build([
        _line(1, name: '光固化树脂', quantity: '2', unit: '支'),
        _line(2),
      ]);
      expect(_kind(draft, 'purchase'), hasLength(1));
    });
  });

  group('划线', () {
    test('整行划掉：不导入；单格改写：照改后的值导入', () {
      final draft = _build([
        _line(1, name: '光固化树脂', quantity: '2', unit: '支', voided: true),
        _line(2, name: '棉签', quantity: '3', unit: '包'),
      ]);
      final lines = _kind(draft, 'purchase');
      expect(lines.single.fields['name'], '棉签');
      expect(lines.single.fields['quantity'], 3);
    });

    test('拿不准：挂起问保留／忽略；选了之后放行或去掉', () {
      final rows = [
        _line(
          1,
          name: '光固化树脂',
          quantity: '2',
          unit: '支',
          strikeUncertain: true,
        ),
        _line(2, name: '棉签', quantity: '3', unit: '包'),
      ];
      var draft = _build(rows);
      var first = _kind(draft, 'purchase').first;
      expect(pendingChecks(first), ['strikeRow:img-1#1']);
      expect(first.blocksSubmit, isTrue);
      expect(checkMessage(first, 'strikeRow:img-1#1'), contains('保留'));
      draft = _build(rows, strikes: {'img-1#1': 'keep'});
      first = _kind(draft, 'purchase').first;
      expect(pendingChecks(first), isEmpty);
      draft = _build(rows, strikes: {'img-1#1': 'ignore'});
      expect(_kind(draft, 'purchase').single.fields['name'], '棉签');
    });
  });

  group('材料匹配', () {
    test('规范化后完全一致：自动关联', () {
      final draft = _build([
        _line(1, name: '光固化 树脂', quantity: '2', unit: '支'),
      ]);
      final material = _kind(draft, 'material').single;
      expect(material.action, DraftAction.exists);
      expect(material.fields['materialId'], 4);
      expect(_kind(draft, 'purchase').single.linkId, material.label);
    });

    test('名称相近：不替用户决定，列出候选；可选关联或新增', () {
      final rows = [_line(1, name: '手套', quantity: '2', unit: '盒')];
      var material = _kind(_build(rows), 'material').single;
      expect(material.action, DraftAction.choose);
      expect(material.blocksSubmit, isTrue);
      final ids = [
        for (final c in material.fields['candidates'] as List) (c as Map)['id'],
      ];
      expect(ids, containsAll([5, 6]));
      material =
          _kind(
            _build(
              rows,
              choices: {purchaseChoiceKey('material', 'img-1#1'): 'link:6'},
            ),
            'material',
          ).single;
      expect(material.action, DraftAction.exists);
      expect(material.fields['materialId'], 6);
      material =
          _kind(
            _build(
              rows,
              choices: {purchaseChoiceKey('material', 'img-1#1'): 'create'},
            ),
            'material',
          ).single;
      expect(material.action, DraftAction.create);
      expect(material.fields['name'], '手套');
      expect(material.fields['unit'], '盒');
      expect(material.fields['type'], '防护用品');
    });

    test('库里有多条同名：要选', () {
      final decision = decideMaterial(
        rawName: '树脂',
        unit: '盒',
        candidates: const [
          MaterialCandidate(id: 1, name: '树脂', type: '牙科材料', unit: '支'),
          MaterialCandidate(id: 2, name: '树脂', type: '牙科材料', unit: '管'),
        ],
      );
      expect(decision.kind, MaterialLink.ambiguous);
    });

    test('没有相近：新增，分类优先用模型建议，其次按名称推断，用户可改', () {
      var draft = _build([
        _line(1, name: '阿替卡因', quantity: '1', unit: '盒'),
        _line(2, name: '神秘物件', quantity: '1', unit: '个', type: '办公用品'),
        _line(3, name: '奇异零件', quantity: '1', unit: '个', type: '不存在的分类'),
      ]);
      final materials = _kind(draft, 'material');
      expect(materials.map((m) => m.action), everyElement(DraftAction.create));
      expect(materials[0].fields['type'], '局部麻醉药');
      expect(materials[0].fields['typeSource'], '按名称推断');
      expect(materials[1].fields['type'], '办公用品');
      expect(materials[1].fields['typeSource'], '助手建议');
      expect(materials[2].fields['type'], '其他');
      draft = _build(
        [_line(1, name: '阿替卡因', quantity: '1', unit: '盒')],
        choices: {purchaseChoiceKey('type', 'img-1#1'): '药品'},
      );
      expect(_kind(draft, 'material').single.fields['type'], '药品');
      expect(_kind(draft, 'material').single.fields['typeSource'], '你选择的');
    });

    test('同一张单上同名同单位的新材料只建一次', () {
      final draft = _build([
        _line(1, name: '新材料', quantity: '1', unit: '盒'),
        _line(2, name: '新材料', quantity: '2', unit: '盒'),
      ]);
      final material = _kind(draft, 'material').single;
      expect(material.fields['rowRefs'], ['img-1#1', 'img-1#2']);
      expect(_kind(draft, 'purchase').map((l) => l.linkId).toSet(), {
        material.label,
      });
    });

    test('分类推断', () {
      expect(guessMaterialType('一次性口罩'), '防护用品');
      expect(guessMaterialType('75%酒精'), '消毒用品');
      expect(guessMaterialType('镍钛根管锉'), '根管治疗器械');
      expect(guessMaterialType('某某'), '其他');
    });
  });

  group('多张采购单与提交计划', () {
    final rows = [
      _line(1, name: '光固化树脂', quantity: '2', unit: '支'),
      _line(1, image: 'img-2', name: '棉签', quantity: '3', unit: '包'),
      _line(2, image: 'img-2', name: '口杯', unit: '包'),
    ];
    const sheets = [
      _sheet,
      PurchaseSheet(
        imageId: 'img-2',
        purchaseDate: '2026-10-21',
        supplier: '乙公司',
      ),
    ];

    test('每张图片一张采购单，单头各自独立', () {
      final draft = _build(
        rows,
        sheets: sheets,
        images: const ['img-1', 'img-2'],
      );
      final heads = _kind(draft, 'purchaseSheet');
      expect(heads.map((h) => h.fields['supplier']), ['华美牙科', '乙公司']);
      expect(heads.map(recordKeyOf), ['purchase|img-1', 'purchase|img-2']);
      expect(paperOrder(draft, const ['img-1', 'img-2']), {
        'purchase|img-1': 1,
        'purchase|img-2': 2,
      });
      expect(recordNameOf(heads[1]), '采购单 2026-10-21');
    });

    test('只提交可录入项：有待补明细的整张单都不提交', () {
      final draft = _build(
        rows,
        sheets: sheets,
        images: const ['img-1', 'img-2'],
      );
      final plan = planSubmit(
        draft,
        shownVersion: 1,
        displayed: true,
        partial: true,
      );
      expect(plan.allowed, isTrue);
      expect(plan.ready.map((i) => i.groupKey).toSet(), {'sheet:img-1'});
      final whole = planSubmit(
        draft,
        shownVersion: 1,
        displayed: true,
        partial: false,
      );
      expect(whole.allowed, isFalse);
    });

    test('回执：整张单每项都写入才算录入；提示文案用“采购单N 日期”', () {
      final draft = _build(
        rows,
        sheets: sheets,
        images: const ['img-1', 'img-2'],
      );
      final group = recordItems(draft, 'sheet:img-1');
      final material = group.firstWhere((i) => i.kind == 'material');
      final lines = [
        '${material.label}：已关联。材料编号 4，不修改材料',
        '采购单 1、采购 1：本地已保存／待同步。采购单编号 1，明细 1 条',
      ];
      final done = recordsFromResults(
        draft: draft,
        submittedItems: group,
        results: lines,
        at: DateTime(2026, 10, 20),
      );
      expect(done.single.key, 'purchase|img-1');
      expect(done.single.charges, 1);
      final outcome = recordOutcome(
        draft: draft,
        submittedItems: group,
        results: lines,
        succeededKeys: {done.single.key},
        order: paperOrder(draft, const ['img-1', 'img-2']),
      );
      expect(submitToastMessage(outcome), '采购单1 2026-10-20 录入成功');
      final failed = recordsFromResults(
        draft: draft,
        submittedItems: group,
        results: [lines.first, '采购单 1、采购 1：结果待核实。采购单已提交，回查明细内容不一致'],
        at: DateTime(2026, 10, 20),
      );
      expect(failed, isEmpty);
    });

    test('已录入的采购单只读：锁定、聊天点名被拦下', () {
      final draft = _build(
        rows,
        sheets: sheets,
        images: const ['img-1', 'img-2'],
      );
      final submitted = {
        'purchase|img-1': SubmittedRecord(
          key: 'purchase|img-1',
          name: '采购单 2026-10-20',
          refs: const ['img-1#1'],
          lines: const [],
          at: DateTime(2026, 10, 20),
        ),
      };
      lockSubmittedRecords(draft, submitted);
      final group = recordItems(draft, 'sheet:img-1');
      expect(group.every(isSubmittedItem), isTrue);
      expect(recordLocked(draft, submitted, draft.byLabel('采购 1')!), isTrue);
      expect(recordLocked(draft, submitted, draft.byLabel('采购 2')!), isFalse);
      expect(lockedChatTarget(draft, submitted, '采购 1 数量 5')?.label, '采购 1');
      expect(lockedChatTarget(draft, submitted, '采购单 1 供应商 丙'), isNotNull);
      expect(lockedChatTarget(draft, submitted, '采购 2 数量 5'), isNull);
    });
  });

  test('聊天固定句式转成补充／选择', () {
    final draft = _build([_line(1, name: '新材料', quantity: '2', unit: '盒')]);
    expect(purchaseChatChoice(draft, '采购 1 数量 5')!.$2, {
      'quantity@img-1#1': '5',
    });
    expect(purchaseChatChoice(draft, '采购 1 单价 留空')!.$2, {
      'unitPrice@img-1#1': '',
    });
    expect(purchaseChatChoice(draft, '采购 1 数量 1.5')!.$2, isEmpty);
    expect(purchaseChatChoice(draft, '采购单 1 供应商 丙公司')!.$2, {
      'supplier@img-1': '丙公司',
    });
    expect(purchaseChatChoice(draft, '采购单 1 日期 2026年10月9日')!.$2, {
      'date@img-1': '2026-10-09',
    });
    expect(purchaseChatChoice(draft, '材料 1 分类 牙科耗材')!.$2, {
      'type@img-1#1': '牙科耗材',
    });
    expect(purchaseChatChoice(draft, '材料 1 分类 不存在')!.$2, isEmpty);
    expect(purchaseChatChoice(draft, '你好'), isNull);
  });

  test('识别 schema、提示词与解析：每张单头、分类建议、划线', () {
    final schema = jsonEncode(paperSchema());
    expect(schema, contains('"sheets"'));
    expect(schema, contains('"materialType"'));
    expect(purchaseInstructions, contains('材料名称、数量、单位、单价'));
    expect(purchaseInstructions, contains('voided=true'));
    expect(purchaseInstructions, contains('横跨两个及以上格子'));
    expect(purchaseInstructions, contains('划线只在一个格子内'));
    expect(purchaseInstructions, contains('这一格里写的改正值'));
    expect(purchaseInstructions, contains('不要用今天'));
    final doc = parseRecognition({
      'purchaseDate': '2026-10-20',
      'supplier': '甲',
      'sheets': [
        {
          'imageId': 'img-1',
          'purchaseDate': '2026-10-20',
          'supplier': '甲',
          'uncertainFields': ['supplier'],
        },
      ],
      'rows': [
        {
          'imageId': 'img-1',
          'rowIndex': 1,
          'rawText': '',
          'materialName': '棉签',
          'quantityText': '2',
          'unit': '包',
          'unitPriceText': null,
          'materialType': '一次性用品',
          'voided': false,
          'strikeUncertain': false,
          'strikeNote': null,
          'uncertainFields': [],
        },
      ],
    });
    expect(doc.sheets.single.uncertainFields, ['supplier']);
    expect(doc.rows.single.materialType, '一次性用品');
  });

  test('会话存档保留单头、用户选择和分类建议', () {
    final doc = AiSessionDocument(
      sessionId: 's',
      accountUserId: 1,
      databaseUuid: 'db',
      mode: AiSessionMode.purchase,
      scopes: const {},
      anchorDate: DateTime(2026, 10, 20),
      rows: [_line(1, name: '棉签', quantity: '2', unit: '包', type: '一次性用品')],
      purchaseSheets: const [_sheet],
      purchaseChoices: const {'supplier@img-1': '乙'},
    );
    final back = parseAiSession(jsonEncode(doc.toJson()))!;
    expect(back.purchaseSheets.single.supplier, '华美牙科');
    expect(back.purchaseChoices, {'supplier@img-1': '乙'});
    expect(back.rows.single.materialType, '一次性用品');
  });

  test('合并单头：已录入的单和限定修订以外的单保持原样', () {
    const old = [_sheet, PurchaseSheet(imageId: 'img-2', supplier: '乙')];
    const fresh = [
      PurchaseSheet(imageId: 'img-1', supplier: '改了'),
      PurchaseSheet(imageId: 'img-2', supplier: '乙2'),
    ];
    final merged = mergePurchaseSheets(
      previous: old,
      next: fresh,
      imageIds: const ['img-1', 'img-2'],
      keep: const {'img-1'},
    );
    expect(merged.map((s) => s.supplier), ['华美牙科', '乙2']);
  });

  test('采购回查：单头或明细不一致即失败', () {
    final head = {
      'purchase_date': '2026-10-20',
      'supplier': '甲',
      'notes': '20261020采购单',
      'doctor': '王医生',
    };
    final line = {
      'material_id': 4,
      'material_name': '棉签',
      'quantity': 2,
      'unit': '包',
      'unit_price': 0.0,
    };
    expect(
      purchaseWriteMismatch(
        expectedHead: head,
        storedHead: {...head, 'purchase_date': '2026-10-20 00:00:00'},
        expectedLines: [line],
        storedLines: [
          {...line, 'unit_price': '0.00'},
        ],
      ),
      isNull,
    );
    expect(
      purchaseWriteMismatch(
        expectedHead: head,
        storedHead: {...head, 'notes': null},
        expectedLines: [line],
        storedLines: [line],
      ),
      '备注不一致',
    );
    expect(
      purchaseWriteMismatch(
        expectedHead: head,
        storedHead: head,
        expectedLines: [line],
        storedLines: [
          {...line, 'quantity': 3},
        ],
      ),
      '明细内容不一致',
    );
    expect(
      materialWriteMismatch(
        {'material_name': '棉签', 'unit': '包', 'material_type': '一次性用品'},
        {'material_name': '棉签', 'unit': '个', 'material_type': '一次性用品'},
      ),
      '材料单位不一致',
    );
  });

  group('多张图合并', () {
    const a = PurchaseSheet(
      imageId: 'img-1',
      purchaseDate: '2026-10-20',
      supplier: '华美牙科',
    );
    const b = PurchaseSheet(
      imageId: 'img-2',
      purchaseDate: '2026-10-20',
      supplier: ' 华美 牙科。',
    );
    final rows = [
      _line(1, name: '光固化树脂', quantity: '2', unit: '支'),
      _line(1, image: 'img-2', name: '一次性手套', quantity: '3', unit: '盒'),
    ];

    test('同日期、同供应商（去空白标点）合成一张，保留来源图与行', () {
      final draft = _build(rows, sheets: [a, b], images: ['img-1', 'img-2']);
      final head = _kind(draft, 'purchaseSheet').single;
      expect(head.fields['imageIds'], ['img-1', 'img-2']);
      expect(head.action, DraftAction.create);
      expect(recordKeyOf(head), 'purchase|img-1+img-2');
      final lines = _kind(draft, 'purchase');
      expect(lines.map((l) => l.fields['rowRef']), ['img-1#1', 'img-2#1']);
      expect(lines.map((l) => l.fields['page']), [1, 2]);
      expect(lines.every((l) => l.groupKey == head.groupKey), isTrue);
    });

    test('日期或供应商不同 → 分开', () {
      const c = PurchaseSheet(
        imageId: 'img-2',
        purchaseDate: '2026-10-21',
        supplier: '华美牙科',
      );
      const d = PurchaseSheet(
        imageId: 'img-2',
        purchaseDate: '2026-10-20',
        supplier: '康泰医疗',
      );
      for (final other in [c, d]) {
        final draft = _build(
          rows,
          sheets: [a, other],
          images: ['img-1', 'img-2'],
        );
        expect(_kind(draft, 'purchaseSheet'), hasLength(2));
      }
    });

    test('一页没写供应商但日期相同 → 先问，不自动合并；选并入/单独', () {
      const blank = PurchaseSheet(imageId: 'img-2', purchaseDate: '2026-10-20');
      final draft = _build(
        rows,
        sheets: [a, blank],
        images: ['img-1', 'img-2'],
      );
      final heads = _kind(draft, 'purchaseSheet');
      expect(heads, hasLength(2));
      final second = heads[1];
      expect(second.fields['missing'], ['merge']);
      expect(second.blocksSubmit, isTrue);
      expect(pendingChecks(second), ['sheetFix:merge']);
      expect(checkMessage(second, 'sheetFix:merge'), contains('采购单 1（华美牙科）'));

      final chat = purchaseChatChoice(draft, '采购单2并入采购单1')!;
      expect(chat.$2, {'merge@img-2': 'img-1'});
      final merged = _build(
        rows,
        sheets: [a, blank],
        images: ['img-1', 'img-2'],
        choices: chat.$2,
      );
      final head = _kind(merged, 'purchaseSheet').single;
      expect(head.fields['imageIds'], ['img-1', 'img-2']);
      expect(head.fields['supplier'], '华美牙科');

      final apart = _build(
        rows,
        sheets: [a, blank],
        images: ['img-1', 'img-2'],
        choices: purchaseChatChoice(draft, '采购单2单独')!.$2,
      );
      final split = _kind(apart, 'purchaseSheet');
      expect(split, hasLength(2));
      expect(split[1].fields['missing'], ['supplier']);
    });

    test('已录入的采购单不再并入新页', () {
      final draft = buildPurchaseDraft(
        rows: rows,
        imageIds: const ['img-1', 'img-2'],
        sheets: const [a, b],
        materials: _catalog,
        frozen: const [
          ['img-1'],
        ],
      );
      expect(_kind(draft, 'purchaseSheet'), hasLength(2));
    });
  });
}
