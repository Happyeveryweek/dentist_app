import 'dart:typed_data';

import 'package:dentist_app/features/ai_assistant/services/ai_image_prepare.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _photo(int w, int h, {int orientation = 1, bool png = false}) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y += 1) {
    for (var x = 0; x < w; x += 1) {
      // 左上角一块深色，便于检查旋转方向。
      final dark = x < w ~/ 4 && y < h ~/ 4;
      image.setPixelRgb(x, y, dark ? 10 : (x * 7) % 256, (y * 3) % 256, 128);
    }
  }
  if (png) return img.encodePng(image);
  image.exif.imageIfd.orientation = orientation;
  return img.encodeJpg(image, quality: 95);
}

void main() {
  group('目标尺寸', () {
    test('长边缩到 2048，等比；小图不放大', () {
      expect(aiImageTargetSize(4000, 3000), (2048, 1536));
      expect(aiImageTargetSize(3000, 4000), (1536, 2048));
      expect(aiImageTargetSize(1200, 900), (1200, 900));
      expect(aiImageTargetSize(2048, 100), (2048, 100));
    });

    test('细长图保住短边可读：短边至少 1000，长边最多放宽到 4096', () {
      expect(aiImageTargetSize(1200, 4000), (1000, 3333));
      expect(aiImageTargetSize(1080, 20000), (221, 4096));
    });
  });

  test('大照片：缩到 2048、转 JPEG、变小', () {
    final source = _photo(4000, 3000);
    final out = prepareAiImageSync(source, 'image/jpeg');
    expect(out.changed, isTrue);
    expect(out.mimeType, 'image/jpeg');
    expect((out.width, out.height), (2048, 1536));
    expect(out.bytes.length, lessThan(source.length));
    final back = img.decodeJpg(out.bytes)!;
    expect((back.width, back.height), (2048, 1536));
  });

  test('EXIF 方向 6（竖拍）被摆正，结果不再带方向', () {
    final source = _photo(400, 300, orientation: 6);
    final out = prepareAiImageSync(source, 'image/jpeg');
    expect(out.changed, isTrue);
    expect((out.width, out.height), (300, 400));
    final back = img.decodeJpg(out.bytes)!;
    expect(back.exif.imageIfd.orientation ?? 1, 1);
    // 顺时针 90°：原左上角的深色块到了右上角。
    expect(back.getPixel(back.width - 10, 10).r, lessThan(40));
    expect(back.getPixel(10, 10).r, greaterThan(40));
  });

  test('小 PNG 扫描件：不放大；压成 JPEG 更小才替换', () {
    final source = _photo(800, 600, png: true);
    final out = prepareAiImageSync(source, 'image/png');
    expect((out.width, out.height), (800, 600));
    expect(out.bytes.length, lessThanOrEqualTo(source.length));
  });

  test('透明 PNG 铺白底', () {
    final image = img.Image(width: 3000, height: 2500, numChannels: 4);
    final out = prepareAiImageSync(img.encodePng(image), 'image/png');
    final back = img.decodeJpg(out.bytes)!;
    expect(back.getPixel(5, 5).r, greaterThan(240));
  });

  test('无法解码：原样保留，交给后续校验', () {
    final junk = Uint8List.fromList(List.filled(100, 7));
    final out = prepareAiImageSync(junk, 'image/jpeg');
    expect(out.changed, isFalse);
    expect(out.bytes, junk);
  });

  test('后台 isolate 版本结果一致', () async {
    final out = await prepareAiImage(_photo(3000, 2000), 'image/jpeg');
    expect((out.width, out.height), (2048, 1365));
  });
}
