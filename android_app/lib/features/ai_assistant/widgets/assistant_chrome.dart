import 'package:flutter/material.dart';

import 'assistant_avatar.dart';
import 'assistant_working.dart';
import 'assistant_visual.dart';

class AssistantHeader extends StatelessWidget {
  const AssistantHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
    this.avatar = false,
    this.onHistory,
    this.onSettings,
    this.modeChip,
    this.status,
  });

  /// 对话页副标题位置的连接状态（替代 [subtitle]）。
  final Widget? status;

  /// 对话页标题栏右侧的模式标签。
  final Widget? modeChip;
  final String title;
  final String? subtitle;
  final bool avatar;
  final VoidCallback onBack;
  final VoidCallback? onHistory;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AssistantVisual.surface,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: AssistantVisual.headerHeight,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AssistantVisual.line)),
        ),
        padding: const EdgeInsets.only(right: 4),
        child: Row(
          children: [
            AssistantIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back,
              onPressed: onBack,
            ),
            if (avatar) ...[
              const SizedBox(width: 4),
              const AssistantAvatarImage(size: 34),
            ],
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AssistantVisual.ink,
                    ),
                  ),
                  if (status != null)
                    status!
                  else if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: AssistantVisual.muted,
                      ),
                    ),
                ],
              ),
            ),
            if (modeChip != null) ...[const SizedBox(width: 6), modeChip!],
            if (onHistory != null)
              AssistantIconButton(
                tooltip: '历史会话',
                icon: Icons.history,
                onPressed: onHistory,
              ),
            if (onSettings != null)
              AssistantIconButton(
                tooltip: 'AI 设置',
                icon: Icons.settings_outlined,
                onPressed: onSettings,
              ),
          ],
        ),
      ),
    );
  }
}

/// 对话页连接状态：在线为绿点+绿字，未配置为灰点+灰字。
class AssistantConnectionStatus extends StatelessWidget {
  const AssistantConnectionStatus({
    super.key,
    required this.label,
    required this.online,
  });

  final String label;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final color = online ? AssistantVisual.green : AssistantVisual.quiet;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const ValueKey('connection-dot'),
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: color),
          ),
        ),
      ],
    );
  }
}

class AssistantIconButton extends StatelessWidget {
  const AssistantIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 22,
        color: AssistantVisual.ink.withValues(alpha: 0.73),
      ),
    );
  }
}

enum AssistantTagTone { blue, green, amber, gray, red }

class AssistantTag extends StatelessWidget {
  const AssistantTag(this.text, {super.key, this.tone = AssistantTagTone.blue});

  final String text;
  final AssistantTagTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = switch (tone) {
      AssistantTagTone.blue => (
        AssistantVisual.primary,
        AssistantVisual.blueLight,
      ),
      AssistantTagTone.green => (
        AssistantVisual.green,
        AssistantVisual.greenLight,
      ),
      AssistantTagTone.amber => (
        AssistantVisual.amber,
        AssistantVisual.amberLight,
      ),
      AssistantTagTone.gray => (AssistantVisual.muted, AssistantVisual.soft),
      AssistantTagTone.red => (
        const Color(0xFFC2410C),
        AssistantVisual.redLight,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: colors.$2,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 9, height: 1.5, color: colors.$1),
      ),
    );
  }
}

enum AssistantNoticeTone { blue, amber, green }

class AssistantNotice extends StatelessWidget {
  const AssistantNotice(
    this.text, {
    super.key,
    this.tone = AssistantNoticeTone.blue,
    this.icon = Icons.info_outline,
  });

  final String text;
  final AssistantNoticeTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = switch (tone) {
      AssistantNoticeTone.blue => (
        AssistantVisual.blueText,
        AssistantVisual.blueLight,
      ),
      AssistantNoticeTone.amber => (
        AssistantVisual.amber,
        AssistantVisual.amberLight,
      ),
      AssistantNoticeTone.green => (
        AssistantVisual.green,
        AssistantVisual.greenLight,
      ),
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 13),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.$2,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.$1),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 11, height: 1.9, color: colors.$1),
            ),
          ),
        ],
      ),
    );
  }
}

