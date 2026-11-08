import 'package:dentist_app_windows/features/patients/widgets/patient_app_bar_title.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/brand/brand_color_icon.dart';
import 'package:dentist_app_windows/widgets/brand/brand_module_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const modules = [
  BrandColorIconKind.chart,
  BrandColorIconKind.patient,
  BrandColorIconKind.calendar,
  BrandColorIconKind.wallet,
  BrandColorIconKind.materials,
  BrandColorIconKind.purchase,
  BrandColorIconKind.medical,
  BrandColorIconKind.users,
  BrandColorIconKind.settings,
];

void main() {
  for (final variant in WindowsThemeVariant.values) {
    testWidgets('${variant.name}：导航与页头资源相同，放大图案保持原占位', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(variant),
          home: Scaffold(
              body: Wrap(
            spacing: 18,
            runSpacing: 18,
            children: [
              for (final kind in modules)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  BrandModuleIcon.navigation(
                      key: ValueKey('nav-${kind.name}'), kind: kind),
                  const SizedBox(width: 12),
                  BrandModuleIcon.header(
                      key: ValueKey('head-${kind.name}'), kind: kind),
                ])
            ],
          ))));
      for (final element in find.byType(Image).evaluate()) {
        await tester.runAsync(
            () => precacheImage((element.widget as Image).image, element));
      }
      await tester.pump();
      for (final kind in modules) {
        final navigation = find.byKey(ValueKey('nav-${kind.name}'));
        final header = find.byKey(ValueKey('head-${kind.name}'));
        expect(tester.getSize(navigation), const Size(34, 34));
        expect(tester.getSize(header), const Size(40, 40));
        final navImage =
            find.descendant(of: navigation, matching: find.byType(Image));
        final headImage =
            find.descendant(of: header, matching: find.byType(Image));
        expect(tester.getSize(navImage), const Size(32, 32));
        expect(tester.getSize(headImage), const Size(32, 32));
        expect(tester.widget<Image>(navImage).image,
            tester.widget<Image>(headImage).image);
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('患者真实页头保持标题字号与图标框，并使用患者彩色资源', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(appBar: AppBar(title: const PatientAppBarTitle()))));
    final icon = find.byType(BrandModuleIcon);
    expect(
        tester.widget<BrandModuleIcon>(icon).kind, BrandColorIconKind.patient);
    expect(tester.getSize(icon), const Size(40, 40));
    expect(tester.widget<Text>(find.text('患者管理')).style?.fontSize, 20);
    expect(tester.takeException(), isNull);
  });
}
