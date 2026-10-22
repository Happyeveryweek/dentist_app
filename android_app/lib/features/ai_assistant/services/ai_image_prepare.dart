import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// 发给模型、存进会话前统一处理图片：按 EXIF 摆正、长边不超过 [aiImageMaxSide]
/// （不放大）、转成质量 [aiImageJpegQuality] 的 JPEG。
const aiImageMaxSide = 2048;
const aiImageJpegQuality = 85;

/// 细长图（如长截图）缩放后短边至少保留这么多像素，手写字和牙位数字才看得清；
/// 为此长边最多放宽到 [aiImageMaxSideStretched]。
const aiImageMinShortSide = 1000;
const aiImageMaxSideStretched = 4096;

class PreparedImage {
  const PreparedImage({
    required this.bytes,
    required this.mimeType,
    required this.width,
    required this.height,
    required this.originalBytes,
    required this.changed,
  });

  final Uint8List bytes;
  final String mimeType;
  final int width;
  final int height;
  final int originalBytes;

  /// false 表示保留了原图（无法解码，或原图已足够小且无需旋转、缩放）。
  final bool changed;
}

/// 缩放后的目标尺寸（不放大）。
(int, int) aiImageTargetSize(int width, int height) {
  final long = width > height ? width : height;
  final short = width > height ? height : width;
  if (long <= aiImageMaxSide || short <= 0) return (width, height);
  var target = aiImageMaxSide.toDouble();
  final keepShort = aiImageMinShortSide * long / short;
  if (keepShort > target) {
    target =
        keepShort > aiImageMaxSideStretched
            ? aiImageMaxSideStretched.toDouble()
            : keepShort;
  }
  if (target >= long) return (width, height);
  final scale = target / long;
  int side(int v) => (v * scale).round().clamp(1, v);
  return (side(width), side(height));
}

/// 同步版本（在 isolate 里跑；测试也直接调用）。
PreparedImage prepareAiImageSync(Uint8List bytes, String mimeType) {
  PreparedImage original() => PreparedImage(
    bytes: bytes,
    mimeType: mimeType,
    width: 0,
    height: 0,
    originalBytes: bytes.length,
    changed: false,
  );
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) return original();
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  var image = img.bakeOrientation(decoded);
  final (w, h) = aiImageTargetSize(image.width, image.height);
  final resized = w != image.width || h != image.height;
  if (resized) {
    image = img.copyResize(
      image,
      width: w,
      height: h,
      interpolation: img.Interpolation.average,
    );
  }
  if (image.hasAlpha) {
    // JPEG 没有透明通道：铺白底，避免透明处变黑。
    final white = img.Image(
      width: image.width,
      height: image.height,
      numChannels: 3,
    )..clear(img.ColorRgb8(255, 255, 255));
    image = img.compositeImage(white, image);
  } else if (image.numChannels != 3 && image.numChannels != 1) {
    image = image.convert(numChannels: 3);
  }
  image.exif = img.ExifData();
  final jpeg = img.encodeJpg(image, quality: aiImageJpegQuality);
  // 原图已经够小、方向正、且是 JPEG 或压出来反而更大：保留原图。
  if (!resized && orientation == 1 && jpeg.length >= bytes.length) {
    return PreparedImage(
      bytes: bytes,
      mimeType: mimeType,
      width: image.width,
      height: image.height,
      originalBytes: bytes.length,
      changed: false,
    );
  }
  return PreparedImage(
    bytes: jpeg,
    mimeType: 'image/jpeg',
    width: image.width,
    height: image.height,
    originalBytes: bytes.length,
    changed: true,
  );
}

PreparedImage _run((Uint8List, String) input) =>
    prepareAiImageSync(input.$1, input.$2);

/// 在后台 isolate 处理，不卡界面。
Future<PreparedImage> prepareAiImage(List<int> bytes, String mimeType) =>
    compute(_run, (
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
      mimeType,
    ));
