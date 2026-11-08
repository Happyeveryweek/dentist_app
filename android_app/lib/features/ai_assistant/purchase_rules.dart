part of 'ai_rules.dart';

const purchaseLineSkippedReason = '本次跳过采购明细';
const purchaseAllLinesSkippedReason = '本单明细全部跳过';

// 采购单识别：每张图片是一张采购单（一条“记录”）。
// 单头（日期、供应商）→ purchaseSheet；每个纸面行 → purchase；
// 每行对应的材料 → material（已有的关联，没有的新增，相近的由用户选）。

/// 一张采购单的单头（按图片）。
class PurchaseSheet {
  const PurchaseSheet({
    required this.imageId,
    this.purchaseDate,
    this.supplier,
    this.uncertainFields = const [],
  });

  final String imageId;
  final String? purchaseDate;
  final String? supplier;
  final List<String> uncertainFields;

  Map<String, Object?> toJson() => {
    'imageId': imageId,
    'purchaseDate': purchaseDate,
    'supplier': supplier,
    'uncertainFields': uncertainFields,
  };

  static PurchaseSheet? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final imageId = raw['imageId'];
    if (imageId is! String || imageId.trim().isEmpty) return null;
    String? text(Object? value) => blankToNull(value?.toString());
    return PurchaseSheet(
      imageId: imageId,
      purchaseDate: text(raw['purchaseDate']),
      supplier: text(raw['supplier']),
      uncertainFields: [
        for (final f
            in raw['uncertainFields'] is List
                ? raw['uncertainFields'] as List
                : const [])
          if (f is String) f,
      ],
    );
  }
}

/// 用户补充／选择的键：date@图片、supplier@图片、name@图片#行、quantity@…、
/// unit@…、unitPrice@…、material@…（link:编号／create）、type@…（材料分类）。
String purchaseChoiceKey(String kind, String ref) => '$kind@$ref';

/// 采购明细必填字段（单价可空）。
const purchaseLineFields = ['name', 'quantity', 'unit', 'unitPrice'];

const _purchaseFieldLabels = {
  'name': '材料名称',
  'quantity': '数量',
  'unit': '单位',
  'unitPrice': '单价',
  'date': '采购日期',
  'supplier': '供应商',
  'merge': '是否合并',
};

String purchaseFieldLabel(String field) => _purchaseFieldLabels[field] ?? field;

const _paperFieldOf = {
  'name': 'materialName',
  'quantity': 'quantityText',
  'unit': 'unit',
  'unitPrice': 'unitPriceText',
};

/// 采购单备注：yyyyMMdd采购单。
String purchaseRemark(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}采购单';

