import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/theme/brand_skin.dart';
import 'package:dentist_app_windows/widgets/brand/brand_login_hero.dart';

void main() {
  testWidgets('宽屏品牌栏含功能芯片与器械行', (tester) async {
    final palette = BrandSkinPalette.of(BrandSkin.warmPaper);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrandLoginHero(
            skin: BrandSkin.warmPaper,
            palette: palette,
            appName: '牙科诊所管理系统',
            compact: false,
            scale: 1,
          ),
        ),
      ),
    );
    expect(
        find.byKey(const ValueKey('brand-login-hero-column')), findsOneWidget);
    expect(find.byKey(const ValueKey('brand-login-feature-chips')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('brand-login-instrument-gallery')),
        findsOneWidget);
    expect(find.text('数据安全'), findsOneWidget);
    expect(find.text('笑容从齿开始'), findsOneWidget);
  });

  testWidgets('窄屏压缩品牌栏不展示芯片行', (tester) async {
    final palette = BrandSkinPalette.of(BrandSkin.purplePaper);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrandLoginHero(
            skin: BrandSkin.purplePaper,
            palette: palette,
            appName: '牙科诊所管理系统',
            compact: true,
            scale: 0.9,
          ),
        ),
      ),
    );
    expect(
        find.byKey(const ValueKey('brand-login-feature-chips')), findsNothing);
    expect(find.byKey(const ValueKey('brand-login-instrument-gallery')),
        findsNothing);
  });
}
