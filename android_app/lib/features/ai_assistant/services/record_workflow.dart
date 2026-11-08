import '../ai_rules.dart';

/// 逐条录入：一张就诊表里的每位患者（含其收费、预约、十字）是一条“记录”。
/// 记录用“姓名 + 来源行”标识，与“患者 N”编号无关，修订改变行数也能对上。

/// 已录入记录的回执，随会话保存。
class SubmittedRecord {
  const SubmittedRecord({
    required this.key,
    required this.name,
    required this.refs,
    required this.lines,
    required this.at,
    this.charges = 0,
    this.appointments = 0,
  });

  final String key;
  final String name;
  final List<String> refs;
  final List<String> lines;
  final DateTime at;
  final int charges;
  final int appointments;

  Map<String, Object?> toJson() => {
    'key': key,
    'name': name,
    'refs': refs,
    'lines': lines,
    'at': at.toIso8601String(),
    'charges': charges,
    'appointments': appointments,
  };

  static SubmittedRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    if (key is! String) return null;
    List<String> strings(Object? value) => [
      for (final v in value is List ? value : const [])
        if (v is String) v,
    ];
    return SubmittedRecord(
      key: key,
      name: raw['name']?.toString() ?? '',
      refs: strings(raw['refs']),
      lines: strings(raw['lines']),
      at: DateTime.tryParse(raw['at']?.toString() ?? '') ?? DateTime(0),
      charges: raw['charges'] is int ? raw['charges'] as int : 0,
      appointments: raw['appointments'] is int ? raw['appointments'] as int : 0,
    );
  }
}

/// 已录入标记：blockReason 用这个值，界面和提交计划据此排除。
const recordSubmittedReason = '已录入';

/// 记录的首条：患者（就诊表）或采购单单头（采购单）。
bool isRecordHead(DraftItem item) =>
    item.kind == 'patient' || item.kind == 'purchaseSheet';

/// 记录（患者分组／一张采购单）的稳定标识。
String recordKeyOf(DraftItem head) =>
    head.kind == 'purchaseSheet'
        ? 'purchase|${_sheetImages(head) ?? head.groupKey ?? head.id}'
        : patientIdentityKey(
          head.fields['name']?.toString(),
          sourceRowRefs(head.source),
        );

/// 记录的显示名：患者姓名，或“采购单 日期”。
String recordNameOf(DraftItem head) {
  if (head.kind == 'purchaseSheet') {
    final date = head.fields['date']?.toString();
    return date == null ? '采购单' : '采购单 $date';
  }
  return head.fields['name']?.toString() ?? head.label;
}

/// 某条记录的全部条目（患者 + 收费 + 预约 + 十字）。
List<DraftItem> recordItems(EntryDraft draft, String groupKey) => [
  for (final item in draft.items)
    if ((item.groupKey ?? item.id) == groupKey) item,
];

/// 这条草稿记录对应的已录入回执：标识完全相同，或同名且来源行有交集。
SubmittedRecord? submittedFor(
  Map<String, SubmittedRecord> submitted,
  DraftItem head,
) {
  final key = recordKeyOf(head);
  final exact = submitted[key];
  if (exact != null) return exact;
  if (head.kind != 'patient') return null;
  final name = head.fields['name']?.toString().trim() ?? '';
  final refs = sourceRowRefs(head.source).toSet();
  for (final record in submitted.values) {
    if (record.name.trim() == name && record.refs.any(refs.contains)) {
      return record;
    }
  }
  return null;
}

bool isSubmittedItem(DraftItem item) =>
    item.skipped && item.blockReason == recordSubmittedReason;

/// 把已录入的记录在新版草稿里标成跳过，之后的修订、全部录入都不会再提交它们。
void lockSubmittedRecords(
  EntryDraft draft,
  Map<String, SubmittedRecord> submitted,
) {
  if (submitted.isEmpty) return;
  for (final head in draft.items.where(isRecordHead).toList()) {
    if (submittedFor(submitted, head) == null) continue;
    for (final item in recordItems(draft, head.groupKey ?? head.id)) {
      if (item.skipped && item.blockReason == purchaseLineSkippedReason) {
        continue;
      }
      item.skipped = true;
      item.action = DraftAction.skip;
      item.blockReason = recordSubmittedReason;
    }
  }
}