class AssistantPrimaryButton extends StatelessWidget {
  const AssistantPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AssistantVisual.primary,
          disabledBackgroundColor: AssistantVisual.primary.withValues(
            alpha: 0.44,
          ),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        child: Text(label),
      ),
    );
  }
}

class AssistantSecondaryButton extends StatelessWidget {
  const AssistantSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expanded = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: expanded ? double.infinity : null,
      height: 42,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: AssistantVisual.ink,
          side: const BorderSide(color: AssistantVisual.line),
          backgroundColor: AssistantVisual.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: AssistantVisual.muted),
              const SizedBox(width: 6),
            ],
            Text(label),
          ],
        ),
      ),
    );
  }
}

class AssistantBubble extends StatelessWidget {
  const AssistantBubble({
    super.key,
    required this.text,
    required this.mine,
    this.working = false,
  });

  final String text;
  final bool mine;

  /// 助手正在生成这条回复时，头像显示工作状态。
  final bool working;

  @override
  Widget build(BuildContext context) {
    const big = Radius.circular(18);
    const small = Radius.circular(6);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment:
            mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!mine) ...[
            AssistantWorkingAvatar(size: 32, working: working),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.76,
              ),
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
              decoration: BoxDecoration(
                color: mine ? AssistantVisual.primary : Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: big,
                  topRight: big,
                  bottomLeft: mine ? big : small,
                  bottomRight: mine ? small : big,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: mine ? Colors.white : AssistantVisual.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSend,
    this.enabled = true,
    this.tools = const [],
    this.footnote = '确认当前已展示的最新草稿后才会写入。关闭页面不会取消或重新提交。',
  });

  final String footnote;
  final TextEditingController controller;
  final String hint;
  final VoidCallback? onSend;
  final bool enabled;
  final List<Widget> tools;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AssistantVisual.bg,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tools.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(children: tools),
                ),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AssistantVisual.line),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1A142850),
                      blurRadius: 14,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(14, 6, 7, 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        enabled: enabled,
                        minLines: 1,
                        maxLines: 4,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.8,
                          color: AssistantVisual.ink,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: hint,
                          hintStyle: const TextStyle(
                            fontSize: 12,
                            color: AssistantVisual.quiet,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: Material(
                        color:
                            enabled && onSend != null
                                ? AssistantVisual.primary
                                : AssistantVisual.primary.withValues(
                                  alpha: 0.44,
                                ),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: enabled ? onSend : null,
                          borderRadius: BorderRadius.circular(14),
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(
                              Icons.send,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Text(
                footnote,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 9,
                  color: AssistantVisual.quiet,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AssistantCard extends StatelessWidget {
  const AssistantCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AssistantVisual.surface,
        border: Border.all(color: AssistantVisual.line),
        borderRadius: BorderRadius.circular(AssistantVisual.radius),
      ),
      child: child,
    );
  }
}

Future<T?> showAssistantSheet<T>({
  required BuildContext context,
  required String title,
  required Widget Function(BuildContext sheetContext) body,
  Widget Function(BuildContext sheetContext)? foot,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return AssistantSheet(
        title: title,
        body: body(sheetContext),
        foot: foot?.call(sheetContext),
      );
    },
  );
}

class AssistantSheet extends StatelessWidget {
  const AssistantSheet({
    super.key,
    required this.title,
    required this.body,
    this.foot,
  });

  final String title;
  final Widget body;
  final Widget? foot;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.94;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: AssistantVisual.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(19, 8, 8, 8),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AssistantVisual.line),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AssistantVisual.ink,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: body,
                  ),
                ),
                if (foot != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 23),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: AssistantVisual.line),
                      ),
                    ),
                    child: foot,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
