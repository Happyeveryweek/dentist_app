import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_visual.dart';

/// 分层头像的一个局部图层：图片 + 在底图里的位置（相对底图边长的比例）。
class AvatarPart {
  const AvatarPart(this.asset, this.left, this.top, this.width, this.height);

  final String asset;
  final double left, top, width, height;
}

/// 分层头像：底图（睁眼、张嘴）+ 眨眼／眯眼／说话嘴型局部图层，逐像素对齐。
class AvatarLayers {
  const AvatarLayers({
    required this.eyesClosed,
    required this.eyesHappy,
    required this.mouthHalf,
    required this.mouthClosed,
  });

  final AvatarPart eyesClosed;
  final AvatarPart eyesHappy;
  final AvatarPart mouthHalf;
  final AvatarPart mouthClosed;

  List<AvatarPart> get all => [eyesClosed, eyesHappy, mouthHalf, mouthClosed];
}

/// 牙宝（3D 黏土风）图层位置：由 tool/ai_avatar_layers.py 从 512×512 底图生成，勿手改。
const toothClayLayers = AvatarLayers(
  eyesClosed: AvatarPart(
    'assets/images/ai_clay_tooth_eyes_closed.webp',
    0.33203125,
    0.33984375,
    0.359375,
    0.14453125,
  ),
  eyesHappy: AvatarPart(
    'assets/images/ai_clay_tooth_eyes_happy.webp',
    0.33203125,
    0.33984375,
    0.359375,
    0.14453125,
  ),
  mouthHalf: AvatarPart(
    'assets/images/ai_clay_tooth_mouth_half.webp',
    0.435546875,
    0.439453125,
    0.15625,
    0.1171875,
  ),
  mouthClosed: AvatarPart(
    'assets/images/ai_clay_tooth_mouth_closed.webp',
    0.435546875,
    0.439453125,
    0.15625,
    0.1171875,
  ),
);

/// 由 tool/ai_avatar_layers_animals.py 生成，勿手改。
const dogClayLayers = AvatarLayers(
  eyesClosed: AvatarPart(
    'assets/images/ai_clay_dog_eyes_closed.webp',
    0.3203125,
    0.263671875,
    0.365234375,
    0.154296875,
  ),
  eyesHappy: AvatarPart(
    'assets/images/ai_clay_dog_eyes_happy.webp',
    0.3203125,
    0.263671875,
    0.365234375,
    0.154296875,
  ),
  mouthHalf: AvatarPart(
    'assets/images/ai_clay_dog_mouth_half.webp',
    0.419921875,
    0.4453125,
    0.17578125,
    0.11328125,
  ),
  mouthClosed: AvatarPart(
    'assets/images/ai_clay_dog_mouth_closed.webp',
    0.419921875,
    0.4453125,
    0.17578125,
    0.11328125,
  ),
);

/// 由 tool/ai_avatar_layers_animals.py 生成，勿手改。
const dragonClayLayers = AvatarLayers(
  eyesClosed: AvatarPart(
    'assets/images/ai_clay_dragon_eyes_closed.webp',
    0.29296875,
    0.248046875,
    0.400390625,
    0.181640625,
  ),
  eyesHappy: AvatarPart(
    'assets/images/ai_clay_dragon_eyes_happy.webp',
    0.29296875,
    0.248046875,
    0.400390625,
    0.181640625,
  ),
  mouthHalf: AvatarPart(
    'assets/images/ai_clay_dragon_mouth_half.webp',
    0.408203125,
    0.431640625,
    0.177734375,
    0.095703125,
  ),
  mouthClosed: AvatarPart(
    'assets/images/ai_clay_dragon_mouth_closed.webp',
    0.408203125,
    0.431640625,
    0.177734375,
    0.095703125,
  ),
);

/// 由 tool/ai_avatar_layers_animals.py 生成，勿手改。
const snakeClayLayers = AvatarLayers(
  eyesClosed: AvatarPart(
    'assets/images/ai_clay_snake_eyes_closed.webp',
    0.2734375,
    0.158203125,
    0.392578125,
    0.177734375,
  ),
  eyesHappy: AvatarPart(
    'assets/images/ai_clay_snake_eyes_happy.webp',
    0.2734375,
    0.158203125,
    0.392578125,
    0.177734375,
  ),
  mouthHalf: AvatarPart(
    'assets/images/ai_clay_snake_mouth_half.webp',
    0.375,
    0.361328125,
    0.15234375,
    0.076171875,
  ),
  mouthClosed: AvatarPart(
    'assets/images/ai_clay_snake_mouth_closed.webp',
    0.375,
    0.361328125,
    0.15234375,
    0.076171875,
  ),
);

