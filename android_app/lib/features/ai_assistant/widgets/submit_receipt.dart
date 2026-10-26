import 'package:flutter/material.dart';

import '../ai_rules.dart';
import '../services/record_workflow.dart';
import 'assistant_visual.dart';

/// 一条录入回执的展示内容。
class ReceiptEntry {
  const ReceiptEntry({
    required this.ok,
    required this.text,
    this.reason,
    this.local = false,
  });

  /// 已写入并回查通过（含“本地已保存／待同步”）。
  final bool ok;

  /// 只在本机保存、尚未回传主库。
  final bool local;
  final String text;

  /// 失败原因（只在失败时有）。
  final String? reason;
}

/// 回执原始行是“标签：状态。说明”。
({List<String> labels, String state, String detail}) parseResultLine(
  String line,
) {
  final colon = line.indexOf('：');
  if (colon <= 0) return (labels: const [], state: '', detail: line);
  final rest = line.substring(colon + 1);
  final stop = rest.indexOf('。');
  return (
    labels: line.substring(0, colon).split('、'),
    state: stop < 0 ? rest : rest.substring(0, stop),
    detail: stop < 0 ? '' : rest.substring(stop + 1),
  );
}

String? _text(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// 历史回执保留在会话中；结果摘要对每个条目只采用最后一次结果。
List<String> latestResultLines(List<String> lines) {
  final latest = <String, int>{};
  for (final (index, line) in lines.indexed) {
    for (final label in parseResultLine(line).labels) {
      latest[label] = index;
    }
  }
  return [
    for (final (index, line) in lines.indexed)
      if (parseResultLine(line).labels.isEmpty)
        line
      else if (parseResultLine(
        line,
      ).labels.any((label) => latest[label] == index))
        '${parseResultLine(line).labels.where((label) => latest[label] == index).join('、')}：${parseResultLine(line).state}。${parseResultLine(line).detail}',
  ];
}

class ReceiptSummary {
  ReceiptSummary(this.draft, List<String> results)
    : lines = latestResultLines(results) {
    for (final line in lines) {
      final result = parseResultLine(line);
      for (final label in result.labels) {
        states[label] = result.state;
        details[label] = result.detail;
      }
    }
  }
  final EntryDraft? draft;
  final List<String> lines;
  final states = <String, String>{};
  final details = <String, String>{};
  bool saved(DraftItem item) =>
      recordWrittenStates.contains(states[item.label]);
  int count(String kind) =>
      draft?.items.where((item) => item.kind == kind && saved(item)).length ??
      0;
  int get purchases => count('purchaseSheet');
  int get associatedPatients =>
      draft?.items
          .where(
            (item) => item.kind == 'patient' && states[item.label] == '已关联',
          )
          .length ??
      0;
  int get purchaseItems => count('purchase');
  int get local => states.values.where((state) => state == '本地已保存／待同步').length;
  int get uncertain => states.values.where((state) => state == '结果待核实').length;
  int get failed =>
      states.values
          .where(
            (state) =>
                ['写入失败', '没有写入权限', '版本已变化，请重新核对', '需要重新选择患者'].contains(state),
          )
          .length;
  int get skipped =>
      draft?.items
          .where(
            (item) => item.skipped && !isSubmittedItem(item) && !saved(item),
          )
          .length ??
      0;
  int get unexecuted =>
      draft?.items
          .where(
            (item) =>
                !item.skipped &&
                !saved(item) &&
                ![
                  '结果待核实',
                  '写入失败',
                  '没有写入权限',
                  '版本已变化，请重新核对',
                  '需要重新选择患者',
                ].contains(states[item.label]),
          )
          .length ??
      0;
  int patientAction(String prefix) =>
      draft?.items
          .where(
            (item) =>
                item.kind == 'patient' &&
                saved(item) &&
                (details[item.label]?.startsWith(prefix) ?? false),
          )
          .length ??
      0;
  bool get allSaved => uncertain == 0 && failed == 0 && unexecuted == 0;
  String get title =>
      uncertain > 0
          ? '有录入结果待核实'
          : !allSaved
          ? '本次录入尚未全部完成'
          : local > 0
          ? '本次已保存，待同步'
          : '本次录入已完成';
  String get description =>
      '失败 $failed 项，未执行 $unexecuted 项，跳过 $skipped 项，待核实 $uncertain 项；待同步 $local 项。已关联患者计为关联，不计为新增。';
}

/// 按草稿所属患者分组，不依赖回执顺序或患者姓名（同名患者也要分开）。
List<List<String>> patientReceiptGroups(
  List<String> lines,
  List<DraftItem> items,
) {
  final groups = <String, List<String>>{};
  final heads = <String>{};
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    final labels = parseResultLine(line).labels;
    final matched = items.where((item) => labels.contains(item.label)).toList();
    final keys = matched.map((item) => item.groupKey ?? item.id).toSet();
    // 无法确定归属的回执单独展示，不猜测其所属患者，也不丢弃失败信息。
    final key = keys.length == 1 ? 'group:${keys.single}' : 'unmatched:$index';
    groups.putIfAbsent(key, () => []).add(line);
    if (matched.any((item) => item.kind == 'patient')) heads.add(line);
  }
  return [
    for (final group in groups.values)
      [
        ...group.where(heads.contains),
        ...group.where((line) => !heads.contains(line)),
      ],
  ];
}

