import 'package:flutter/material.dart';

import 'assistant_chrome.dart';
import 'assistant_visual.dart';

/// 判重结论默认简略展示，原始识别内容与匹配证据按需展开。
class DuplicateNoticeCard extends StatelessWidget {
  const DuplicateNoticeCard({
    super.key,
    required this.title,
    required this.summary,
    required this.details,
    required this.actions,
    this.source = '',
    this.tone = AssistantNoticeTone.amber,
    this.offline = false,
  });

  final String title, source, summary, details;
  final List<Widget> actions;
  final AssistantNoticeTone tone;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final (foreground, background) = switch (tone) {
      AssistantNoticeTone.amber => (
        AssistantVisual.amber,
        AssistantVisual.amberLight,
      ),
      AssistantNoticeTone.blue => (
        AssistantVisual.blueText,
        AssistantVisual.blueLight,
      ),
      AssistantNoticeTone.green => (
        AssistantVisual.green,
        AssistantVisual.greenLight,
      ),
    };
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AssistantVisual.radius),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: background,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              shape: shape,
              collapsedShape: shape,
              iconColor: foreground,
              collapsedIconColor: foreground,
              title: Column(
                key: const ValueKey('duplicate-details-toggle'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                  if (source.isNotEmpty)
                    Text(
                      source,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: foreground),
                    ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: foreground,
                  ),
                ),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    details,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.7,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
            if (offline)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '当前离线，仅核对本地已知记录。',
                  style: TextStyle(fontSize: 11, color: foreground),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
