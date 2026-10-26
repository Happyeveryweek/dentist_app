import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/pagination_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester, {
  int currentPage = 1,
  int pageSize = 10,
  int totalRecords = 2118,
  ValueChanged<int>? onPageChanged,
  ValueChanged<int>? onPageSizeChanged,
  double width = 1400,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: PaginationControl(
          currentPage: currentPage,
          pageSize: pageSize,
          totalRecords: totalRecords,
          onPageChanged: onPageChanged ?? (_) {},
          onPageSizeChanged: onPageSizeChanged,
        ),
      ),
    ),
  );
}

void main() {
  group('PaginationControl.pageItems', () {
    test('页数较少时全部列出', () {
      expect(PaginationControl.pageItems(1, 5), [1, 2, 3, 4, 5]);
    });

    test('中间页两侧使用省略号', () {
      expect(PaginationControl.pageItems(50, 212),
          [1, null, 49, 50, 51, null, 212]);
      expect(PaginationControl.pageItems(1, 212), [1, 2, 3, 4, 5, null, 212]);
      expect(PaginationControl.pageItems(212, 212),
          [1, null, 208, 209, 210, 211, 212]);
    });
  });

  testWidgets('显示总条数与省略号，有跳转确定按钮、无首页按钮', (tester) async {
    await _pump(tester, currentPage: 50);

    expect(find.text('共 2118 条'), findsOneWidget);
    expect(find.text('…'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('pagination-page-50')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('pagination-jump-confirm')), findsOneWidget);
    expect(find.text('确定'), findsOneWidget);
    expect(find.byIcon(Icons.first_page), findsNothing);
  });

  testWidgets('首页禁用上一页，末页禁用下一页', (tester) async {
    final pages = <int>[];
    await _pump(tester, currentPage: 1, onPageChanged: pages.add);
    await tester.tap(find.byKey(const ValueKey('pagination-prev')));
    await tester.tap(find.byKey(const ValueKey('pagination-next')));
    expect(pages, [2]);

    pages.clear();
    await _pump(tester, currentPage: 212, onPageChanged: pages.add);
    await tester.tap(find.byKey(const ValueKey('pagination-next')));
    await tester.tap(find.byKey(const ValueKey('pagination-prev')));
    expect(pages, [211]);
  });

  testWidgets('点击页码跳转', (tester) async {
    final pages = <int>[];
    await _pump(tester, onPageChanged: pages.add);
    await tester.tap(find.byKey(const ValueKey('pagination-page-3')));
    expect(pages, [3]);
  });

  testWidgets('回车跳页，超出范围时限制到末页', (tester) async {
    final pages = <int>[];
    await _pump(tester, onPageChanged: pages.add);

    expect(find.text('跳至'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '7');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(pages, [7]);

    await tester.enterText(find.byType(TextField), '9999');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(pages.last, 212);
  });

  testWidgets('点击确定跳页，校验与回车一致', (tester) async {
    final pages = <int>[];
    await _pump(tester, onPageChanged: pages.add);

    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.byKey(const ValueKey('pagination-jump-confirm')));
    await tester.pump();
    expect(pages, [12]);

    await tester.enterText(find.byType(TextField), '9999');
    await tester.tap(find.byKey(const ValueKey('pagination-jump-confirm')));
    await tester.pump();
    expect(pages.last, 212);
  });

  testWidgets('每页条数下拉触发回调', (tester) async {
    final sizes = <int>[];
    await _pump(tester, onPageSizeChanged: sizes.add);

    await tester.tap(find.byKey(const ValueKey('pagination-page-size')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50 条/页').last);
    await tester.pumpAndSettle();
    expect(sizes, [50]);
  });

  testWidgets('未提供 onPageSizeChanged 时不显示条数下拉', (tester) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('pagination-page-size')), findsNothing);
  });

  testWidgets('窄宽度下不溢出', (tester) async {
    await _pump(tester, width: 420, onPageSizeChanged: (_) {});
    expect(tester.takeException(), isNull);
    expect(find.text('1 / 212'), findsOneWidget);
  });
}