/// 已录入记录的来源行（imageId#rowIndex）。
Set<String> submittedRowRefs(Map<String, SubmittedRecord> submitted) => {
  for (final record in submitted.values) ...record.refs,
};

String paperRowRef(PaperRow row) => '${row.imageId}#${row.rowIndex}';

/// 修订后的识别行：已录入记录的行保持原样；限定只改某条记录时，
/// 其他行也保持原样（模型改了也不采纳），只接受 [onlyRefs] 里的行。
List<PaperRow> protectRevisedRows({
  required List<PaperRow> previous,
  required List<PaperRow> next,
  required Set<String> locked,
  Set<String>? onlyRefs,
}) {
  final before = {for (final row in previous) paperRowRef(row): row};
  final result = <PaperRow>[];
  final seen = <String>{};
  for (final row in next) {
    final ref = paperRowRef(row);
    seen.add(ref);
    final old = before[ref];
    final frozen =
        locked.contains(ref) || (onlyRefs != null && !onlyRefs.contains(ref));
    if (frozen) {
      if (old != null) result.add(old);
      continue;
    }
    result.add(row);
  }
  // 被冻结却在新结果里消失的行补回来，保证其他记录不丢。
  for (final row in previous) {
    final ref = paperRowRef(row);
    if (seen.contains(ref)) continue;
    if (locked.contains(ref) || (onlyRefs != null && !onlyRefs.contains(ref))) {
      result.add(row);
    }
  }
  return result;
}

/// 只含一条记录的草稿视图：条目是同一批对象，提交时写回的操作号会保留。
EntryDraft recordDraft(EntryDraft draft, String groupKey) => EntryDraft(
  version: draft.version,
  mode: draft.mode,
  scopes: draft.scopes,
  items: recordItems(draft, groupKey),
  displayed: draft.displayed,
  rangeLabel: draft.rangeLabel,
);

/// 记录还有没处理的问题（待选择、待补充、提示项）时不能单独录入。
bool recordHasIssues(List<DraftItem> items) {
  for (final item in items) {
    if (item.skipped) continue;
    if (item.blocksSubmit) return true;
    if (pendingChecks(item).isNotEmpty) return true;
  }
  return false;
}

/// 记录里每一项都必须是这些状态之一，才算“已录入”。
const recordWrittenStates = {'已关联', '主库已确认', '本地已保存／待同步'};

const _failedStates = {
  '写入失败',
  '没有写入权限',
  '版本已变化，请重新核对',
  '结果待核实',
  '需要重新选择患者',
  '因依赖而未执行',
  '未提交',
};

/// 按提交回执判断每条记录是否录入成功，成功的生成 [SubmittedRecord]。
/// [results] 是 “标签：状态。说明” 形式的回执行。
List<SubmittedRecord> recordsFromResults({
  required EntryDraft draft,
  required Iterable<DraftItem> submittedItems,
  required List<String> results,
  required DateTime at,
}) {
  final byLabel = <String, List<String>>{};
  final states = <String, List<String>>{};
  for (final line in results) {
    final colon = line.indexOf('：');
    if (colon <= 0) continue;
    final rest = line.substring(colon + 1);
    final stop = rest.indexOf('。');
    final state = stop < 0 ? rest : rest.substring(0, stop);
    for (final label in line.substring(0, colon).split('、')) {
      byLabel.putIfAbsent(label, () => []).add(line);
      states.putIfAbsent(label, () => []).add(state);
    }
  }
  final groups = <String>{
    for (final item in submittedItems) item.groupKey ?? item.id,
  };
  final records = <SubmittedRecord>[];
  for (final group in groups) {
    final items = recordItems(draft, group);
    final head = items.where(isRecordHead).firstOrNull;
    if (head == null) continue;
    final active = [
      for (final item in items)
        if (!item.skipped && item.action != DraftAction.skip) item,
    ];
    if (active.isEmpty) continue;
    var ok = true;
    final lines = <String>[];
    for (final item in active) {
      final mine = states[item.label];
      // 只认确实写入（并回查通过）的状态；未知状态一律不算录入成功。
      if (mine == null ||
          mine.isEmpty ||
          mine.any(_failedStates.contains) ||
          !mine.every(recordWrittenStates.contains)) {
        ok = false;
      }
      for (final line in byLabel[item.label] ?? const <String>[]) {
        if (!lines.contains(line)) lines.add(line);
      }
    }
    if (!ok) continue;
    records.add(
      SubmittedRecord(
        key: recordKeyOf(head),
        name: recordNameOf(head),
        refs: sourceRowRefs(head.source),
        lines: lines,
        at: at,
        charges:
            active
                .where((i) => i.kind == 'charge' || i.kind == 'purchase')
                .length,
        appointments: active.where((i) => i.kind == 'appointment').length,
      ),
    );
  }
  return records;
}