/// 按实际保存回执统计新增材料，已录入锁定与重复回执不影响计数。
int createdMaterialCount(List<String> lines) {
  final ids = <String>{};
  for (final line in lines) {
    final parsed = parseResultLine(line);
    if (!recordWrittenStates.contains(parsed.state) || parsed.state == '已关联') {
      continue;
    }
    final id = RegExp(r'^新增材料编号 (-?\d+)$').firstMatch(parsed.detail)?.group(1);
    if (id != null) ids.add(id);
  }
  return ids.length;
}

String _money(Object? v) {
  final n = v is num ? v : num.tryParse(v?.toString() ?? '');
  if (n == null) return '¥0';
  return n == n.roundToDouble() ? '¥${n.toInt()}' : '¥${n.toStringAsFixed(2)}';
}

/// 去掉内部编号（患者编号、财务主记录、预约编号、材料编号、采购单编号）。
String _withoutIds(String detail) =>
    detail
        .replaceAll(RegExp(r'（编号\s*\d+）'), '')
        .replaceAll(
          RegExp(r'(患者编号|财务主记录|预约编号|新增材料编号|材料编号|采购单编号)\s*\d+[，,]?\s*'),
          '',
        )
        .trim();

String? _recordNumber(DraftItem item, String detail) {
  final m = RegExp(r'病历号\s*(\d+)').firstMatch(detail);
  if (m != null) return m.group(1);
  final db = item.fields['db'];
  if (db is Map) return _text(db['medicalRecordNumber']);
  return null;
}

String _title(
  DraftItem? item,
  List<String> labels,
  String detail,
  String state,
) {
  if (item == null) return labels.join('、');
  final f = item.fields;
  switch (item.kind) {
    case 'patient':
      final name = _text(f['name']) ?? item.label;
      final action =
          state == '已关联'
              ? '已匹配老患者'
              : detail.startsWith('新增患者；')
              ? '新建'
              : detail.startsWith('更新资料：')
              ? '更新资料'
              : switch (item.action) {
                DraftAction.exists => '已匹配老患者',
                DraftAction.update => '已匹配老患者 · 更新资料',
                DraftAction.create => '新建',
                _ => '已录入（历史回执未记录新增或更新）',
              };
      final no = _recordNumber(item, detail);
      final changes =
          detail.startsWith('更新资料：') ? detail.split('；').first : null;
      return '患者 $name · $action${no == null ? '' : '（病历号 $no）'}${changes == null ? '' : '\n$changes'}';
    case 'tooth':
      final crosses =
          [
            for (final c
                in f['crosses'] is List ? f['crosses'] as List : const [])
              [
                if (toothCrossText(c) case final t?) t,
                if (c is Map && _text(c['note']) != null) _text(c['note'])!,
              ].join(' '),
          ].where((s) => s.isNotEmpty).toList();
      return '更新牙位 ${_text(f['date']) ?? ''}'
          '${crosses.isEmpty ? '' : ' · ${crosses.join('、')}'}';
    case 'charge':
      final method = _text(f['paymentMethod']);
      return '新增收费明细 ${_text(f['itemName']) ?? '未写项目'} ${_money(f['totalPrice'])}'
          '${method == null ? '' : ' · $method'}';
    case 'appointment':
      return [
        '新增预约',
        _text(f['date']) ?? '日期待补',
        if (_text(f['time']) case final t?) t,
        if (_text(f['item']) case final t?) t,
      ].join(' ');
    case 'material':
      final name = _text(f['name']) ?? item.label;
      final linked =
          state == '已关联' ||
          (!recordWrittenStates.contains(state) &&
              item.action == DraftAction.exists);
      return '材料 $name · ${linked ? '关联已有' : '新增'}';
    case 'purchaseSheet':
      final count = RegExp(r'明细\s*(\d+)\s*条').firstMatch(detail)?.group(1);
      return [
        '采购单',
        _text(f['supplier']) ?? '供应商未写',
        if (_text(f['date']) case final d?) '· $d',
        if (count != null) '· 明细 $count 条',
      ].join(' ');
    case 'purchase':
      return '采购 ${_text(f['name']) ?? _text(f['itemName']) ?? item.label}';
    default:
      return labels.join('、');
  }
}