/// 数量：只接受正整数（库里是整数）。
int? parsePurchaseQuantity(String? text) {
  final value = blankToNull(text);
  if (value == null) return null;
  final parsed = int.tryParse(value);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

/// 按材料名称推断分类（模型没给或给的不是现有分类时使用）。
String guessMaterialType(String name) {
  const rules = <String, List<String>>{
    '局部麻醉药': ['麻醉', '卡因', '必兰', '麻药', '碧兰'],
    '防护用品': ['手套', '口罩', '帽', '隔离衣', '面罩', '护目', '鞋套', '防护'],
    '消毒用品': ['消毒', '酒精', '碘伏', '戊二醛', '含氯', '洗手液', '消毒液', '灭菌'],
    '根管治疗器械': ['根管', '锉', '扩大针', '牙胶尖', '侧压器', '拔髓针', '光滑髓针'],
    '正畸材料': ['托槽', '弓丝', '正畸', '结扎', '颊面管', '橡皮链'],
    '口腔护理用品': ['牙刷', '牙膏', '牙线', '漱口', '冲牙'],
    '一次性用品': [
      '一次性',
      '吸唾',
      '口杯',
      '治疗巾',
      '注射器',
      '针头',
      '棉签',
      '棉球',
      '棉卷',
      '纱布',
      '胸巾',
    ],
    '牙科材料': [
      '树脂',
      '粘接',
      '印模',
      '水门汀',
      '玻璃离子',
      '酸蚀',
      '石膏',
      '藻酸',
      '充填',
      '垫底',
      '暂封',
      '氢氧化钙',
      '光固化',
      '硅橡胶',
    ],
    '牙科器械': ['车针', '手机', '镊子', '探针', '口镜', '钳', '挺', '刮治器', '牙周探针'],
    '办公用品': ['打印纸', '复印纸', '笔', '文件', '订书', '墨盒', '硒鼓', '便签'],
    '药品': ['胶囊', '片剂', '药', '霉素', '西林', '布洛芬', '甲硝唑', '注射液'],
  };
  for (final entry in rules.entries) {
    if (entry.value.any(name.contains)) return entry.key;
  }
  return '其他';
}

double _bigramSimilarity(String a, String b) {
  Set<String> grams(String s) => {
    for (var i = 0; i + 1 < s.length; i++) s.substring(i, i + 2),
  };
  final ga = grams(a), gb = grams(b);
  if (ga.isEmpty || gb.isEmpty) return 0;
  final common = ga.intersection(gb).length;
  return 2 * common / (ga.length + gb.length);
}

/// 材料名称比对：规范化后完全一致才自动关联；相近的列出来让用户选（关联或新增），
/// 完全没有相近的才新增。不在模糊情况下替用户决定。
MaterialDecision decideMaterial({
  required String rawName,
  String? specification,
  String? unit,
  required List<MaterialCandidate> candidates,
  String? suggestedType,
}) {
  final name = normalizeMaterialName(rawName);
  final unitText = blankToNull(unit);
  final type =
      materialTypes.contains(suggestedType)
          ? suggestedType!
          : guessMaterialType(name);
  final exact = [
    for (final c in candidates)
      if (normalizeMaterialName(c.name) == name) c,
  ];
  if (exact.length == 1) {
    return MaterialDecision(
      kind: MaterialLink.linked,
      normalizedName: name,
      candidate: exact.single,
      type: type,
      reason: '名称与材料库一致',
    );
  }
  if (exact.length > 1) {
    final sameUnit = [
      for (final c in exact)
        if (unitText != null && c.unit == unitText) c,
    ];
    if (sameUnit.length == 1) {
      return MaterialDecision(
        kind: MaterialLink.linked,
        normalizedName: name,
        candidate: sameUnit.single,
        type: type,
        reason: '名称和单位与材料库一致',
      );
    }
    return MaterialDecision(
      kind: MaterialLink.ambiguous,
      normalizedName: name,
      candidates: exact,
      type: type,
      reason: '材料库有多条同名材料',
    );
  }
  final scored = <(MaterialCandidate, double)>[];
  for (final c in candidates) {
    final other = normalizeMaterialName(c.name);
    if (other.isEmpty || name.isEmpty) continue;
    var score = _bigramSimilarity(name, other);
    final shorter = name.length < other.length ? name : other;
    final longer = name.length < other.length ? other : name;
    if (shorter.length >= 2 && longer.contains(shorter)) score += 0.5;
    if (_sameTokens(name, other)) score += 1;
    if (score >= 0.5) scored.add((c, score));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  if (scored.isNotEmpty) {
    return MaterialDecision(
      kind: MaterialLink.recommend,
      normalizedName: name,
      candidates: [for (final s in scored.take(5)) s.$1],
      type: type,
      reason: '材料库有名称相近的材料',
    );
  }
  return MaterialDecision(
    kind: MaterialLink.create,
    normalizedName: name,
    type: type,
    reason: '材料库没有匹配项',
  );
}

bool _sameTokens(String left, String right) {
  if (left.isEmpty || right.isEmpty) return false;
  final a = left.split('');
  final b = right.split('');
  a.sort();
  b.sort();
  return a.join() == b.join();
}

Map<String, Object?> _candidateJson(MaterialCandidate c) => {
  'id': c.id,
  'name': c.name,
  'type': c.type,
  'unit': c.unit,
  'specification': c.specification,
};

/// 采购明细这一行有内容（任一采购列有字，或有划线待确认）。
bool _hasPurchaseContent(PaperRow row) =>
    row.strikeUncertain ||
    [
      row.materialName,
      row.quantityText,
      row.unit,
      row.unitPriceText,
    ].any((v) => blankToNull(v) != null);

/// 一张采购单（可能由几张图合成）的全部图片。
List<String> purchaseSheetImages(DraftItem head) {
  final ids = head.fields['imageIds'];
  if (ids is List && ids.isNotEmpty) return [for (final i in ids) '$i'];
  final one = head.fields['imageId'];
  return one == null ? const [] : ['$one'];
}

/// 供应商比较用：去掉空白和标点，不区分大小写。
String normalizeSupplier(String value) =>
    value
        .replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '')
        .toLowerCase();

class _PurchasePage {
  _PurchasePage(this.imageId, this.sheet, this.rows);
  final String imageId;
  final PurchaseSheet? sheet;
  final List<PaperRow> rows;
  DateTime? date;
  String? supplier;
  String? dateRaw;
  bool dateMissing = false;
  bool supplierMissing = false;
}

/// 生成采购草稿。[rows] 已去掉整行划掉的行（见 dropVoidedRows），按图片、行号排好。
/// 同一采购日期、同一供应商（去空白标点后相同）的几张单合成一张采购单；
/// 某张没写供应商但日期和别的单相同时，问用户是否并入，不自动合并。
/// [frozen] 是已录入的采购单（图片组），保持原样，不再并入新页。
EntryDraft buildPurchaseDraft({
  required List<PaperRow> rows,
  required List<String> imageIds,
  List<PurchaseSheet> sheets = const [],
  String? headerDate,
  String? supplier,
  Map<String, String> choices = const {},
  required List<MaterialCandidate> materials,
  List<List<String>> frozen = const [],
}) {
  final order = [...imageIds];
  for (final row in rows) {
    if (!order.contains(row.imageId)) order.add(row.imageId);
  }
  for (final sheet in sheets) {
    if (!order.contains(sheet.imageId)) order.add(sheet.imageId);
  }
  final pages = <_PurchasePage>[];
  for (final imageId in order) {
    final pageRows = [
      for (final row in rows)
        if (row.imageId == imageId && _hasPurchaseContent(row)) row,
    ]..sort((a, b) => a.rowIndex.compareTo(b.rowIndex));
    var sheet = sheets.where((s) => s.imageId == imageId).firstOrNull;
    // 旧会话或单张图只给了顶层单头。
    if (sheet == null && order.length == 1) {
      sheet = PurchaseSheet(
        imageId: imageId,
        purchaseDate: headerDate,
        supplier: supplier,
      );
    }
    if (sheet == null && pageRows.isEmpty) continue;
    final page = _PurchasePage(imageId, sheet, pageRows);
    final dateChoice = choices[purchaseChoiceKey('date', imageId)];
    final supplierChoice = choices[purchaseChoiceKey('supplier', imageId)];
    page.dateRaw = dateChoice ?? sheet?.purchaseDate;
    page.date = parseDateOnly(page.dateRaw);
    page.supplier = blankToNull(supplierChoice ?? sheet?.supplier);
    page.dateMissing =
        page.date == null ||
        (dateChoice == null &&
            (sheet?.uncertainFields.contains('purchaseDate') ?? false));
    page.supplierMissing =
        page.supplier == null ||
        (supplierChoice == null &&
            (sheet?.uncertainFields.contains('supplier') ?? false));
    pages.add(page);
  }

  // 分组：已录入的保持原组；单头完整的按（日期, 供应商）合并；其余各自一组。
  final groups = <List<_PurchasePage>>[];
  final placed = <String>{};
  for (final set in frozen) {
    final members = [
      for (final p in pages)
        if (set.contains(p.imageId)) p,
    ];
    if (members.isEmpty) continue;
    groups.add(members);
    placed.addAll(members.map((p) => p.imageId));
  }
  final frozenGroups = groups.length;
  final byHeader = <String, List<_PurchasePage>>{};
  String headerKey(_PurchasePage p) =>
      '${_dateText(p.date!)}|${normalizeSupplier(p.supplier!)}';
  for (final page in pages) {
    if (placed.contains(page.imageId)) continue;
    if (page.dateMissing || page.supplierMissing) continue;
    final key = headerKey(page);
    final group = byHeader[key];
    if (group == null) {
      final created = [page];
      byHeader[key] = created;
      groups.add(created);
    } else {
      group.add(page);
    }
    placed.add(page.imageId);
  }
  // 没写供应商、但日期与某张完整单相同的页：问是否并入。
  final mergeOptions = <String, List<_PurchasePage>>{};
  for (final page in pages) {
    if (placed.contains(page.imageId)) continue;
    if (!page.dateMissing && page.supplier == null) {
      final candidates = [
        for (final group in groups.skip(frozenGroups))
          if (!group.first.dateMissing &&
              !group.first.supplierMissing &&
              _dateText(group.first.date!) == _dateText(page.date!))
            group,
      ];
      final choice = choices[purchaseChoiceKey('merge', page.imageId)];
      final target =
          choice == null || choice == 'separate'
              ? null
              : candidates
                  .where((g) => g.any((p) => p.imageId == choice))
                  .firstOrNull;
      if (target != null) {
        page.supplier = target.first.supplier;
        page.supplierMissing = false;
        target.add(page);
        placed.add(page.imageId);
        continue;
      }
      if (candidates.isNotEmpty && choice != 'separate') {
        mergeOptions[page.imageId] = [for (final g in candidates) g.first];
      }
    }
    groups.add([page]);
    placed.add(page.imageId);
  }
  int firstIndex(List<_PurchasePage> g) =>
      g.map((p) => order.indexOf(p.imageId)).reduce((a, b) => a < b ? a : b);
  groups.sort((a, b) => firstIndex(a).compareTo(firstIndex(b)));
  for (final g in groups) {
    g.sort(
      (a, b) => order.indexOf(a.imageId).compareTo(order.indexOf(b.imageId)),
    );
  }
  final labelOf = <String, String>{
    for (var i = 0; i < groups.length; i++)
      for (final p in groups[i]) p.imageId: '采购单 ${i + 1}',
  };

  final items = <DraftItem>[];
  var lineNo = 0;
  var materialNo = 0;
  for (var g = 0; g < groups.length; g++) {
    final group = groups[g];
    final head = group.first;
    final pageIds = [for (final p in group) p.imageId];
    final groupKey = 'sheet:${pageIds.join('+')}';
    final lines = <DraftItem>[];
    final sheetMaterials = <DraftItem>[];
    final materialKeys = <String, DraftItem>{};
    for (final (pageIndex, page) in group.indexed) {
      for (final row in page.rows) {
        lineNo += 1;
        final ref = paperRowRef(row);
        final skipped = choices[purchaseChoiceKey('skip', ref)] == 'true';
        String? pick(String field, String? paper) {
          final chosen = choices[purchaseChoiceKey(field, ref)];
          return chosen != null ? blankToNull(chosen) : blankToNull(paper);
        }

        bool confirmed(String field) =>
            choices.containsKey(purchaseChoiceKey(field, ref));
        bool uncertain(String field) =>
            !confirmed(field) &&
            row.uncertainFields.contains(_paperFieldOf[field]);
        final name = pick('name', row.materialName);
        final quantityText = pick('quantity', row.quantityText);
        final unit = pick('unit', row.unit);
        final priceText = pick('unitPrice', row.unitPriceText);
        final quantity = parsePurchaseQuantity(quantityText);
        final price = parseMoney(priceText);
        final lineMissing = [
          if (name == null || uncertain('name')) 'name',
          if (quantity == null || uncertain('quantity')) 'quantity',
          if (unit == null || uncertain('unit')) 'unit',
          if ((priceText != null && price == null) || uncertain('unitPrice'))
            'unitPrice',
        ];
        DraftItem? material;
        if (name != null && !lineMissing.contains('name')) {
          final choice = choices[purchaseChoiceKey('material', ref)];
          final key =
              '${normalizeMaterialName(name)}|${unit ?? ''}|${choice ?? ''}';
          material = materialKeys[key];
          if (material == null) {
            materialNo += 1;
            material = _materialItem(
              number: materialNo,
              row: row,
              name: name,
              unit: unit,
              choice: choice,
              typeChoice: choices[purchaseChoiceKey('type', ref)],
              groupKey: groupKey,
              materials: materials,
            );
            materialKeys[key] = material;
            sheetMaterials.add(material);
          }
          (material.fields['rowRefs'] as List<String>).add(ref);
        }
        final strikes = _strikeFields([row]);
        lines.add(
          DraftItem(
            id: 'purchase-$lineNo',
            label: '采购 $lineNo',
            kind: 'purchase',
            action:
                lineMissing.isEmpty && strikes.isEmpty
                    ? DraftAction.create
                    : DraftAction.incomplete,
            source: '${row.imageId} 第 ${row.rowIndex} 行',
            groupKey: groupKey,
            linkId: material?.label,
            fields: {
              'rowRef': ref,
              'row': row.rowIndex,
              if (group.length > 1) 'page': pageIndex + 1,
              'name': name,
              'quantity': quantity,
              'quantityText': quantityText,
              'unit': unit,
              'unitPrice': price,
              'unitPriceText': priceText,
              'totalPrice':
                  quantity == null || price == null ? null : quantity * price,
              'materialLabel': material?.label,
              'missing': lineMissing,
              if (strikes.isNotEmpty) 'strikeRows': strikes,
            },
            blockReason:
                skipped
                    ? purchaseLineSkippedReason
                    : strikes.isNotEmpty
                    ? '有划线待确认'
                    : lineMissing.isEmpty
                    ? null
                    : '待补${lineMissing.map(purchaseFieldLabel).join('、')}',
          )..skipped = skipped,
        );
      }
    }
    for (final material in sheetMaterials) {
      final refs = material.fields['rowRefs'];
      if (refs is List &&
          refs.isNotEmpty &&
          refs.every(
            (ref) =>
                choices[purchaseChoiceKey('skip', ref.toString())] == 'true',
          )) {
        material.skipped = true;
        material.blockReason = purchaseLineSkippedReason;
      }
    }
    final activeLines = lines.where((line) => !line.skipped).toList();
    final allSkipped = lines.isNotEmpty && activeLines.isEmpty;
    final options = mergeOptions[head.imageId];
    final missing = [
      if (head.dateMissing) 'date',
      if (options != null) 'merge' else if (head.supplierMissing) 'supplier',
      if (activeLines.isEmpty) 'lines',
    ];
    final refs = [for (final line in lines) line.source];
    items.add(
      DraftItem(
        id: 'sheet-${g + 1}',
        label: '采购单 ${g + 1}',
        kind: 'purchaseSheet',
        action:
            allSkipped
                ? DraftAction.skip
                : missing.isEmpty
                ? DraftAction.create
                : DraftAction.incomplete,
        source: refs.isEmpty ? '${head.imageId} 第 0 行' : refs.join('、'),
        groupKey: groupKey,
        fields: {
          'imageId': head.imageId,
          'imageIds': pageIds,
          'pages': group.length,
          'date': head.date == null ? null : _dateText(head.date!),
          'dateRaw': head.dateRaw,
          'supplier': head.supplier,
          'notes': head.date == null ? null : purchaseRemark(head.date!),
          'missing': missing,
          'lineCount': activeLines.length,
          if (options != null)
            'mergeOptions': [
              for (final p in options)
                {
                  'imageId': p.imageId,
                  'label': labelOf[p.imageId],
                  'supplier': p.supplier,
                },
            ],
        },
        blockReason:
            allSkipped
                ? purchaseAllLinesSkippedReason
                : missing.isEmpty
                ? null
                : missing.contains('lines')
                ? '这张采购单没有识别到明细'
                : missing.contains('merge')
                ? '没写供应商：待确认是否与同日期的采购单合并'
                : '待补${missing.map(purchaseFieldLabel).join('、')}',
      )..skipped = allSkipped,
    );
    items.addAll(lines);
    items.addAll(sheetMaterials);
  }
  final dates = {
    for (final item in items)
      if (item.kind == 'purchaseSheet' && item.fields['date'] != null)
        item.fields['date'] as String,
  };
  return EntryDraft(
    version: 1,
    mode: AiSessionMode.purchase,
    scopes: const {},
    items: items,
    rangeLabel:
        dates.isEmpty
            ? '采购日期待补充'
            : dates.length == 1
            ? dates.single
            : '${groups.length} 张采购单',
  );
}

DraftItem _materialItem({
  required int number,
  required PaperRow row,
  required String name,
  required String? unit,
  required String? choice,
  required String? typeChoice,
  required String groupKey,
  required List<MaterialCandidate> materials,
}) {
  final decision = decideMaterial(
    rawName: name,
    unit: unit,
    candidates: materials,
    suggestedType: row.materialType,
  );
  final type = materialTypes.contains(typeChoice) ? typeChoice! : decision.type;
  final typeSource =
      materialTypes.contains(typeChoice)
          ? '你选择的'
          : materialTypes.contains(row.materialType)
          ? '助手建议'
          : '按名称推断';
  MaterialCandidate? linked;
  var create = false;
  if (choice != null && choice.startsWith('link:')) {
    final id = int.tryParse(choice.substring(5));
    linked = materials.where((m) => m.id == id).firstOrNull;
  } else if (choice == 'create') {
    create = true;
  }
  if (linked == null && !create) {
    if (decision.kind == MaterialLink.linked) {
      linked = decision.candidate;
    } else if (decision.kind == MaterialLink.create) {
      create = true;
    }
  }
  final pending = linked == null && !create;
  final shownCandidates =
      decision.candidates.isNotEmpty
          ? decision.candidates
          : [if (decision.candidate != null) decision.candidate!];
  return DraftItem(
    id: 'material-$number',
    label: '材料 $number',
    kind: 'material',
    action:
        pending
            ? DraftAction.choose
            : create
            ? DraftAction.create
            : DraftAction.exists,
    source: '${row.imageId} 第 ${row.rowIndex} 行',
    groupKey: groupKey,
    fields: {
      'rawName': name,
      'name': linked?.name ?? name,
      'unit': create ? unit : linked?.unit ?? unit,
      'type': create || pending ? type : linked?.type,
      'typeSource': typeSource,
      'materialId': linked?.id,
      'match':
          choice != null
              ? 'chosen'
              : switch (decision.kind) {
                MaterialLink.linked => 'exact',
                MaterialLink.create => 'none',
                _ => 'similar',
              },
      'reason':
          choice == 'create'
              ? '你选择了新增材料'
              : choice != null && linked != null
              ? '你选择了关联已有材料'
              : decision.reason,
      'candidates': [for (final c in shownCandidates) _candidateJson(c)],
      'rowRefs': <String>[],
    },
    blockReason: pending ? '待选择：关联已有材料或新增' : null,
  );
}

/// 采购单（或其条目）的单头条目。
DraftItem? purchaseSheetOf(EntryDraft draft, DraftItem item) {
  final group = item.groupKey;
  if (group == null) return null;
  for (final other in draft.items) {
    if (other.kind == 'purchaseSheet' && other.groupKey == group) return other;
  }
  return null;
}

/// 采购相关的待处理项（确认页逐项处理，未处理完不能录入）。
List<String> _purchaseChecks(DraftItem item) {
  final missing = item.fields['missing'];
  if (missing is! List) return const [];
  switch (item.kind) {
    case 'purchaseSheet':
      return [
        for (final f in missing)
          if (f == 'date' || f == 'supplier' || f == 'merge') 'sheetFix:$f',
      ];
    case 'purchase':
      return [for (final f in missing) 'lineFix:$f'];
  }
  return const [];
}

String _purchaseCheckMessage(DraftItem item, String check) {
  if (check == 'sheetFix:merge') {
    final options = item.fields['mergeOptions'];
    final names = [
      for (final o in options is List ? options : const [])
        if (o is Map) '${o['label']}（${o['supplier']}）',
    ];
    return '这张没写供应商，采购日期与${names.join('、')}相同：是否是同一张采购单？';
  }
  if (check.startsWith('sheetFix:')) {
    final field = check.substring('sheetFix:'.length);
    final raw = item.fields[field == 'date' ? 'dateRaw' : 'supplier'];
    final seen = blankToNull(raw?.toString());
    return seen == null
        ? '${purchaseFieldLabel(field)}没写或看不清：请补充'
        : '${purchaseFieldLabel(field)}看不清（识别为“$seen”）：请确认或修改';
  }
  final field = check.substring('lineFix:'.length);
  final row = item.fields['row'] ?? '?';
  final value = switch (field) {
    'quantity' => item.fields['quantityText'],
    'unitPrice' => item.fields['unitPriceText'],
    _ => item.fields[field],
  };
  final seen = blankToNull(value?.toString());
  if (field == 'quantity' && seen != null) {
    return '第$row行数量“$seen”不是正整数或看不清：请确认';
  }
  if (field == 'unitPrice') {
    return '第$row行单价“${seen ?? ''}”看不清：请修改，或确认留空';
  }
  return seen == null
      ? '第$row行没写${purchaseFieldLabel(field)}：请补充'
      : '第$row行${purchaseFieldLabel(field)}看不清（识别为“$seen”）：请确认或修改';
}

/// 聊天里的固定句式（“采购 2 数量 5”“采购 2 单位 盒”“采购 2 单价 留空”
/// “材料 1 分类 牙科耗材”“采购单 1 供应商 某某”“采购单 1 日期 2026-10-20”）
/// 转成用户选择。返回 null 表示不是这类句式；返回 (说明, {}) 表示句式对但值无效。
(String, Map<String, String>)? purchaseChatChoice(
  EntryDraft draft,
  String text,
) {
  final merge = RegExp(
    r'^采购单\s*(\d+)\s*(?:(?:并入|合并到|合到|和)\s*采购单\s*(\d+)\s*(?:合并)?|(单独|分开|不合并))',
  ).firstMatch(text.trim());
  if (merge != null) {
    final head = draft.byLabel('采购单 ${merge.group(1)}');
    if (head == null || head.kind != 'purchaseSheet') return null;
    final image = head.fields['imageId']?.toString() ?? '';
    if (merge.group(3) != null) {
      return (
        '好的，${head.label}单独录入，请再补上它的供应商。',
        {purchaseChoiceKey('merge', image): 'separate'},
      );
    }
    final options = head.fields['mergeOptions'];
    final target =
        [
          for (final o in options is List ? options : const [])
            if (o is Map && o['label'] == '采购单 ${merge.group(2)}') o,
        ].firstOrNull;
    if (target == null) {
      return ('${head.label}只能并入同日期且有供应商的采购单。', <String, String>{});
    }
    return (
      '已把${head.label}并入${target['label']}（${target['supplier']}）。',
      {purchaseChoiceKey('merge', image): '${target['imageId']}'},
    );
  }
  final sheet = RegExp(
    r'采购单\s*(\d+)\s*(供应商|日期)\s*(?:改为|改成|是|为|:|：)?\s*(.+)$',
  ).firstMatch(text.trim());
  if (sheet != null) {
    final head = draft.byLabel('采购单 ${sheet.group(1)}');
    if (head == null || head.kind != 'purchaseSheet') return null;
    final images = purchaseSheetImages(head);
    final value = sheet.group(3)!.trim();
    if (sheet.group(2) == '日期') {
      final date = parseDateOnly(value);
      if (date == null) return ('日期没看懂，请写成 2026-10-20 这样的格式。', {});
      return (
        '已把${head.label}的采购日期改为 ${_dateText(date)}。',
        {
          for (final image in images)
            purchaseChoiceKey('date', image): _dateText(date),
        },
      );
    }
    return (
      '已把${head.label}的供应商改为 $value。',
      {for (final image in images) purchaseChoiceKey('supplier', image): value},
    );
  }
  final line = RegExp(
    r'采购\s*(\d+)\s*(数量|单位|单价|名称|材料名称)\s*(?:改为|改成|是|为|:|：)?\s*(.+)$',
  ).firstMatch(text.trim());
  if (line != null) {
    final item = draft.byLabel('采购 ${line.group(1)}');
    if (item == null || item.kind != 'purchase') return null;
    final ref = item.fields['rowRef']?.toString() ?? '';
    final field = switch (line.group(2)) {
      '数量' => 'quantity',
      '单位' => 'unit',
      '单价' => 'unitPrice',
      _ => 'name',
    };
    var value = line.group(3)!.trim();
    if (field == 'unitPrice' && RegExp(r'^(留空|空|不填|没有|无)$').hasMatch(value)) {
      value = '';
    }
    if (field == 'quantity' && parsePurchaseQuantity(value) == null) {
      return ('数量要写正整数。', {});
    }
    if (field == 'unitPrice' && value.isNotEmpty && parseMoney(value) == null) {
      return ('单价要写数字，或说“留空”。', {});
    }
    return (
      '已把${item.label}的${purchaseFieldLabel(field)}改为${value.isEmpty ? '留空' : ' $value'}。',
      {purchaseChoiceKey(field, ref): value},
    );
  }
  final type = RegExp(
    r'材料\s*(\d+)\s*分类\s*(?:改为|改成|是|为|:|：)?\s*(.+)$',
  ).firstMatch(text.trim());
  if (type != null) {
    final item = draft.byLabel('材料 ${type.group(1)}');
    if (item == null || item.kind != 'material') return null;
    final value = type.group(2)!.trim();
    if (!materialTypes.contains(value)) {
      return ('分类必须是现有分类：${materialTypes.join('、')}。', {});
    }
    final refs = item.fields['rowRefs'];
    return (
      '已把${item.label}的分类改为 $value。',
      {
        for (final ref in refs is List ? refs : const [])
          purchaseChoiceKey('type', '$ref'): value,
      },
    );
  }
  return null;
}

/// 合并新识别的单头：已录入的采购单（和限定修订以外的采购单）保持原样。
List<PurchaseSheet> mergePurchaseSheets({
  required List<PurchaseSheet> previous,
  required List<PurchaseSheet> next,
  required List<String> imageIds,
  String? fallbackDate,
  String? fallbackSupplier,
  Set<String> keep = const {},
  bool revising = false,
}) {
  final out = <PurchaseSheet>[];
  for (final image in imageIds) {
    final old = previous.where((s) => s.imageId == image).firstOrNull;
    final fresh = next.where((s) => s.imageId == image).firstOrNull;
    if (keep.contains(image) && old != null) {
      out.add(old);
    } else if (fresh != null) {
      out.add(fresh);
    } else if (imageIds.length == 1 &&
        (fallbackDate != null || fallbackSupplier != null)) {
      out.add(
        PurchaseSheet(
          imageId: image,
          purchaseDate: fallbackDate,
          supplier: fallbackSupplier,
        ),
      );
    } else if (revising && old != null) {
      out.add(old);
    }
  }
  return out;
}
