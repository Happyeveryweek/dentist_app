import 'dart:typed_data';

import 'package:flutter/material.dart';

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

/// 全屏看图：左右滑动切换，双指缩放。
class ChatImageViewer extends StatefulWidget {
  const ChatImageViewer({
    super.key,
    required this.images,
    required this.initial,
    required this.load,
  });

  final List<AiSessionImage> images;
  final int initial;
  final ChatImageLoader load;

  @override
  State<ChatImageViewer> createState() => _ChatImageViewerState();
}

class _ChatImageViewerState extends State<ChatImageViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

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
          '图片 ${_index + 1} / ${widget.images.length}',
          style: const TextStyle(fontSize: 15),
        ),
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.images.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder:
            (context, i) => FutureBuilder<Uint8List?>(
              future: _read(widget.load, widget.images[i]),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final bytes = snapshot.data;
                if (bytes == null) return const _MissingImage();
                return InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const _MissingImage(),
                    ),
                  ),
                );
              },
            ),
      ),
    );
  }
}