/// 把一条原始回执行变成用户看得懂的一行；[items] 用来按标签找到草稿项。
ReceiptEntry receiptEntryOf(String line, Iterable<DraftItem> items) {
  final parsed = parseResultLine(line);
  final matched = [
    for (final item in items)
      if (parsed.labels.contains(item.label)) item,
  ];
  // 采购单一行同时带单头和明细标签，以单头为准。
  final item =
      matched.where((i) => i.kind == 'purchaseSheet').firstOrNull ??
      matched.firstOrNull;
  final ok = recordWrittenStates.contains(parsed.state);
  final detail = _withoutIds(parsed.detail);
  return ReceiptEntry(
    ok: ok,
    local: parsed.state == '本地已保存／待同步',
    text: _title(item, parsed.labels, parsed.detail, parsed.state),
    reason: ok ? null : [parsed.state, if (detail.isNotEmpty) detail].join('：'),
  );
}

/// 回执底部说明。
String receiptFooter(List<ReceiptEntry> entries) {
  if (entries.any((e) => !e.ok)) return '有项目未录入，请按原因处理后重试';
  if (entries.any((e) => e.local)) return '已保存在本机，待回传主库';
  return '已与主库核对';
}

/// 卡片里的“录入回执”。
class SubmitReceiptList extends StatelessWidget {
  const SubmitReceiptList({
    super.key,
    required this.lines,
    required this.items,
    this.showFooter = true,
  });

  final List<String> lines;
  final Iterable<DraftItem> items;
  final bool showFooter;

  @override
  Widget build(BuildContext context) {
    final entries = [for (final l in lines) receiptEntryOf(l, items)];
    if (entries.isEmpty) return const SizedBox.shrink();
    final allOk = entries.every((e) => e.ok);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in entries) ReceiptEntryRow(entry: e),
        if (showFooter)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(
                  allOk ? Icons.verified_outlined : Icons.info_outline,
                  size: 13,
                  color: allOk ? AssistantVisual.green : AssistantVisual.amber,
                ),
                const SizedBox(width: 4),
                Text(
                  receiptFooter(entries),
                  style: TextStyle(
                    fontSize: 10.5,
                    color:
                        allOk ? AssistantVisual.green : AssistantVisual.amber,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class ReceiptEntryRow extends StatelessWidget {
  const ReceiptEntryRow({super.key, required this.entry});

  final ReceiptEntry entry;

  static const _red = Color(0xFFC5221F);

  @override
  Widget build(BuildContext context) {
    final color =
        entry.ok
            ? (entry.local ? AssistantVisual.amber : AssistantVisual.green)
            : _red;
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              entry.ok
                  ? (entry.local ? Icons.cloud_upload_outlined : Icons.check)
                  : Icons.close,
              size: 15,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.text,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.6,
                    color: entry.ok ? AssistantVisual.ink : _red,
                  ),
                ),
                if (entry.reason != null)
                  Text(
                    entry.reason!,
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 1.5,
                      color: _red,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
