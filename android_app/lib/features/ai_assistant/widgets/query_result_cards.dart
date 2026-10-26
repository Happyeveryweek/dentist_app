import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../models/database_models.dart';
import '../../patients/widgets/patient_basic_info_card.dart';
import 'compact_dental_chart.dart';
import '../services/ai_query_executor.dart';
import 'assistant_chrome.dart';
import 'assistant_visual.dart';

/// 查询结果卡片（对应原型 draft-card / record-summary / result-table-row）。
class QueryResultView extends StatelessWidget {
  const QueryResultView({super.key, required this.raw, required this.onOpen});

  final String raw;
  final void Function(QueryRecord record) onOpen;

  @override
  Widget build(BuildContext context) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      decoded = null;
    }
    final map = decoded is Map ? decoded : const {};
    final list = map['records'];
    final records =
        [
          if (list is List)
            for (final item in list) QueryRecord.fromJson(item),
        ].whereType<QueryRecord>().toList();
    final note = map['note']?.toString();
    final footnotes = {
      for (final r in records)
        if (r.footnote != null) r.footnote!,
    };
    // 原型：结果行放在助手气泡内，末尾灰色 bubble-hint。
    return Padding(
      padding: const EdgeInsets.only(left: 32, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (records.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(13, 2, 13, 10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AssistantVisual.line),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < records.length; i++)
                    QueryRecordCard(
                      index: i + 1,
                      record: records[i],
                      last: i == records.length - 1,
                      onOpen: () => onOpen(records[i]),
                    ),
                  for (final hint in footnotes)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        hint,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AssistantVisual.muted,
                        ),
                      ),
                    ),
                  if (records.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        '点一条记录查看详情。',
                        style: TextStyle(
                          fontSize: 14,
                          color: AssistantVisual.quiet,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 8),
            AssistantNotice(note, icon: Icons.sync_outlined),
          ],
        ],
      ),
    );
  }
}

String queryKindLabel(String kind) => switch (kind) {
  'charge' => '收费',
  'appointment' => '预约',
  'purchase' => '采购',
  'material' => '材料',
  'debt' => '欠费',
  'summary' => '汇总',
  _ => '患者',
};

class QueryRecordCard extends StatelessWidget {
  const QueryRecordCard({
    super.key,
    required this.index,
    required this.record,
    required this.onOpen,
    this.last = false,
  });

  final int index;
  final QueryRecord record;
  final VoidCallback onOpen;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final badgeTone =
        record.kind == 'appointment'
            ? switch (record.badge) {
              '已完成' => AssistantTagTone.green,
              '已取消' || '未到诊' => AssistantTagTone.amber,
              '已预约' => AssistantTagTone.blue,
              _ => AssistantTagTone.gray,
            }
            : AssistantTagTone.gray;
    // 原型 result-table-row：姓名 + 灰色编号，右侧金额／标签，下方灰色说明。
    return InkWell(
      onTap: onOpen,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              last
                  ? null
                  : const Border(
                    bottom: BorderSide(color: AssistantVisual.line),
                  ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(record.title, style: AssistantVisual.detailTitle),
            if (record.subtitle != null)
              Text(record.subtitle!, style: AssistantVisual.detailLabel),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (record.amount != null)
                  Text(
                    '${record.kind == 'purchase'
                        ? '总金额'
                        : record.kind == 'debt'
                        ? '累计欠费'
                        : '实收'}：${record.amount}',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AssistantVisual.primary,
                    ),
                  ),
                if (record.badge != null)
                  AssistantTag(record.badge!, tone: badgeTone),
                const Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: AssistantVisual.quiet,
                ),
              ],
            ),
            for (final field in record.fields)
              if (field[1] != '未填写') _queryField(field[0], field[1]),
            if (record.dentalJson != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: CompactDentalChart(
                  dentalConditionJson: record.dentalJson!,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 患者明细弹层（对应原型 sheet / detail-block / key-value / mini-table）。
Future<void> showQueryRecordSheet({
  required BuildContext context,
  required QueryRecord record,
  required Future<Map<String, Object?>?> Function(int patientId) load,
}) {
  final id = record.patientId;
  return showAssistantSheet<void>(
    context: context,
    title: '${queryKindLabel(record.kind)} · ${record.title}',
    body:
        (_) =>
            id == null
                ? _recordOverview(record)
                : FutureBuilder<Map<String, Object?>?>(
                  future: load(id),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (record.kind != 'patient') _recordOverview(record),
                          AssistantNotice(
                            '读取患者明细失败：${snapshot.error}',
                            tone: AssistantNoticeTone.amber,
                          ),
                        ],
                      );
                    }
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final detail = snapshot.data;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (record.kind != 'patient') _recordOverview(record),
                        if (detail == null)
                          const AssistantNotice('本地副本中找不到这位患者，可能已被删除或尚未同步。')
                        else
                          _PatientDetail(data: detail),
                      ],
                    );
                  },
                ),
    foot:
        (sheetContext) => AssistantSecondaryButton(
          label: '返回对话',
          expanded: true,
          onPressed: () => Navigator.pop(sheetContext),
        ),
  );
}

