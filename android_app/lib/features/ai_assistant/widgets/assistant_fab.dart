import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_avatar.dart';

const _edgeKey = 'ai_assistant_edge';
const _xKey = 'ai_assistant_fab_x';
const _yKey = 'ai_assistant_fab_y';
const _fabSize = 67.0;
const _margin = 12.0;
// 底部导航栏预留高度。
const _bottomReserve = 88.0;

/// 助手悬浮按钮：可在安全区内任意拖动，松手后吸附到最近的左/右边，
/// 位置按屏幕比例保存（旋转、尺寸变化后仍在相对位置）。轻点打开助手。
class AssistantFab extends StatefulWidget {
  const AssistantFab({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  State<AssistantFab> createState() => _AssistantFabState();
}

class _AssistantFabState extends State<AssistantFab> {
  /// 水平位置比例，0 = 左边，1 = 右边。
  double _fx = 1;

  /// 垂直位置比例，0 = 安全区顶部，1 = 底部。
  double _fy = 1;

  /// 拖动中的实际像素位置；为 null 时按比例计算。
  Offset? _drag;

  @override
  void initState() {
    super.initState();
    _load();
    AssistantAvatarSelection.instance.ensureLoaded();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _fx =
          prefs.getDouble(_xKey) ??
          (prefs.getString(_edgeKey) == 'left' ? 0 : 1);
      _fy = prefs.getDouble(_yKey) ?? 1;
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_xKey, _fx);
    await prefs.setDouble(_yKey, _fy);
    await prefs.setString(_edgeKey, _fx < 0.5 ? 'left' : 'right');
  }

  Rect _bounds(MediaQueryData media) {
    final pad = media.viewPadding;
    final left = pad.left + _margin;
    final top = pad.top + 8;
    final right = media.size.width - pad.right - _margin - _fabSize;
    final bottom =
        media.size.height -
        _bottomReserve -
        pad.bottom -
        media.viewInsets.bottom -
        _fabSize;
    return Rect.fromLTRB(
      left,
      top,
      right < left ? left : right,
      bottom < top ? top : bottom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final area = _bounds(media);
    final pos =
        _drag ??
        Offset(
          area.left + area.width * _fx,
          area.top + area.height * _fy.clamp(0.0, 1.0),
        );
    final dragging = _drag != null;
    final reduced = media.disableAnimations;
    return AnimatedPositioned(
      duration:
          dragging || reduced
              ? Duration.zero
              : const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      left: pos.dx,
      top: pos.dy,
      child: GestureDetector(
        // 平移手势自带触摸阈值（kTouchSlop），小于阈值的轻点仍算 onTap。
        onTap: widget.onOpen,
        onPanStart: (_) => setState(() => _drag = pos),
        onPanUpdate: (details) {
          final next = (_drag ?? pos) + details.delta;
          setState(() {
            _drag = Offset(
              next.dx.clamp(area.left, area.right),
              next.dy.clamp(area.top, area.bottom),
            );
          });
        },
        onPanEnd: (_) {
          final at = _drag ?? pos;
          setState(() {
            _fx = at.dx + _fabSize / 2 < media.size.width / 2 ? 0 : 1;
            _fy =
                area.height <= 0
                    ? 0
                    : ((at.dy - area.top) / area.height).clamp(0.0, 1.0);
            _drag = null;
          });
          _save();
        },
        onPanCancel: () => setState(() => _drag = null),
        child: const Material(
          type: MaterialType.transparency,
          child: AssistantAvatarImage(size: _fabSize),
        ),
      ),
    );
  }
}
