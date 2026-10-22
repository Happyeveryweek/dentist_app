import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'assistant_avatar.dart';
import 'assistant_visual.dart';

/// 回复中的头像：工作时外圈柔和呼吸、右下角三点轮流亮起；
/// 空闲时与普通头像一致。“减少动画”或测试关闭待机动画时只显示静态圈。
class AssistantWorkingAvatar extends StatefulWidget {
  const AssistantWorkingAvatar({
    super.key,
    required this.size,
    required this.working,
  });

  final double size;
  final bool working;

  @override
  State<AssistantWorkingAvatar> createState() => _AssistantWorkingAvatarState();
}

class _AssistantWorkingAvatarState extends State<AssistantWorkingAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        AnimatedAssistantAvatar.debugDisableIdle;
    _sync();
  }

  int _celebrate = 0;

  @override
  void didUpdateWidget(AssistantWorkingAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 一次处理结束：开心眯眼一下。
    if (oldWidget.working && !widget.working) {
      _celebrate = DateTime.now().millisecondsSinceEpoch;
    }
    _sync();
  }

  void _sync() {
    if (widget.working && !_reduced) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final avatar = AssistantAvatarImage(
      size: size,
      talking: widget.working,
      celebrate: _celebrate,
    );
    if (!widget.working) return avatar;
    return Semantics(
      label: '助手正在处理',
      child: SizedBox(
        width: size,
        height: size,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, child) {
            final t = _reduced ? 0.5 : _ctrl.value;
            final pulse = 0.5 - 0.5 * math.cos(2 * math.pi * t);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AssistantVisual.primary.withValues(
                          alpha: 0.25 + 0.35 * pulse,
                        ),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                child!,
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: TypingDots(progress: t, dot: size * 0.12),
                ),
              ],
            );
          },
          child: avatar,
        ),
      ),
    );
  }
}

/// 三个小点轮流变亮，表示“正在输入/处理”。progress 为 0–1 的循环进度。
class TypingDots extends StatelessWidget {
  const TypingDots({super.key, required this.progress, this.dot = 3.5});

  final double progress;
  final double dot;

  @override
  Widget build(BuildContext context) {
    final d = dot.clamp(2.5, 5.0);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: d * 0.8, vertical: d * 0.6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(d * 2),
        border: Border.all(color: AssistantVisual.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: d * 0.5),
            Container(
              width: d,
              height: d,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AssistantVisual.primary.withValues(
                  alpha: _alpha(progress, i),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static double _alpha(double t, int i) {
    final phase = (t * 3 - i) % 3;
    return phase < 1 ? 0.35 + 0.6 * math.sin(phase * math.pi) : 0.35;
  }
}
