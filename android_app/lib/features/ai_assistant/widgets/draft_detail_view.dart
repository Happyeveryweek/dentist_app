import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ai_rules.dart';
import '../services/patient_draft_edit.dart' show formatDraftAge;
import 'assistant_visual.dart';
import 'compact_dental_chart.dart';
import 'field_choice_tag.dart';

/// 每张图片纸面行号的显示偏移：模型若从 0 开始编号，显示时统一 +1，
/// 保证卡片、明细、提示里看到的都是从第 1 行开始的同一套编号。
Map<String, int> rowDisplayOffsets(Iterable<PaperRow> rows) {
  final mins = <String, int>{};
  for (final row in rows) {
    final min = mins[row.imageId];
    if (min == null || row.rowIndex < min) mins[row.imageId] = row.rowIndex;
  }
  return {for (final e in mins.entries) e.key: e.value <= 0 ? 1 - e.value : 0};
}

final _rowText = RegExp(r'(?:([\w#.-]+) )?第 ?(\d+(?:、\d+)*) ?行');

/// 把 “img-1 第 0 行”“第 0 行”“并入第 2、3 行” 这类文字换成显示用的行号。
String displayRowText(String text, Map<String, int> offsets) {
  if (offsets.values.every((v) => v == 0)) return text;
  final global = offsets.values.fold<int>(0, (a, b) => a > b ? a : b);
  return text.replaceAllMapped(_rowText, (m) {
    final prefix = m[1];
    final offset =
        prefix != null && offsets.containsKey(prefix)
            ? offsets[prefix]!
            : global;
    final numbers = m[2]!
        .split('、')
        .map((n) => '${int.parse(n) + offset}')
        .join('、');
    return '${prefix == null ? '' : '$prefix '}第 $numbers 行';
  });
}

/// 只保留与 date 同一天的分组（exclude=true 时反过来），供画当天的十字。
String dentalDayOnly(String json, String? date, {bool exclude = false}) {
  final target = parseDateOnly(date);
  try {
    final decoded = jsonDecode(json);
    if (decoded is! Map || target == null) return json;
    final keep = <String>{};
    for (final entry in decoded.entries) {
      final key = entry.key.toString();
      if (!key.startsWith('date-')) continue;
      final day = parseDateOnly(entry.value?.toString());
      if (day != null &&
          day.year == target.year &&
          day.month == target.month &&
          day.day == target.day) {
        keep.add(key.substring('date-'.length));
      }
    }
    return jsonEncode({
      for (final entry in decoded.entries)
        if (keep.contains(
              entry.key.toString().substring(
                entry.key.toString().lastIndexOf('-') + 1,
              ),
            ) !=
            exclude)
          entry.key.toString(): entry.value,
    });
  } on FormatException {
    return json;
  }
}

/// 本次新增（以及选了替换）的十字槽位，形如 '分组:序号'。
Set<String> toothHighlightSlots(DraftItem tooth) {
  final highlight = <String>{
    if (tooth.fields['newSlots'] is List)
      for (final slot in tooth.fields['newSlots'] as List) slot.toString(),
  };
  final resolution = tooth.fields['resolution'];
  if (resolution is Map && resolution['overflow'] is Map) {
    for (final value in (resolution['overflow'] as Map).values) {
      if (value != null && value != 'skip') highlight.add(value.toString());
    }
  }
  return highlight;
}

String shownText(Object? value) {
  if (value == null || value is bool || value is Map || value is List) {
    return '未填写';
  }
  final text = value.toString().trim();
  return text.isEmpty ? '未填写' : text;
}

String yuanText(Object? value) {
  final number = value is num ? value : num.tryParse('${value ?? ''}'.trim());
  if (number == null) return '未填写';
  final fixed = number.toStringAsFixed(2);
  final trimmed = fixed
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '¥$trimmed';
}

String _count(Object? value) {
  if (value is num) {
    return value == value.roundToDouble() ? '${value.toInt()}' : '$value';
  }
  return shownText(value);
}

