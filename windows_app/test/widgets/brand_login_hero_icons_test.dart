import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/theme/app_theme_tokens.dart';
import 'package:dentist_app_windows/theme/brand_skin.dart';
import 'package:dentist_app_windows/widgets/brand/brand_login_hero.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final scale in [0.85, 1.0, 1.15]) {
    testWidgets('彩色登录图标保持原卡片和图标占位，缩放 $scale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final variant in WindowsThemeVariant.values) {
        final theme = AppTheme.resolve(variant);
        final palette = BrandSkinPalette.fromTokens(
          theme.extension<AppThemeTokens>()!,
          textPrimary: theme.colorScheme.onSurface,
        );
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
              body: Center(
                  child: BrandLoginHero(
            palette: palette,
            appName: '测试诊所',
            scale: scale,
          ))),
        ));
        final features =
            find.byKey(const ValueKey('brand-login-feature-chips'));
        final gallery =
            find.byKey(const ValueKey('brand-login-instrument-gallery'));
        final featureImages =
            find.descendant(of: features, matching: find.byType(Image));
        final toolImages =
            find.descendant(of: gallery, matching: find.byType(Image));
        expect(featureImages, findsNWidgets(3));
        expect(toolImages, findsNWidgets(6));
        // 原有图标容器、卡片宽度、间距与器械卡片尺寸不能因新资产改变。
        for (var index = 0; index < 3; index++) {
          expect(tester.getSize(featureImages.at(index)),
              Size(40 * scale, 40 * scale));
        }
        final featureWrap = tester.widget<Wrap>(features);
        expect(featureWrap.spacing, 10 * scale);
        expect(tester.getSize(find.byWidget(featureWrap.children.first)).width,
            (112 * scale).clamp(96.0, 128.0));
        final toolWrap = tester.widget<Wrap>(gallery);
        expect(toolWrap.spacing, 8 * scale);
        for (final child in toolWrap.children) {
          final side = (52 * scale).clamp(44.0, 58.0);
          expect(tester.getSize(find.byWidget(child)), Size(side, side));
        }
        for (final image in [
          ...featureImages.evaluate(),
          ...toolImages.evaluate()
        ]) {
          final widget = image.widget as Image;
          await tester.runAsync(() => precacheImage(widget.image, image));
        }
        await tester.pump();
        expect(tester.takeException(), isNull, reason: variant.name);
      }
    });
  }
}
