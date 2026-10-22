import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/success_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final width in [400.0, 900.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('长确认说明在 $width 宽、$scale 倍字体下可滚动，按钮始终可用', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                      onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (_) => DeleteConfirmDialog(
                          title: '确认删除无业务行的版本索引？',
                          message:
                              List.filled(100, '较长的说明内容，需要滚动查看。').join('\n'),
                        ),
                      ),
                      child: const Text('打开'),
                    )),
          ),
        ));
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('删除').hitTestable(), findsOneWidget);
        expect(find.text('取消').hitTestable(), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(DeleteConfirmDialog), findsNothing);
      });
    }
  }
}
