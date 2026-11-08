import 'dart:ui' as ui;
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/app_color_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('仪表盘四个方块在白底及底栏选中背景上均可区分', () async {
    final source = await rootBundle.load(
      'assets/icons/android_color_dashboard.png',
    );
    final codec = await ui.instantiateImageCodec(source.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    final bytes = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    if (bytes == null) throw StateError('图标像素读取失败');
    final background = Color.alphaBlend(
      AppTheme.pageDashboard.withValues(alpha: .15),
      Colors.white,
    );
    for (final point in [
      const Offset(13, 18),
      const Offset(34, 10),
      const Offset(13, 34),
      const Offset(34, 31),
    ]) {
      final x = (point.dx / 48 * frame.image.width).floor();
      final y = (point.dy / 48 * frame.image.height).floor();
      final offset = (y * frame.image.width + x) * 4;
      final color = Color.fromARGB(
        bytes.getUint8(offset + 3),
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      );
      expect(color.a, 1);
      for (final surface in [Colors.white, background]) {
        expect(
          (color.computeLuminance() - surface.computeLuminance()).abs(),
          greaterThan(.08),
          reason: '方块 $point 不能与底色融在一起',
        );
      }
    }
    frame.image.dispose();
    codec.dispose();
  });
  testWidgets('安卓柔和彩色资源全部可加载，尺寸与选中减弱保持独立', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: [
              for (final kind in AppColorIconKind.values)
                AppColorIcon(kind: kind, size: 24),
              const AppColorIcon(
                kind: AppColorIconKind.query,
                size: 23,
                muted: true,
              ),
            ],
          ),
        ),
      ),
    );
    for (final element in find.byType(Image).evaluate()) {
      await tester.runAsync(
        () => precacheImage((element.widget as Image).image, element),
      );
    }
    await tester.pump();
    final query = find.byWidgetPredicate(
      (w) => w is AppColorIcon && w.kind == AppColorIconKind.query && w.muted,
    );
    expect(tester.getSize(query), const Size(23, 23));
    expect(
      find.descendant(of: query, matching: find.byType(Opacity)),
      findsOneWidget,
    );
    expect(
      find.byType(Image),
      findsNWidgets(AppColorIconKind.values.length + 1),
    );
    expect(tester.takeException(), isNull);
  });
}
