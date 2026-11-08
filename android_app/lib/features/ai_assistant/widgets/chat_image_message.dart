import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ai_session_store.dart';
import 'assistant_visual.dart';

typedef ChatImageLoader = Future<List<int>> Function(AiSessionImage image);

/// 用户发出的图片消息：右对齐的缩略图，点开全屏查看。
/// 图片文件不在本机（被清理或换了设备）时显示占位，不报错。
class ChatImageMessage extends StatelessWidget {
  const ChatImageMessage({super.key, required this.images, required this.load});

  final List<AiSessionImage> images;
  final ChatImageLoader load;

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 48),
      child: Align(
        alignment: Alignment.centerRight,
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < images.length; i++)
              _ChatThumb(
                key: ValueKey('chat-image-${images[i].sha256}'),
                image: images[i],
                load: load,
                onOpen:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        fullscreenDialog: true,
                        builder:
                            (_) => ChatImageViewer(
                              images: images,
                              initial: i,
                              load: load,
                            ),
                      ),
                    ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChatThumb extends StatefulWidget {
  const _ChatThumb({
    super.key,
    required this.image,
    required this.load,
    required this.onOpen,
  });

  final AiSessionImage image;
  final ChatImageLoader load;
  final VoidCallback onOpen;

  @override
  State<_ChatThumb> createState() => _ChatThumbState();
}

class _ChatThumbState extends State<_ChatThumb> {
  late Future<Uint8List?> _bytes = _read(widget.load, widget.image);

  @override
  void didUpdateWidget(_ChatThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.sha256 != widget.image.sha256) {
      _bytes = _read(widget.load, widget.image);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AssistantVisual.blueLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AssistantVisual.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpen,
        child: SizedBox(
          width: 92,
          height: 92,
          child: FutureBuilder<Uint8List?>(
            future: _bytes,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox.shrink();
              }
              final bytes = snapshot.data;
              if (bytes == null) return const _MissingImage(compact: true);
              return Image.memory(
                bytes,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                cacheWidth: 276,
                errorBuilder:
                    (_, __, ___) => const _MissingImage(compact: true),
              );
            },
          ),
        ),
      ),
    );
  }
}

Future<Uint8List?> _read(ChatImageLoader load, AiSessionImage image) async {
  try {
    return Uint8List.fromList(await load(image));
  } catch (_) {
    return null;
  }
}

class _MissingImage extends StatelessWidget {
  const _MissingImage({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.broken_image_outlined,
            size: compact ? 22 : 40,
            color: compact ? AssistantVisual.muted : Colors.white70,
          ),
          const SizedBox(height: 4),
          Text(
            '图片已不在本机',
            style: TextStyle(
              fontSize: compact ? 9 : 13,
              color: compact ? AssistantVisual.muted : Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

/// 全屏看图：左右滑动、双指缩放及方向校正；仅记住查看方向，不改照片字节。
class ChatImageViewer extends StatefulWidget {
  const ChatImageViewer({
    super.key,
    required this.images,
    required this.initial,
    required this.load,
    this.sourceLabel,
  });

  final List<AiSessionImage> images;
  final int initial;
  final ChatImageLoader load;
  final String? sourceLabel;

  @override
  State<ChatImageViewer> createState() => _ChatImageViewerState();
}

class _ChatImageViewerState extends State<ChatImageViewer> {
  static const _rotationPreferencePrefix = 'ai_assistant.image_rotation.';
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  final _bytes = <String, Future<Uint8List?>>{};
  final _turns = <String, int>{};
  SharedPreferences? _preferences;
  bool _directionsReady = false;
  bool _savingDirection = false;

  @override
  void initState() {
    super.initState();
    _restoreDirections();
  }

  Future<void> _restoreDirections() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted) return;
      for (final image in widget.images) {
        final value = preferences.get(
          '$_rotationPreferencePrefix${image.sha256}',
        );
        _turns[image.sha256] =
            value is int && value >= 0 && value < 4 ? value : 0;
      }
      setState(() {
        _preferences = preferences;
        _directionsReady = true;
      });
    } on Exception {
      // 查看偏好不可用时仍可打开原图；旋转保存时再明确提示无法记住方向。
      if (mounted) setState(() => _directionsReady = true);
    }
  }

  Future<void> _rotate(int value, {bool reset = false}) async {
    if (!_directionsReady || _savingDirection) return;
    final image = widget.images[_index];
    final turns = reset ? 0 : ((_turns[image.sha256] ?? 0) + value) % 4;
    setState(() {
      _turns[image.sha256] = turns;
      _savingDirection = true;
    });
    var saved = false;
    try {
      saved =
          await _preferences?.setInt(
            '$_rotationPreferencePrefix${image.sha256}',
            turns,
          ) ??
          false;
    } on Exception {
      saved = false;
    }
    if (!mounted) return;
    setState(() => _savingDirection = false);
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前预览已旋转，方向未能保存，重新打开后需再次调整。')),
      );
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '图片 ${_index + 1} / ${widget.images.length}${_index == widget.initial && widget.sourceLabel != null ? ' · ${widget.sourceLabel}' : ''}',
          style: const TextStyle(fontSize: 15),
        ),
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.images.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder:
            (context, i) => FutureBuilder<Uint8List?>(
              future: _bytes.putIfAbsent(
                widget.images[i].sha256,
                () => _read(widget.load, widget.images[i]),
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final bytes = snapshot.data;
                if (bytes == null) return const _MissingImage();
                if (!_directionsReady) {
                  return const Center(child: CircularProgressIndicator());
                }
                return InteractiveViewer(
                  key: ValueKey(
                    'image-view-${widget.images[i].sha256}-${_turns[widget.images[i].sha256] ?? 0}',
                  ),
                  maxScale: 5,
                  child: Center(
                    child: RotatedBox(
                      key: ValueKey('image-rotation-${widget.images[i].id}'),
                      quarterTurns: _turns[widget.images[i].sha256] ?? 0,
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const _MissingImage(),
                      ),
                    ),
                  ),
                );
              },
            ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: '向左旋转 90°',
              color: Colors.white,
              onPressed:
                  !_directionsReady || _savingDirection
                      ? null
                      : () => _rotate(-1),
              icon: const Icon(Icons.rotate_left),
            ),
            IconButton(
              tooltip: '向右旋转 90°',
              color: Colors.white,
              onPressed:
                  !_directionsReady || _savingDirection
                      ? null
                      : () => _rotate(1),
              icon: const Icon(Icons.rotate_right),
            ),
            Text(
              '${(_turns[widget.images[_index].sha256] ?? 0) * 90}°',
              style: const TextStyle(color: Colors.white),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed:
                  !_directionsReady || _savingDirection
                      ? null
                      : () => _rotate(0, reset: true),
              child: const Text('恢复照片方向'),
            ),
          ],
        ),
      ),
    );
  }
}
