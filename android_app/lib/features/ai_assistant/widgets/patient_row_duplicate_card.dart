import 'package:flutter/material.dart';

import 'assistant_chrome.dart';
import 'duplicate_notice_card.dart';

/// 提醒始终指向纸表的一行，原图与本次／已有内容可一起核对。
class PatientRowDuplicateCard extends StatelessWidget {
  const PatientRowDuplicateCard({
    super.key,
    required this.name,
    required this.date,
    required this.source,
    required this.paper,
    required this.matches,
    required this.onOpenImage,
    required this.onSkip,
    required this.onKeep,
    this.offline = false,
    this.suspected = true,
    this.summary = '',
  });

  final String name, date, source, paper;
  final List<String> matches;
  final VoidCallback? onOpenImage, onSkip, onKeep;
  final bool offline;
  final bool suspected;
  final String summary;

  String get _brief {
    final states = <String>[
      suspected ? '整行疑似重复' : '部分相似，含新增或未匹配内容',
      if (matches.any((line) => line.contains('已有收费'))) '收费相似',
      if (matches.any((line) => line.contains('已有牙位'))) '牙位／治疗相似',
      if (summary.contains('牙位／治疗识别待核对')) '牙位待核对',
      if (summary.contains('牙位／治疗未匹配')) '牙位／治疗未匹配',
      if (summary.contains('收费识别待核对')) '收费待核对',
      if (summary.contains('收费项目／日期／金额等未匹配')) '收费未匹配',
    ];
    return states.join('；');
  }

  @override
  Widget build(BuildContext context) => DuplicateNoticeCard(
    title: '$name · $date',
    source: source,
    summary: _brief,
    details:
        '$name · $date · $source\n$summary\n\n本次识别：$paper\n\n库中／本批已有：\n${matches.join('\n')}',
    tone: suspected ? AssistantNoticeTone.amber : AssistantNoticeTone.blue,
    offline: offline,
    actions: [
      TextButton(
        onPressed: onOpenImage,
        child: Text('${onOpenImage == null ? '原图不可用' : '查看原图'} · $source'),
      ),
      if (suspected) TextButton(onPressed: onSkip, child: const Text('跳过此行')),
      if (suspected) TextButton(onPressed: onKeep, child: const Text('此行仍然录入')),
      if (!suspected) const Text('本提示不拦截录入'),
    ],
  );
}