/// 由 tool/ai_avatar_layers_animals.py 生成，勿手改。
const sheepClayLayers = AvatarLayers(
  eyesClosed: AvatarPart(
    'assets/images/ai_clay_sheep_eyes_closed.webp',
    0.31640625,
    0.326171875,
    0.37109375,
    0.15625,
  ),
  eyesHappy: AvatarPart(
    'assets/images/ai_clay_sheep_eyes_happy.webp',
    0.31640625,
    0.326171875,
    0.37109375,
    0.15625,
  ),
  mouthHalf: AvatarPart(
    'assets/images/ai_clay_sheep_mouth_half.webp',
    0.447265625,
    0.47265625,
    0.119140625,
    0.07421875,
  ),
  mouthClosed: AvatarPart(
    'assets/images/ai_clay_sheep_mouth_closed.webp',
    0.447265625,
    0.47265625,
    0.119140625,
    0.07421875,
  ),
);

class AssistantAvatarChoice {
  const AssistantAvatarChoice({
    required this.id,
    required this.asset,
    required this.label,
    this.layers,
  });

  final String id;
  final String asset;
  final String label;

  /// 有值时用分层动画（眨眼、眯眼、说话嘴型）；否则沿用整图 + _blink 帧。
  final AvatarLayers? layers;

  /// 闭眼帧（眨眼时切换）。
  String get blinkAsset => asset.replaceFirst('.png', '_blink.png');
}

const assistantAvatars = <AssistantAvatarChoice>[
  AssistantAvatarChoice(
    id: 'tooth',
    asset: 'assets/images/ai_clay_tooth.webp',
    label: '牙宝',
    layers: toothClayLayers,
  ),
  AssistantAvatarChoice(
    id: 'puppy',
    asset: 'assets/images/ai_clay_dog.webp',
    label: '小狗',
    layers: dogClayLayers,
  ),
  AssistantAvatarChoice(
    id: 'dragon',
    asset: 'assets/images/ai_clay_dragon.webp',
    label: '小龙',
    layers: dragonClayLayers,
  ),
  AssistantAvatarChoice(
    id: 'snake',
    asset: 'assets/images/ai_clay_snake.webp',
    label: '小蛇',
    layers: snakeClayLayers,
  ),
  AssistantAvatarChoice(
    id: 'lamb',
    asset: 'assets/images/ai_clay_sheep.webp',
    label: '小羊',
    layers: sheepClayLayers,
  ),
];

class AssistantAvatarSelection extends ChangeNotifier {
  AssistantAvatarSelection._();

  static final instance = AssistantAvatarSelection._();
  static const prefKey = 'ai_assistant_avatar';

  String _id = assistantAvatars.first.id;
  Future<void>? _loading;

  String get id => _id;

  AssistantAvatarChoice get current => assistantAvatars.firstWhere(
    (item) => item.id == _id,
    orElse: () => assistantAvatars.first,
  );

  Future<void> ensureLoaded() {
    return _loading ??= _read();
  }

  Future<void> _read() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(prefKey);
    if (assistantAvatars.any((item) => item.id == stored)) {
      _id = stored!;
      notifyListeners();
    }
  }

  Future<void> select(String next) async {
    if (!assistantAvatars.any((item) => item.id == next) || next == _id) return;
    _id = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefKey, next);
  }
}