Widget _kvBlock(String title, List<List<String>> rows) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AssistantVisual.detailTitle),
        const SizedBox(height: 10),
        for (final row in rows) _queryField(row[0], row[1]),
      ],
    ),
  );
}

Widget _queryField(String label, String value) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: LayoutBuilder(
    builder: (context, constraints) {
      final labelWidth = MediaQuery.textScalerOf(context).scale(84);
      final heading = Text('$label：', style: AssistantVisual.detailLabel);
      final content = SelectableText(value, style: AssistantVisual.detailBody);
      if (constraints.maxWidth < labelWidth * 3) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [heading, content],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: labelWidth, child: heading),
          Expanded(child: content),
        ],
      );
    },
  ),
);

Widget _recordOverview(QueryRecord record) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    _kvBlock('本条${queryKindLabel(record.kind)}', [
      [
        record.kind == 'purchase'
            ? '供应商'
            : record.kind == 'material'
            ? '材料名称'
            : '患者',
        record.title,
      ],
      if (record.subtitle != null)
        [
          record.kind == 'purchase'
              ? '采购日期'
              : record.kind == 'material'
              ? '分类'
              : '信息',
          record.subtitle!,
        ],
      if (record.amount != null)
        [
          record.kind == 'purchase'
              ? '总金额'
              : record.kind == 'debt'
              ? '累计欠费'
              : '实收',
          record.amount!,
        ],
      if (record.badge != null) ['状态', record.badge!],
      ...record.fields,
    ]),
    for (final section in record.detailSections)
      _DetailSection(
        title: section.title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final field in section.fields) _queryField(field[0], field[1]),
          ],
        ),
      ),
    if (record.kind == 'purchase' && record.detailSections.isEmpty)
      const AssistantNotice('这条历史结果未保存采购明细，请重新查询获取。'),
    if (record.footnote != null) AssistantNotice(record.footnote!),
    const AssistantNotice('查询结果仅供查看，修改请到对应管理页面。', icon: Icons.lock_outline),
    const SizedBox(height: 16),
  ],
);

String _v(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? '未填写' : text;
}

class _PatientDetail extends StatelessWidget {
  const _PatientDetail({required this.data});

  final Map<String, Object?> data;

