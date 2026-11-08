import 'package:flutter/material.dart';

/// 为每个提示保留独立的遍历锚点，避免列表合并语义时丢失浮层关联。
class DesktopTooltip extends StatelessWidget {
  const DesktopTooltip({
    super.key,
    required this.message,
    required this.child,
  });

  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        child: Tooltip(message: message, child: child),
      );
}
