import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dentist_app_windows/features/settings/widgets/homepage_skin_section.dart';
import 'package:dentist_app_windows/providers/settings_provider.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/theme/brand_skin.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<SettingsProvider> pumpSection(WidgetTester tester) async {
    final settings = SettingsProvider();
    await settings.init();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: AppTheme.resolve(WindowsThemeVariant.medicalBlue),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 900,
                child: HomepageSkinSection(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  testWidgets('设置页展示三套首页风格卡片', (tester) async {
    final settings = await pumpSection(tester);
    expect(find.byKey(const ValueKey('settings-homepage-skin-card')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('homepage-skin-card-purplePaper')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('homepage-skin-card-warmPaper')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('homepage-skin-card-coolNight')),
        findsOneWidget);
    expect(find.text('浅紫暖纸'), findsWidgets);
    expect(find.text('暖纸医疗'), findsOneWidget);
    expect(find.text('冷夜诊所'), findsOneWidget);
    settings.dispose();
  });

  testWidgets('点击冷夜诊所卡片切换并持久化选择', (tester) async {
    final settings = await pumpSection(tester);
    await tester
        .tap(find.byKey(const ValueKey('homepage-skin-card-coolNight')));
    await tester.pumpAndSettle();
    expect(settings.brandSkin, BrandSkin.coolNight);

    final reloaded = SettingsProvider();
    await reloaded.init();
    expect(reloaded.brandSkin, BrandSkin.coolNight);
    settings.dispose();
    reloaded.dispose();
  });
}
