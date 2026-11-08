import 'package:dentist_app/features/financial/widgets/financial_search_bar.dart';
import 'package:dentist_app/features/materials/screens/materials_screen.dart';
import 'package:dentist_app/features/purchases/widgets/purchase_search_bar.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/providers/material_provider.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Materials extends MaterialProvider {
  @override
  Future<bool> ensureReady() async => true;
  @override
  Future<List<DentalMaterial>> getAllMaterials({
    bool forceRefresh = false,
  }) async => [];
}

void main() {
  setUpAll(() async {
    final font = FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
    await font.load();
  });
  for (final module in ['财务', '采购', '材料']) {
    for (final width in [320.0, 412.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets('$module / $width / $scale 倍字体统计与搜索外框等高', (tester) async {
          await tester.binding.setSurfaceSize(Size(width, 900));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final controller = TextEditingController();
          final materials = _Materials();
          var statisticsOpened = 0;
          final Widget content = switch (module) {
            '财务' => FinancialSearchBar(
              searchController: controller,
              searchQuery: '',
              startDate: null,
              endDate: null,
              onSearchChanged: (_) {},
              onSearchSubmitted: (_) {},
              onClearSearch: () {},
              onSortPressed: () {},
              onDateFilterPressed: () {},
              onPresetDateFilter: (_) {},
              onClearDateFilter: () {},
              onShowStatistics: () => statisticsOpened++,
            ),
            '采购' => PurchaseSearchBar(
              controller: controller,
              searchQuery: '',
              onSearchChanged: (_) {},
              onSearchSubmitted: () {},
              onClear: () {},
              onShowStatistics: () => statisticsOpened++,
            ),
            _ => const MaterialsScreen(),
          };
          final theme = AppTheme.lightTheme;
          await tester.pumpWidget(
            ChangeNotifierProvider<MaterialProvider>.value(
              value: materials,
              child: MaterialApp(
                theme: theme.copyWith(
                  textTheme: theme.textTheme.apply(fontFamily: 'NotoSansSC'),
                ),
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(scale)),
                      child: child ?? const SizedBox.shrink(),
                    ),
                home: Scaffold(body: content),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final search = tester.getRect(find.byType(TextField).first);
          final statistics = find.byTooltip(
            module == '材料' ? '材料统计' : '$module统计图表',
          );
          final button = tester.getRect(statistics);
          expect(button.top, closeTo(search.top, 0.1));
          expect(button.bottom, closeTo(search.bottom, 0.1));
          if (module == '财务') {
            final sort = tester.getRect(
              find
                  .ancestor(
                    of: find.byTooltip('排序选项'),
                    matching: find.byType(Container),
                  )
                  .first,
            );
            expect(sort.top, closeTo(search.top, 0.1));
            expect(sort.bottom, closeTo(search.bottom, 0.1));
          }
          if (module != '材料') {
            await tester.tap(statistics);
            await tester.pump();
            expect(statisticsOpened, 1);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
          materials.dispose();
        });
      }
    }
  }
}