class AssistantAvatarPicker extends StatelessWidget {
  const AssistantAvatarPicker({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AssistantAvatarSelection.instance,
      builder: (context, _) {
        final current = AssistantAvatarSelection.instance.id;
        return LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            // 5 个排成一行，不留空格。
            final columns = assistantAvatars.length;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final choice in assistantAvatars)
                  SizedBox(
                    width: width,
                    child: _AvatarTile(
                      choice: choice,
                      selected: choice.id == current,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _AvatarTile extends StatefulWidget {
  const _AvatarTile({required this.choice, required this.selected});

  final AssistantAvatarChoice choice;
  final bool selected;

  @override
  State<_AvatarTile> createState() => _AvatarTileState();
}

class _AvatarTileState extends State<_AvatarTile> {
  final _avatar = GlobalKey<AnimatedAssistantAvatarState>();

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return Material(
      color: selected ? AssistantVisual.blueLight : AssistantVisual.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? AssistantVisual.primary : AssistantVisual.line,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          _avatar.currentState?.bounce();
          AssistantAvatarSelection.instance.select(widget.choice.id);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
          child: Column(
            children: [
              AnimatedAssistantAvatar(
                key: _avatar,
                choice: widget.choice,
                size: 48,
                selected: selected,
              ),
              const SizedBox(height: 4),
              Text(
                widget.choice.label,
                style: TextStyle(
                  fontSize: 11,
                  color:
                      selected ? AssistantVisual.primary : AssistantVisual.ink,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 当前选中的助手头像（聊天头部、气泡、悬浮按钮共用），带待机动画。
class AssistantAvatarImage extends StatelessWidget {
  const AssistantAvatarImage({
    super.key,
    required this.size,
    this.talking = false,
    this.celebrate = 0,
  });

  final double size;

  /// 回复中：分层头像会动嘴。
  final bool talking;

  /// 开心眯眼的触发时刻（毫秒时间戳，0 表示没有），例如一次回复完成。
  final int celebrate;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AssistantAvatarSelection.instance,
      builder: (context, _) {
        final choice = AssistantAvatarSelection.instance.current;
        return AnimatedAssistantAvatar(
          key: ValueKey(choice.id),
          choice: choice,
          size: size,
          talking: talking,
          celebrate: celebrate,
        );
      },
    );
  }
}

/// 像素吉祥物的程序化动画：每个角色有自己的待机动作，相位错开；
/// 点击时挤压回弹并冒出闪光；选中时有脉冲光圈。
/// 系统开启“减少动画”时只显示静态图（选中光圈保留为静态）。
class AnimatedAssistantAvatar extends StatefulWidget {
  const AnimatedAssistantAvatar({
    super.key,
    required this.choice,
    required this.size,
    this.selected = false,
    this.talking = false,
    this.celebrate = 0,
  });

  final AssistantAvatarChoice choice;
  final double size;
  final bool selected;

  /// 说话嘴型（仅分层头像）。
  final bool talking;

  /// 开心眯眼触发时刻（毫秒时间戳），之后约 1.2 秒眯眼（仅分层头像）。
  final int celebrate;

  /// 测试里可关掉无限循环，避免 pumpAndSettle 等不到结束。
  static bool debugDisableIdle = false;

  @override
  State<AnimatedAssistantAvatar> createState() =>
      AnimatedAssistantAvatarState();
}

class AnimatedAssistantAvatarState extends State<AnimatedAssistantAvatar>
    with SingleTickerProviderStateMixin {
  static const _tapMs = 420.0;
  static const _gestureMs = 600.0;

  // 呼吸周期 3.5–4 秒，每个头像略有不同，避免同步。
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 3500 + math.Random().nextInt(500)),
  );
  DateTime? _tapAt;
  DateTime? _gestureAt;
  Timer? _gestureTimer;
  bool _reduced = false;
  bool _eyesClosed = false;
  Timer? _blinkTimer;
  final _rand = math.Random();

  double get _phase {
    const order = ['tooth', 'puppy', 'dragon', 'snake', 'lamb'];
    final i = order.indexOf(widget.choice.id);
    return (i < 0 ? 0 : i) * 0.23;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        AnimatedAssistantAvatar.debugDisableIdle;
    final layers = widget.choice.layers;
    if (layers == null) {
      precacheImage(AssetImage(widget.choice.blinkAsset), context);
    } else {
      for (final part in layers.all) {
        precacheImage(AssetImage(part.asset), context);
      }
    }
    if (_reduced) {
      _ctrl.stop();
      _blinkTimer?.cancel();
      _blinkTimer = null;
      _gestureTimer?.cancel();
      _gestureTimer = null;
      _eyesClosed = false;
    } else {
      if (!_ctrl.isAnimating) _ctrl.repeat();
      if (_blinkTimer == null) _scheduleBlink();
      if (_gestureTimer == null) _scheduleGesture();
    }
  }

  /// 每 10–15 秒随机做一次约 600ms 的小动作，所有角色规则相同。
  void _scheduleGesture() {
    final wait = 10000 + _rand.nextInt(5000);
    _gestureTimer = Timer(Duration(milliseconds: wait), () {
      if (!mounted || _reduced) return;
      _gestureAt = DateTime.now();
      _scheduleGesture();
    });
  }

  /// 3–6 秒随机眨眼一次，约 1/4 概率连眨两下；每个头像各自随机，不会同步。
  void _scheduleBlink() {
    final wait = 3000 + _rand.nextInt(3000);
    _blinkTimer = Timer(Duration(milliseconds: wait), () async {
      await _blinkOnce();
      if (mounted && _rand.nextDouble() < 0.25) {
        await Future<void>.delayed(const Duration(milliseconds: 110));
        await _blinkOnce();
      }
      if (mounted && !_reduced) _scheduleBlink();
    });
  }

  Future<void> _blinkOnce() async {
    if (!mounted) return;
    setState(() => _eyesClosed = true);
    await Future<void>.delayed(Duration(milliseconds: 120 + _rand.nextInt(41)));
    if (mounted) setState(() => _eyesClosed = false);
  }

  DateTime? _happyUntil;
  final DateTime _born = DateTime.now();

  @override
  void initState() {
    super.initState();
    _celebrateFrom(widget.celebrate);
  }

  @override
  void didUpdateWidget(AnimatedAssistantAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.celebrate != oldWidget.celebrate) {
      _celebrateFrom(widget.celebrate);
    }
  }

  /// celebrate 是触发时刻（毫秒时间戳）；重建或重新挂载时只在 1.2 秒内生效。
  void _celebrateFrom(int at) {
    if (at <= 0) return;
    final until = DateTime.fromMillisecondsSinceEpoch(
      at,
    ).add(const Duration(milliseconds: 1200));
    if (until.isAfter(DateTime.now())) _happyUntil = until;
  }

  bool get _happy {
    if (_reduced) return false;
    final until = _happyUntil;
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _happyUntil = null;
      return false;
    }
    return true;
  }

  /// 说话嘴型：开 → 半 → 合 → 半，每帧约 110ms，夹一点随机停顿。
  AvatarPart? _mouth(AvatarLayers layers) {
    if (!widget.talking || _reduced) return null;
    final ms = DateTime.now().difference(_born).inMilliseconds;
    return switch (talkingMouthFrame(ms)) {
      0 => null, // 底图本身就是张嘴
      1 => layers.mouthHalf,
      _ => layers.mouthClosed,
    };
  }

  Widget _layered(AvatarLayers layers, double size) {
    Widget part(AvatarPart p) => Positioned(
      left: p.left * size,
      top: p.top * size,
      width: p.width * size,
      height: p.height * size,
      child: Image.asset(
        p.asset,
        fit: BoxFit.fill,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      ),
    );
    final eyes =
        _happy
            ? layers.eyesHappy
            : _eyesClosed
            ? layers.eyesClosed
            : null;
    final mouth = _mouth(layers);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              widget.choice.asset,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (eyes != null) part(eyes),
          if (mouth != null) part(mouth),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _gestureTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void bounce() {
    if (_reduced) return;
    _tapAt = DateTime.now();
  }

  double _tapProgress() {
    final at = _tapAt;
    if (at == null) return 1;
    final p = DateTime.now().difference(at).inMilliseconds / _tapMs;
    if (p >= 1) _tapAt = null;
    return p.clamp(0.0, 1.0);
  }

  double _gestureProgress() {
    final at = _gestureAt;
    if (at == null) return 1;
    final p = DateTime.now().difference(at).inMilliseconds / _gestureMs;
    if (p >= 1) _gestureAt = null;
    return p.clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final layers = widget.choice.layers;
    final Widget image =
        layers != null
            ? _layered(layers, size)
            : Image.asset(
              _eyesClosed ? widget.choice.blinkAsset : widget.choice.asset,
              width: size,
              height: size,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.none,
            );
    if (_reduced) {
      return SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _AvatarFxPainter(
            glow: widget.selected ? 0.6 : 0,
            sparkle: 1,
          ),
          child: image,
        ),
      );
    }
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: AnimatedBuilder(
          animation: _ctrl,
          child: layers == null ? image : null,
          builder: (context, cached) {
            // 分层头像的嘴型随时间变化，每帧重建；整图头像复用缓存子树。
            final child = cached ?? _layered(layers!, size);
            final t = (_ctrl.value + _phase) % 1.0;
            final m = _idle(widget.choice.id, t, _gestureProgress(), size);
            final p = _tapProgress();
            // 点击：一次轻微回弹。
            final bump = p < 1 ? math.sin(p * math.pi) : 0.0;
            final tap = bump * 0.06;
            final jump = -bump * size * 0.05;
            final glow =
                widget.selected
                    ? 0.55 + 0.45 * math.sin(2 * math.pi * _ctrl.value)
                    : 0.0;
            return CustomPaint(
              painter: _AvatarFxPainter(glow: glow, sparkle: p),
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform:
                    Matrix4.identity()
                      ..translateByDouble(m.dx, m.dy + jump, 0, 1)
                      ..rotateZ(m.rotate)
                      ..scaleByDouble(
                        m.scale * m.sx * (1 + tap),
                        m.scale * m.sy * (1 - tap),
                        1,
                        1,
                      ),
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 说话嘴型帧：0 张嘴（底图）、1 半张、2 闭嘴。每帧约 110ms，
/// 开 → 半 → 合 → 半 循环，夹少量停在张嘴的帧，节奏不机械。
int talkingMouthFrame(int elapsedMs) {
  final step = elapsedMs ~/ 110;
  if ((step * 2654435761) % 7 == 0) return 0;
  return switch (step % 4) {
    0 => 0,
    2 => 2,
    _ => 1,
  };
}

class _Motion {
  const _Motion(
    this.dx,
    this.dy,
    this.rotate,
    this.scale, [
    this.sx = 1,
    this.sy = 1,
  ]);
  final double dx, dy, rotate, scale, sx, sy;
}

/// 统一的克制待机：缓慢呼吸（1.0–1.025）+ 约 2px 漂浮。
/// g 是偶发小动作进度（1 表示没有），角色只在这 600ms 里有一点个性。
_Motion _idle(String id, double t, double g, double size) {
  final k = (size / 64).clamp(0.6, 1.6);
  final a = 2 * math.pi * t;
  final breathe = 1.0 + 0.0125 * (1 - math.cos(a));
  final float = -(1 - math.cos(a)) * 1.0 * k;
  if (g >= 1) return _Motion(0, float, 0, breathe);
  final e = math.sin(g * math.pi); // 0→1→0
  final w = math.sin(g * 2 * math.pi); // 一来一回
  switch (id) {
    case 'puppy': // 歪一下头
      return _Motion(0, float, w * 0.08, breathe);
    case 'dragon': // 轻轻侧摆
      return _Motion(w * 2 * k, float, w * 0.05, breathe);
    case 'snake': // 扭一下
      return _Motion(
        w * 2.5 * k,
        float,
        -w * 0.05,
        breathe,
        1 + e * 0.02,
        1 - e * 0.02,
      );
    case 'lamb': // 轻跳一下
      return _Motion(0, float - e * 4 * k, 0, breathe);
    default: // 牙宝：晃一下
      return _Motion(0, float, w * 0.07, breathe);
  }
}

/// 选中光圈（脉冲）与点击闪光。
class _AvatarFxPainter extends CustomPainter {
  _AvatarFxPainter({required this.glow, required this.sparkle});

  final double glow; // 0 不画
  final double sparkle; // 点击进度，1 表示结束

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    if (glow > 0) {
      canvas.drawCircle(
        c,
        r * (0.86 + 0.08 * glow),
        Paint()
          ..color = AssistantVisual.primary.withValues(
            alpha: 0.10 + 0.14 * glow,
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.18),
      );
      canvas.drawCircle(
        c,
        r * (0.92 + 0.10 * glow),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = AssistantVisual.primary.withValues(
            alpha: 0.25 + 0.4 * glow,
          ),
      );
    }
    if (sparkle < 1) {
      final fade = 1 - sparkle;
      final paint =
          Paint()..color = const Color(0xFFFFC94D).withValues(alpha: fade);
      for (var i = 0; i < 6; i++) {
        final ang = i * math.pi / 3 - math.pi / 2;
        final dist = r * (0.55 + 0.6 * sparkle);
        final p = c + Offset(math.cos(ang), math.sin(ang)) * dist;
        final s = r * 0.12 * fade + 1;
        final path =
            Path()
              ..moveTo(p.dx, p.dy - s)
              ..lineTo(p.dx + s * 0.3, p.dy - s * 0.3)
              ..lineTo(p.dx + s, p.dy)
              ..lineTo(p.dx + s * 0.3, p.dy + s * 0.3)
              ..lineTo(p.dx, p.dy + s)
              ..lineTo(p.dx - s * 0.3, p.dy + s * 0.3)
              ..lineTo(p.dx - s, p.dy)
              ..lineTo(p.dx - s * 0.3, p.dy - s * 0.3)
              ..close();
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_AvatarFxPainter old) =>
      old.glow != glow || old.sparkle != sparkle;
}