  @override
  Widget build(BuildContext context) {
    final patient = data['patient'];
    final charges = data['charges'];
    final appointments = data['appointments'];
    if (patient is! Map) {
      return const AssistantNotice('本地副本中找不到这位患者，可能已被删除或尚未同步。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 复用患者详情页的基本信息卡片与牙位十字图，保持与业务页面一致。
        PatientBasicInfoCard(
          patient: Patient.fromMap(Map<String, dynamic>.from(patient)),
          displayedTotalCost:
              data['totalPaid'] is num
                  ? (data['totalPaid'] as num).toDouble()
                  : null,
        ),
        const SizedBox(height: 16),
        if (_hasText(patient['dental_condition'])) ...[
          _DetailSection(
            title: '牙齿状况',
            child: CompactDentalChart(
              dentalConditionJson: patient['dental_condition'].toString(),
            ),
          ),
        ],
        _DetailSection(
          title: '收费明细',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (charges is! List || charges.isEmpty)
                const Text('没有收费记录。', style: AssistantVisual.detailLabel)
              else
                for (final c in charges)
                  if (c is Map) _ChargeRow(entry: c),
              if (data['chargesHasMore'] == true)
                const Text(
                  '仅展示最近 20 条收费明细，请到财务管理查看全部。',
                  style: AssistantVisual.detailLabel,
                ),
            ],
          ),
        ),
        _DetailSection(
          title: '预约记录',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (appointments is! List || appointments.isEmpty)
                const Text('没有预约记录。', style: AssistantVisual.detailLabel)
              else
                for (final a in appointments)
                  if (a is Map) _AppointmentRow(entry: a),
              if (data['appointmentsHasMore'] == true)
                const Text(
                  '仅展示最近 20 条预约，请到预约管理查看全部。',
                  style: AssistantVisual.detailLabel,
                ),
            ],
          ),
        ),
        const AssistantNotice(
          '明细为只读，来自本地副本；需要修改请到对应业务页面。',
          icon: Icons.lock_outline,
        ),
      ],
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AssistantVisual.surface,
      border: Border.all(color: AssistantVisual.line),
      borderRadius: BorderRadius.circular(AssistantVisual.radius),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AssistantVisual.detailTitle),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

class _ChargeRow extends StatelessWidget {
  const _ChargeRow({required this.entry});
  final Map<Object?, Object?> entry;

  @override
  Widget build(BuildContext context) {
    final method = formatQueryPaymentMethod(entry['payment_method']);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AssistantVisual.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_v(entry['item_name']), style: AssistantVisual.detailBody),
          Text(
            formatChargeDate(entry['charge_date']),
            style: AssistantVisual.detailLabel,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(
                '应收：${formatMoney(entry['item_price'])}',
                style: AssistantVisual.detailBody,
              ),
              Text(
                '实收：${formatMoney(entry['total_price'])}',
                style: AssistantVisual.detailBody,
              ),
              if (method.isNotEmpty)
                Text('支付方式：$method', style: AssistantVisual.detailBody),
            ],
          ),
        ],
      ),
    );
  }
}

/// 一条预约：日期时间、状态、项目、医生，牙位用紧凑十字图；空 JSON 不显示。
class _AppointmentRow extends StatelessWidget {
  const _AppointmentRow({required this.entry});

  final Map<Object?, Object?> entry;

  @override
  Widget build(BuildContext context) {
    final items = entry['items'];
    final itemText = items is List && items.isNotEmpty ? items.join('、') : null;
    final time = entry['time']?.toString() ?? '';
    final dental = entry['dentalJson'];
    const label = AssistantVisual.detailLabel;
    return Container(
      key: const ValueKey('appointment-entry'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AssistantVisual.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${_v(entry['date'])}${time.isEmpty ? '' : ' $time'}',
                style: AssistantVisual.detailBody,
              ),
              Text(_v(entry['status']), style: label),
            ],
          ),
          const SizedBox(height: 2),
          Text('项目：${itemText ?? '未填写'}', style: AssistantVisual.detailBody),
          if (_hasText(entry['doctor']))
            Text('医生：${entry['doctor']}', style: label),
          if (_hasText(entry['notes']))
            Text('备注：${entry['notes']}', softWrap: true, style: label),
          if (dental is String) ...[
            const SizedBox(height: 6),
            CompactDentalChart(dentalConditionJson: dental),
          ],
        ],
      ),
    );
  }
}

bool _hasText(Object? value) => (value?.toString().trim() ?? '').isNotEmpty;
