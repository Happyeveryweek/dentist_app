import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:intl/intl.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../models/backup_log.dart';
import '../../../services/data_sync/database_targets.dart';
import '../../../widgets/success_toast.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 备份日志对话框
class BackupLogDialog extends StatelessWidget {
  /// 显示备份日志对话框
  static Future<void> show(BuildContext context) async {
    // 获取备份日志
    final logs = await BackupLog.getLogs();

    if (!context.mounted) return;

    if (logs.isEmpty) {
      AppToastManager.showInfo(
        context,
        message: '暂无备份日志记录',
      );
      return;
    }

    // 按时间倒序排序
    logs.sort((a, b) => b.backupDate.compareTo(a.backupDate));

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) => BackupLogDialog(logs: logs),
    );
  }

  final List<BackupLog> logs;

  const BackupLogDialog({super.key, required this.logs});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final succeeded = logs.where((log) => log.success).length;
    return ThemedDialogShell(
      width: 680,
      maxHeight: 640,
      header: ThemedDialogHeader(
        icon: Icons.history_rounded,
        title: '备份日志',
        subtitle: '按备份时间倒序显示',
        badge: '${logs.length} 条',
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '共 ${logs.length} 条 · 成功 $succeeded 条 · 失败 ${logs.length - succeeded} 条',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: tokens.textMuted),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.separated(
                itemCount: logs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) =>
                    _buildLog(context, logs[index]),
              ),
            ),
          ],
        ),
      ),
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        child: Row(
          children: [
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: tokens.error),
              onPressed: () => _clearLogs(context),
              icon: const Icon(Icons.delete_outline_rounded, size: 17),
              label: const Text('清空日志'),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back_rounded, size: 17),
              label: const Text('返回'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLog(BuildContext context, BackupLog log) {
    final tokens = context.tokens;
    final statusColor = log.success ? tokens.success : tokens.error;
    final target = log.target == null
        ? '历史记录'
        : BackupTarget.parse(log.target)?.label ?? log.target ?? '';
    return Container(
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                        log.success
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                        color: statusColor,
                        size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        DateFormat('yyyy-MM-dd HH:mm:ss')
                            .format(log.backupDate),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.colors.onSurface),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(log.success ? '成功' : '失败',
                          style: TextStyle(fontSize: 11, color: statusColor)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '$target · ${log.trigger == 'automatic' ? '自动备份' : '手动备份'}',
                  style: TextStyle(fontSize: 12, color: tokens.textMuted),
                ),
                if (log.backupPath.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.insert_drive_file_outlined,
                          size: 16, color: tokens.primaryAccent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Tooltip(
                          message: log.backupPath,
                          child: Text(path.windows.basename(log.backupPath),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.colors.onSurface)),
                        ),
                      ),
                      IconButton(
                        tooltip: '复制备份路径',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        onPressed: () async {
                          await Clipboard.setData(
                              ClipboardData(text: log.backupPath));
                          if (context.mounted) {
                            AppToastManager.showInfo(context,
                                message: '备份路径已复制');
                          }
                        },
                      ),
                    ],
                  ),
                ],
                if (!log.success) ...[
                  const SizedBox(height: 6),
                  Text(log.errorMessage ?? '未知错误',
                      style: TextStyle(fontSize: 12, color: tokens.error)),
                ],
              ],
            ),
          ),
          ExpansionTile(
            title: Text('查看详情',
                style: TextStyle(fontSize: 12, color: tokens.primaryAccent)),
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            dense: true,
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(
                  [
                    if (log.backupPath.isNotEmpty) '备份路径：${log.backupPath}',
                    if (log.batchId != null) '批次：${log.batchId}',
                    if (log.identity != null) '对象：${log.identity}',
                  ].join('\n'),
                  style: TextStyle(
                      fontSize: 12, height: 1.6, color: tokens.textMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _clearLogs(BuildContext context) async {
    final confirmed = await DeleteConfirmDialogManager.show(
      context,
      title: '确认清空',
      message: '确定要清空所有备份日志记录吗？此操作不可恢复。',
      confirmText: '确定清空',
    );
    if (!confirmed || !context.mounted) return;
    final success = await BackupLog.clearAllLogs();
    if (!context.mounted) return;
    if (success) {
      Navigator.pop(context);
      AppToastManager.showSuccess(context, message: '备份日志已清空');
    } else {
      AppToastManager.showError(context, message: '清空日志失败，请重试');
    }
  }
}
