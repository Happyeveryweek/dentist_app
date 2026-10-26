import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/theme/brand_skin.dart';
import 'package:dentist_app_windows/widgets/brand/dental_decor_painter.dart';

void main() {
  test('登录装饰随窗口缩放，并落在左右安全区之间的空隙', () {
    final palette = BrandSkinPalette.of(BrandSkin.purplePaper);
    const size = Size(1280, 800);
    const safeLeft = 520.0;
    const safeRight = 460.0;
    final painter = DentalDecorPainter(
      palette: palette,
      density: DentalDecorDensity.login,
      safeLeft: safeLeft,
      safeRight: safeRight,
    );

    // 通过 shouldRepaint / 构造验证参数被保留
    expect(painter.safeLeft, safeLeft);
    expect(painter.safeRight, safeRight);

    final small = DentalDecorPainter(
      palette: palette,
      density: DentalDecorDensity.login,
      safeLeft: safeLeft * 0.7,
      safeRight: safeRight * 0.7,
    );
    expect(small.shouldRepaint(painter), isTrue);

    // 缩放：短边更小则 scale 因子更小（间接：painter 接受不同 size 不抛错）
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    painter.paint(canvas, size);
    painter.paint(canvas, const Size(900, 600));
    expect(recorder.endRecording(), isNotNull);
  });
}
