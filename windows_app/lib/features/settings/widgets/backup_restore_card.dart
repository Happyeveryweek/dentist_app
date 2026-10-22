import 'package:flutter/material.dart';

import '../../../theme/theme_context_extensions.dart';
import 'data_settings_widgets.dart';

class BackupRestoreCard extends StatelessWidget {
  const BackupRestoreCard({
    super.key,
    required this.title,
    required this.limit,
    required this.rules,
    required this.onRestore,
    this.busy = false,
    this.message = '',
    this.report = '',
  });
  final String title;
  final String limit;
  final String rules;
  final VoidCallback? onRestore;
  final bool busy;
  final String message;
  final String report;

  @override
  Widget build(BuildContext context) => DataSettingsCard(
        key: const ValueKey('settings-restore-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DataSettingsHeading(title: '从备份恢复', icon: Icons.restore),
            const SizedBox(height: 24),
            Center(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: context.tokens.mutedBackground,
                  borderRadius:
                      BorderRadius.circular(context.tokens.borderRadius),
                ),
                child: Icon(Icons.restore_page_outlined,
                    size: 32, color: context.tokens.primaryAccent),
              ),
            ),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text('选取备份后，先检查来源与恢复条件。',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 12, color: context.tokens.textMuted)),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.shield_outlined,
                  size: 14, color: context.tokens.primaryAccent),
              const SizedBox(width: 6),
              Flexible(
                child: Text(limit,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: context.tokens.textMuted)),
              ),
            ]),
            const SizedBox(height: 20),
            if (busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
            ],
            OutlinedButton.icon(
              onPressed: onRestore,
              icon: const Icon(Icons.folder_open, size: 17),
              label: Text(busy ? '正在处理…' : '选择备份文件'),
            ),
            DataSettingsDetails(
              title: '恢复前需要了解什么？',
              child: Text(rules,
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.7,
                      color: context.tokens.textMuted)),
            ),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 10),
              DataSettingsNote(message),
            ],
            if (report.isNotEmpty)
              DataSettingsDetails(
                  title: '查看恢复报告',
                  child: SelectableText(report,
                      style: const TextStyle(fontSize: 12))),
          ],
        ),
      );
}