/// 卡片是否折叠：已录入默认折叠（展开过的除外）；未录入默认展开（手动折叠的除外）。
bool recordCollapsed({
  required String key,
  required bool submitted,
  required Set<String> expanded,
  required Set<String> collapsed,
}) => submitted ? !expanded.contains(key) : collapsed.contains(key);

/// 切换折叠，返回新的（expanded, collapsed）。
(Set<String>, Set<String>) toggleRecordCollapse({
  required String key,
  required bool submitted,
  required Set<String> expanded,
  required Set<String> collapsed,
}) {
  final nowCollapsed = recordCollapsed(
    key: key,
    submitted: submitted,
    expanded: expanded,
    collapsed: collapsed,
  );
  final nextExpanded = {...expanded};
  final nextCollapsed = {...collapsed};
  if (nowCollapsed) {
    nextCollapsed.remove(key);
    if (submitted) nextExpanded.add(key);
  } else {
    nextExpanded.remove(key);
    if (!submitted) nextCollapsed.add(key);
  }
  return (nextExpanded, nextCollapsed);
}

/// 一次录入的结果：每条记录成功或失败（含原因）。
class RecordSubmitOutcome {
  const RecordSubmitOutcome({required this.succeeded, required this.failed});

  /// recordKey → 显示名（“患者3 测试”）。
  final Map<String, String> succeeded;

  /// recordKey → (显示名, 失败原因)。
  final Map<String, (String, String)> failed;

  int get total => succeeded.length + failed.length;
}

/// 按回执行汇总每条记录的结果；失败原因取该记录第一条非成功回执。
RecordSubmitOutcome recordOutcome({
  required EntryDraft draft,
  required Iterable<DraftItem> submittedItems,
  required List<String> results,
  required Set<String> succeededKeys,
  required Map<String, int> order,
}) {
  final succeeded = <String, String>{};
  final failed = <String, (String, String)>{};
  final groups = <String>{
    for (final item in submittedItems) item.groupKey ?? item.id,
  };
  for (final group in groups) {
    final items = recordItems(draft, group);
    final head = items.where(isRecordHead).firstOrNull;
    if (head == null) continue;
    final key = recordKeyOf(head);
    final n = order[key];
    final name = recordNameOf(head);
    final display =
        n == null
            ? name
            : head.kind == 'purchaseSheet'
            ? '采购单$n${name.replaceFirst('采购单', '')}'
            : '患者$n $name';
    if (succeededKeys.contains(key)) {
      succeeded[key] = display;
      continue;
    }
    final labels = {for (final i in items) i.label};
    String? reason;
    for (final line in results) {
      final colon = line.indexOf('：');
      if (colon <= 0) continue;
      if (!line.substring(0, colon).split('、').any(labels.contains)) continue;
      final rest = line.substring(colon + 1);
      final stop = rest.indexOf('。');
      final state = stop < 0 ? rest : rest.substring(0, stop);
      if (recordWrittenStates.contains(state)) continue;
      final detail = stop < 0 ? '' : rest.substring(stop + 1);
      reason = detail.isEmpty ? state : '$state（$detail）';
      break;
    }
    failed[key] = (display, reason ?? '回查没有确认全部写入');
  }
  return RecordSubmitOutcome(succeeded: succeeded, failed: failed);
}

