import 'dart:typed_data';

import 'package:flutter/material.dart';

/// 本机缓存只有缩略图（完整快照超出预算或离线）时的全屏占位：缩略图 + 「原图需联网查看」。
class ThumbnailWithOriginalHint extends StatelessWidget {
  const ThumbnailWithOriginalHint({super.key, required this.thumbnail});

  final Uint8List thumbnail;

  static const message = '原图需联网查看';

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        Image.memory(thumbnail, fit: BoxFit.contain),
        Padding(
          padding: const EdgeInsets.all(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cloud_off, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Text(message,
                      style: TextStyle(color: Colors.white, fontSize: 13)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
