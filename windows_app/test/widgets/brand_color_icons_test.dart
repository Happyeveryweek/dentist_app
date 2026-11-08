import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/brand/brand_appointment_empty.dart';
import 'package:dentist_app_windows/widgets/brand/brand_color_icon.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_stat_card.dart';
import 'package:dentist_app_windows/widgets/brand/brand_tooth_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('品牌及仪表盘图标资源可加载，保持占位、统计文字和点击行为', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
          body: Column(children: [
        Wrap(children: [
          for (final kind in BrandColorIconKind.values)
            BrandColorIcon(kind: kind, size: 64)
        ]),
        const BrandToothMark(size: 72),
        SizedBox(
            width: 260,
            height: 90,
            child: BrandDashboardStatCard(
              title: '总患者数',
              value: '2165',
              icon: BrandColorIconKind.patient,
              motif: BrandStatMotif.tooth,
              onTap: () => taps++,
            )),
        const SizedBox(width: 400, height: 260, child: BrandAppointmentEmpty()),
      ])),
    ));
    for (final element in find.byType(Image).evaluate()) {
      await tester.runAsync(
          () => precacheImage((element.widget as Image).image, element));
    }
    await tester.pump();
    expect(tester.getSize(find.byKey(const ValueKey('brand-tooth-mark'))),
        const Size(72, 72));
    final stat = find.byType(BrandDashboardStatCard);
    expect(tester.getSize(stat), const Size(260, 90));
    expect(
        tester.getSize(
            find.descendant(of: stat, matching: find.byType(BrandColorIcon))),
        const Size(46, 46));
    final empty = find.byType(BrandAppointmentEmpty);
    expect(
        tester.getSize(
            find.descendant(of: empty, matching: find.byType(BrandColorIcon))),
        const Size(44, 44));
    await tester.tap(find.text('2165'));
    expect(taps, 1);
    expect(find.text('今天暂无预约'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