/// 患者在纸上的顺序编号（1 起）：按图片顺序、再按首次出现的行号排序。
/// 只看来源行，录入、折叠、修订都不影响编号。
Map<String, int> paperOrder(EntryDraft draft, List<String> imageIds) {
  (int, int) pos(DraftItem head) {
    var best = (1 << 30, 1 << 30);
    for (final ref in sourceRowRefs(head.source)) {
      final hash = ref.lastIndexOf('#');
      if (hash <= 0) continue;
      final image = imageIds.indexOf(ref.substring(0, hash));
      final row = int.tryParse(ref.substring(hash + 1)) ?? (1 << 29);
      final p = (image < 0 ? 1 << 29 : image, row);
      if (p.$1 < best.$1 || (p.$1 == best.$1 && p.$2 < best.$2)) best = p;
    }
    return best;
  }

  final heads = [
    for (final i in draft.items)
      if (isRecordHead(i)) i,
  ];
  final indexed = [for (var i = 0; i < heads.length; i++) (i, heads[i])];
  indexed.sort((a, b) {
    final pa = pos(a.$2), pb = pos(b.$2);
    if (pa.$1 != pb.$1) return pa.$1.compareTo(pb.$1);
    if (pa.$2 != pb.$2) return pa.$2.compareTo(pb.$2);
    return a.$1.compareTo(b.$1);
  });
  return {
    for (var i = 0; i < indexed.length; i++) recordKeyOf(indexed[i].$2): i + 1,
  };
}

/// 卡片内收费／预约的序号：只有一项时不标；多项时按本患者 1、2…。
String subItemLabel(int index, int count) => count > 1 ? '${index + 1}' : '';

/// 录入结束的提示文案。
String submitToastMessage(RecordSubmitOutcome outcome) {
  if (outcome.failed.isEmpty) {
    if (outcome.succeeded.length == 1) {
      return '${outcome.succeeded.values.single} 录入成功';
    }
    return '全部录入成功（${outcome.succeeded.length}条）';
  }
  if (outcome.succeeded.isEmpty && outcome.failed.length == 1) {
    return '录入失败：${outcome.failed.values.single.$2}';
  }
  final failures = [
    for (final (name, reason) in outcome.failed.values) '$name：$reason',
  ];
  return '成功 ${outcome.succeeded.length} 条，失败 ${outcome.failed.length} 条\n${failures.join('\n')}';
}

/// 这条（或其所属记录）已录入：只读，不再接受任何修改或提交。
bool recordLocked(
  EntryDraft draft,
  Map<String, SubmittedRecord> submitted,
  DraftItem item,
) {
  if (isSubmittedItem(item)) return true;
  final groupKey = item.groupKey ?? item.id;
  for (final other in draft.items) {
    if (isRecordHead(other) && (other.groupKey ?? other.id) == groupKey) {
      if (isSubmittedItem(other) || submittedFor(submitted, other) != null) {
        return true;
      }
    }
  }
  return false;
}

/// 聊天里点名修改已录入的记录（“患者 2 …”“收费 3 …”“第 2 条…”，
/// 或只提到已录入患者的姓名、没提到任何未录入患者）。返回被点名的已录入条目。
DraftItem? lockedChatTarget(
  EntryDraft draft,
  Map<String, SubmittedRecord> submitted,
  String text,
) {
  bool locked(DraftItem i) => recordLocked(draft, submitted, i);
  for (final m in RegExp(r'(患者|收费|预约|采购单|采购|材料)\s*(\d+)').allMatches(text)) {
    final item = draft.byLabel('${m.group(1)} ${m.group(2)}');
    if (item != null && locked(item)) return item;
  }
  for (final m in RegExp(r'第\s*(\d+)\s*条').allMatches(text)) {
    final item = draft.byLabel('患者 ${m.group(1)}');
    if (item != null && locked(item)) return item;
  }
  String nameOf(DraftItem i) => i.fields['name']?.toString().trim() ?? '';
  final heads = [
    for (final i in draft.items)
      if (i.kind == 'patient' &&
          nameOf(i).isNotEmpty &&
          text.contains(nameOf(i)))
        i,
  ];
  if (heads.any((i) => !locked(i))) return null;
  heads.sort((a, b) => nameOf(b).length.compareTo(nameOf(a).length));
  return heads.where(locked).firstOrNull;
}

/// 整行划掉、已忽略的行的提示（不阻塞）。
String voidedRowsNote(List<int> rows) {
  if (rows.isEmpty) return '';
  final sorted = [...rows]..sort();
  return '已忽略划掉的第${sorted.join('、')}行。';
}

/// 采购单的图片（合并的单按顺序用 + 连接），与旧的单图标识保持一致。
String? _sheetImages(DraftItem head) {
  final ids = head.fields['imageIds'];
  if (ids is List && ids.isNotEmpty) return ids.join('+');
  return head.fields['imageId']?.toString();
}
