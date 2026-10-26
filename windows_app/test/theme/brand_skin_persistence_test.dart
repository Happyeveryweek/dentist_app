import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dentist_app_windows/providers/settings_provider.dart';
import 'package:dentist_app_windows/theme/brand_skin.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('默认首页皮肤为浅紫暖纸', () async {
    final provider = SettingsProvider();
    await provider.init();
    expect(provider.brandSkin, BrandSkin.purplePaper);
    provider.dispose();
  });

  test('首页皮肤保存后可在重新初始化时恢复', () async {
    final original = SettingsProvider();
    await original.init();
    await original.setBrandSkin(BrandSkin.coolNight);
    expect(original.brandSkin, BrandSkin.coolNight);

    final reloaded = SettingsProvider();
    await reloaded.init();
    expect(reloaded.brandSkin, BrandSkin.coolNight);

    await reloaded.setBrandSkin(BrandSkin.warmPaper);
    final again = SettingsProvider();
    await again.init();
    expect(again.brandSkin, BrandSkin.warmPaper);

    original.dispose();
    reloaded.dispose();
    again.dispose();
  });

  test('BrandSkin 解析未知值回退到浅紫暖纸', () {
    expect(BrandSkinParsing.fromStorageValue(null), BrandSkin.purplePaper);
    expect(BrandSkinParsing.fromStorageValue('nope'), BrandSkin.purplePaper);
    expect(BrandSkinParsing.fromStorageValue('warmPaper'), BrandSkin.warmPaper);
  });
}