/// 确认卡片“查看明细”的内容：只列用户关心的字段（中文名、格式化后的值），
/// 牙位画成十字，冲突／补充用和对比页相同的 保留/更新/补充 标签。
/// 内部字段只在 debug 构建里折叠在“调试信息”后面。
class DraftDetailView extends StatefulWidget {
  const DraftDetailView({
    super.key,
    required this.items,
    this.rowOffsets = const {},
    this.onChooseRecord,
    this.showDebug = kDebugMode,
  });

  final List<DraftItem> items;
  final Map<String, int> rowOffsets;
  final void Function(DraftItem item)? onChooseRecord;
  final bool showDebug;

  @override
  State<DraftDetailView> createState() => _DraftDetailViewState();
}

class _DraftDetailViewState extends State<DraftDetailView> {
  bool _debug = false;

  static const _muted = TextStyle(
    fontSize: 11,
    height: 1.8,
    color: AssistantVisual.muted,
  );
  static const _ink = TextStyle(
    fontSize: 11,
    height: 1.8,
    color: AssistantVisual.ink,
  );

  String _rows(String text) => displayRowText(text, widget.rowOffsets);

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final head = items.firstWhere(
      (item) => item.kind == 'patient' || item.kind == 'purchaseSheet',
      orElse: () => items.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '来源：${_rows(head.source)}',
          style: const TextStyle(fontSize: 11, color: AssistantVisual.muted),
        ),
        const SizedBox(height: 12),
        for (final item in items) ...[
          _title(_sectionName(item)),
          ..._section(item),
          if (item.blockReason != null &&
              item.blockReason!.isNotEmpty &&
              item.blockReason != '待选择')
            _warn(_rows(item.blockReason!)),
          if (item.action == DraftAction.choose &&
              item.kind == 'charge' &&
              widget.onChooseRecord != null)
            TextButton(
              onPressed: () => widget.onChooseRecord!(item),
              child: const Text('选择财务主记录', style: TextStyle(fontSize: 11)),
            ),
          const SizedBox(height: 16),
        ],
        if (widget.showDebug) ...[
          TextButton(
            key: const ValueKey('detail-debug-toggle'),
            onPressed: () => setState(() => _debug = !_debug),
            child: Text(
              _debug ? '收起调试信息' : '调试信息（仅开发版）',
              style: const TextStyle(fontSize: 10),
            ),
          ),
          if (_debug)
            for (final item in items)
              SelectableText(
                '${item.id}: ${item.fields}',
                style: const TextStyle(
                  fontSize: 9,
                  color: AssistantVisual.quiet,
                ),
              ),
        ],
      ],
    );
  }

  String _sectionName(DraftItem item) => switch (item.kind) {
    'patient' => '患者',
    'tooth' => '牙位',
    'charge' => '收费',
    'appointment' => '预约',
    'orphan' => '只有收费项目的行',
    'material' => '材料',
    'purchase' => '采购明细',
    'purchaseSheet' => '采购单',
    _ => _rows(item.label),
  };

  List<Widget> _section(DraftItem item) => switch (item.kind) {
    'patient' => _patient(item),
    'tooth' => _tooth(item),
    'charge' => _charge(item),
    'appointment' => _appointment(item),
    'orphan' => _orphans(item),
    'material' => _material(item),
    'purchase' => _purchase(item),
    'purchaseSheet' => _purchaseSheet(item),
    _ => const [],
  };

  List<Widget> _patient(DraftItem item) {
    final f = item.fields;
    final db = f['db'] is Map ? f['db'] as Map : null;
    final linked = f['patientId'] != null && db != null;
    final conflicts = <String, Map<Object?, Object?>>{
      if (f['conflicts'] is List)
        for (final c in f['conflicts'] as List)
          if (c is Map) c['key'].toString(): c,
    };
    Widget choice(String key, String label, String Function(Object?) fmt) {
      final status = patientFieldStatus(item, key);
      final paper = fmt(f[key]);
      final old = db == null ? null : fmt(db[key] ?? conflicts[key]?['db']);
      final c = conflicts[key];
      final (String value, String? note) = switch (status) {
        'keep' => (
          fmt(c?['db'] ?? db?[key]),
          '纸上写的是 ${fmt(c?['paper'] ?? f[key])}，不采用',
        ),
        'update' => (
          fmt(c?['paper'] ?? f[key]),
          '库里原为 ${fmt(c?['db'] ?? db?[key])}',
        ),
        'fill' => (paper, '库里为空，用纸上的补上'),
        'nofill' => ('未填写', '库里为空，纸上的 $paper 不补'),
        'pending' => (
          '库里 ${fmt(c?['db'])} / 纸上 ${fmt(c?['paper'])}',
          '待选择保留哪一个',
        ),
        _ => (
          linked &&
                  (paper == '未填写' ||
                      key == 'age' && blankToNull(f[key]?.toString()) == null)
              ? (old ?? paper)
              : paper,
          null,
        ),
      };
      return _kv(
        label,
        value,
        tag: status == 'same' ? null : status,
        note: note,
      );
    }

    return [
      choice('name', '姓名', shownText),
      choice('gender', '性别', shownText),
      choice('age', '年龄', formatDraftAge),
      choice('phone', '电话', shownText),
      choice('address', '地址', shownText),
      if (linked) _kv('病历号', shownText(db['medicalRecordNumber'])),
      _kv(
        '初诊日期',
        linked
            ? shownText(db['firstVisitDate'])
            : f['visitDate'] == null
            ? '未填写'
            : '${f['visitDate']}（新患者，取本次就诊日期）',
      ),
      _kv('本次就诊', shownText(f['visitDate'])),
      _kv(
        '关联',
        linked
            ? '已关联库里患者'
            : f['patientId'] == null
            ? (item.action == DraftAction.choose ? '待选择对应患者' : '新增患者')
            : '已关联库里患者',
      ),
      if (f['matchNotice'] is String) _kv('提示', f['matchNotice'] as String),
    ];
  }

  List<Widget> _tooth(DraftItem item) {
    final json = item.fields['dentalJson'];
    final date = item.fields['date']?.toString();
    if (json is! String) return [_kv('日期', shownText(date))];
    return [
      _kv('日期', shownText(date)),
      const Text(
        '淡蓝底为本次新增，白底为库里已有',
        style: TextStyle(fontSize: 10, color: AssistantVisual.quiet),
      ),
      const SizedBox(height: 4),
      CompactDentalChart(
        dentalConditionJson: dentalDayOnly(json, date),
        highlight: toothHighlightSlots(item),
      ),
    ];
  }

  List<Widget> _charge(DraftItem item) {
    final f = item.fields;
    final method = f['paymentMethod'];
    final payment =
        method is String && method.trim().isNotEmpty
            ? method
            : f['paymentConfirmedEmpty'] == true
            ? '已确认留空'
            : f['paymentRaw'] is String
            ? '看不清（纸上：${f['paymentRaw']}）'
            : '未写';
    final source = f['itemSource'];
    return [
      _kv('收费项目', shownText(f['itemName'])),
      _kv(
        '项目来源',
        source is String && source.trim().isNotEmpty ? _rows(source) : '未填写',
      ),
      if (f['chargeItemUncertain'] == true) _kv('提示', '收费项目可能有换行或看不清，请对照原图'),
      _kv(
        '应收',
        f['receivableBlank'] == true ? '未写（按 0）' : yuanText(f['itemPrice']),
      ),
      _kv(
        '实收',
        f['receivedBlank'] == true ? '未写（按 0）' : yuanText(f['totalPrice']),
      ),
      _kv('支付方式', payment),
      _kv('收费日期', shownText(f['chargeDate'])),
      for (final line in orphanLinesOf(item)) _orphanLine(item, line),
    ];
  }

  Widget _orphanLine(DraftItem item, Map<String, Object?> line) {
    final resolution = item.fields['resolution'];
    final picks =
        resolution is Map && resolution['orphan'] is Map
            ? resolution['orphan'] as Map
            : const {};
    final pick = picks[line['ref']];
    final state = switch (pick) {
      'merge' => '已并入',
      'ignore' => '已忽略',
      _ => '待确认',
    };
    return _kv(
      _rows('第 ${line['row']} 行'),
      '只有收费项目「${shownText(line['text'])}」 · $state',
    );
  }

  List<Widget> _orphans(DraftItem item) => [
    for (final line in orphanLinesOf(item)) _orphanLine(item, line),
  ];

  List<Widget> _appointment(DraftItem item) {
    final f = item.fields;
    final tooth = f['tooth'];
    final hasTooth =
        tooth is Map &&
        tooth.values.any((v) => (v?.toString().trim() ?? '').isNotEmpty);
    return [
      _kv(
        '日期',
        f['date'] != null
            ? shownText(f['date'])
            : f['paperDate'] is String
            ? '待补（纸上：${f['paperDate']}）'
            : '待补',
      ),
      _kv('时间', shownText(f['time'])),
      _kv('预约项目', shownText(f['item'])),
      if (!hasTooth) _kv('牙位', '未填写'),
      if (hasTooth) ...[
        _kv('牙位', ''),
        CompactDentalChart(
          dentalConditionJson: jsonEncode({
            'date-1': f['date'] ?? '',
            'chart1-top-left-1': tooth['topLeft'] ?? '',
            'chart1-top-right-1': tooth['topRight'] ?? '',
            'chart1-bottom-left-1': tooth['bottomLeft'] ?? '',
            'chart1-bottom-right-1': tooth['bottomRight'] ?? '',
            'chart1-note-1': '',
          }),
        ),
      ],
    ];
  }

  List<Widget> _material(DraftItem item) {
    final f = item.fields;
    return [
      _kv('名称', shownText(f['name'])),
      if (f['rawName'] != null && f['rawName'] != f['name'])
        _kv('纸上写法', shownText(f['rawName'])),
      _kv('分类', shownText(f['type'])),
      _kv('单位', shownText(f['unit'])),
      _kv(
        '处理',
        item.action == DraftAction.exists
            ? '关联已有材料（编号 ${f['materialId']}），不修改材料'
            : item.action == DraftAction.create
            ? '新增材料：只写名称、单位、分类，数量默认 1'
            : '待选择：关联已有材料或新增',
      ),
      if (f['reason'] is String) _kv('依据', f['reason'] as String),
    ];
  }

  List<Widget> _purchaseSheet(DraftItem item) {
    final f = item.fields;
    return [
      _kv('采购日期', shownText(f['date'])),
      _kv('供应商', shownText(f['supplier'])),
      _kv('备注', shownText(f['notes'])),
      _kv('采购医生', '当前账号'),
    ];
  }

  List<Widget> _purchase(DraftItem item) {
    final f = item.fields;
    final unit = f['unit'] is String ? f['unit'] as String : '';
    return [
      _kv('材料名称', shownText(f['name'])),
      _kv(
        '数量',
        f['quantity'] == null
            ? shownText(f['quantityText'])
            : '${_count(f['quantity'])}$unit',
      ),
      _kv('单位', shownText(f['unit'])),
      _kv('单价', f['unitPrice'] == null ? '未填（可留空）' : yuanText(f['unitPrice'])),
      _kv('小计', yuanText(f['totalPrice'])),
      if (f['materialLabel'] != null) _kv('材料', '${f['materialLabel']}'),
    ];
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.only(bottom: 4),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AssistantVisual.line)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AssistantVisual.ink,
        ),
      ),
    ),
  );

  Widget _kv(String label, String value, {String? tag, String? note}) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 64, child: Text(label, style: _muted)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (value.isNotEmpty)
                      Text(value, softWrap: true, style: _ink),
                    if (tag != null) FieldChoiceTag(tag),
                  ],
                ),
                if (note != null)
                  Text(
                    note,
                    style: const TextStyle(
                      fontSize: 10,
                      color: AssistantVisual.quiet,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _warn(String text) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF7D6),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 11, color: Color(0xFF9B6200)),
    ),
  );
}
