import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/widgets/chat_image_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const images = [
    AiSessionImage(
      id: 'one',
      sha256: 'photo-one',
      relativePath: 'one.png',
      mimeType: 'image/png',
    ),
    AiSessionImage(
      id: 'two',
      sha256: 'photo-two',
      relativePath: 'two.png',
      mimeType: 'image/png',
    ),
  ];

  testWidgets('左右旋转、切图、重开记住各自方向，原始图片字节不变且不重复加载', (tester) async {
    final bytes = img.encodePng(img.Image(width: 80, height: 40));
    final loads = <String, int>{};
    Widget viewer() => MaterialApp(
      home: ChatImageViewer(
        images: images,
        initial: 0,
        sourceLabel: '纸表第 3 行',
        load: (image) async {
          loads.update(image.id, (count) => count + 1, ifAbsent: () => 1);
          return bytes;
        },
      ),
    );
    await tester.pumpWidget(viewer());
    await tester.pumpAndSettle();
    expect(find.text('图片 1 / 2 · 纸表第 3 行'), findsOneWidget);
    await tester.tap(find.byTooltip('向右旋转 90°'));
    await tester.pumpAndSettle();
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 1);
    expect(loads['one'], 1);
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as MemoryImage).bytes, bytes);
    final pages = tester.widget<PageView>(find.byType(PageView));
    pages.controller?.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 0);
    await tester.tap(find.byTooltip('向左旋转 90°'));
    await tester.pumpAndSettle();
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(viewer());
    await tester.pumpAndSettle();
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 1);
    await tester.tap(find.text('恢复照片方向'));
    await tester.pumpAndSettle();
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 0);
    expect(bytes, img.encodePng(img.Image(width: 80, height: 40)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字体保留行号与旋转操作，缺图提示仍可见', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child ?? const SizedBox.shrink(),
            ),
        home: ChatImageViewer(
          images: images.take(1).toList(),
          initial: 0,
          sourceLabel: '纸表第 1 行',
          load: (_) async => throw StateError('isolated missing photo'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('图片已不在本机'), findsOneWidget);
    expect(find.byTooltip('向右旋转 90°'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
