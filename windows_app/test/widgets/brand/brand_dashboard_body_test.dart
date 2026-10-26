import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dentist_app_windows/theme/brand_skin.dart';
import 'package:dentist_app_windows/widgets/brand/brand_appointment_empty.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_panel.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_stat_card.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_backdrop.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(home: Scaffold(body: child));
  }

  testWidgets('stat card shows title and value', (tester) async {
    await tester.pumpWidget(
      wrap(
        BrandDashboardStatCard(
          skin: BrandSkin.purplePaper,
          title: '总患者数',
          value: '12',
          icon: Icons.people,
          iconColors: const [Color(0xFF8E6BB8), Color(0xFFA78BCA)],
          motif: BrandStatMotif.tooth,
        ),
      ),
    );
    expect(find.text('总患者数'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('appointment empty uses chair empty key per skin',
      (tester) async {
    for (final skin in BrandSkin.values) {
      await tester.pumpWidget(
        wrap(
          SizedBox(
            height: 280,
            child: BrandAppointmentEmpty(skin: skin),
          ),
        ),
      );
      expect(
        find.byKey(ValueKey('brand-appointment-empty-${skin.name}')),
        findsOneWidget,
      );
      expect(find.text('今天暂无预约'), findsOneWidget);
    }
  });

  testWidgets('panel draws accent strip', (tester) async {
    await tester.pumpWidget(
      wrap(
        BrandDashboardPanel(
          skin: BrandSkin.warmPaper,
          child: const SizedBox(height: 80, width: 200),
        ),
      ),
    );
    expect(
      find.byKey(ValueKey('brand-panel-accent-${BrandSkin.warmPaper.name}')),
      findsOneWidget,
    );
  });

  testWidgets('backdrop paints under child', (tester) async {
    await tester.pumpWidget(
      wrap(
        BrandDashboardBackdrop(
          skin: BrandSkin.coolNight,
          child: const Text('dash-body'),
        ),
      ),
    );
    expect(find.text('dash-body'), findsOneWidget);
  });
}
