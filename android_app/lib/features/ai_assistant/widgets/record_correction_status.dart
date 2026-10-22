import 'package:flutter/material.dart';

import 'assistant_visual.dart';

enum RecordCorrectionState { running, done, failed }

/// 某条记录“补充”修改的状态：进行中 / 已更新 / 失败（可重试）。
class RecordCorrectionStatus {
  const RecordCorrectionStatus(this.state, {this.message = '', this.retryText});

  final RecordCorrectionState state;
  final String message;

  /// 失败时用来重试的原补充内容。
  final String? retryText;
}

/// 让被修改的记录留在视口原位：卡片顶部在视口里移动了多少，滚动位置就补多少。
double anchoredScrollOffset({
  required double current,
  required double cardTopBefore,
  required double cardTopAfter,
  required double min,
  required double max,
}) {
  final next = current + (cardTopAfter - cardTopBefore);
  if (next < min) return min;
  if (next > max) return max;
  return next;
}

/// 记录卡片里的补充状态行。
class RecordCorrectionBar extends StatelessWidget {
  const RecordCorrectionBar({
    super.key,
    required this.status,
    this.onRetry,
    this.onDismiss,
  });

  final RecordCorrectionStatus status;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg) = switch (status.state) {
      RecordCorrectionState.running => (
        AssistantVisual.primary,
        AssistantVisual.blueLight,
      ),
      RecordCorrectionState.done => (
        AssistantVisual.green,
        AssistantVisual.greenLight,
      ),
      RecordCorrectionState.failed => (
        const Color(0xFFC62828),
        AssistantVisual.redLight,
      ),
    };
    final text = switch (status.state) {
      RecordCorrectionState.running => '正在按补充修改这条…',
      RecordCorrectionState.done =>
        status.message.isEmpty ? '已更新' : '已更新：${status.message}',
      RecordCorrectionState.failed =>
        status.message.isEmpty ? '修改失败' : '修改失败：${status.message}',
    };
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (status.state == RecordCorrectionState.running)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: fg),
            )
          else
            Icon(
              status.state == RecordCorrectionState.done
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              size: 14,
              color: fg,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 11, color: fg)),
          ),
          if (status.state == RecordCorrectionState.failed && onRetry != null)
            TextButton(
              key: const ValueKey('record-correction-retry'),
              onPressed: onRetry,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text('重试', style: TextStyle(fontSize: 11, color: fg)),
            ),
          if (status.state != RecordCorrectionState.running &&
              onDismiss != null)
            IconButton(
              tooltip: '关闭',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onDismiss,
              icon: Icon(Icons.close_rounded, size: 14, color: fg),
            ),
        ],
      ),
    );
  }
}
