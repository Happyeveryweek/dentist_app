import 'package:dentist_app/widgets/confirm_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final width in [320.0, 400.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('放弃编辑按钮并排等高：width=$width textScale=$scale', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 850));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child ?? const SizedBox.shrink(),
                ),
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => TextButton(
                      onPressed: () async {
                        result = await DeleteConfirmDialogManager.show(
                          context,
                          title: '放弃修改？',
                          message: '当前修改尚未保存，离开后将丢失。',
                          confirmText: '放弃修改',
                          cancelText: '继续编辑',
                        );
                      },
                      child: const Text('打开'),
                    ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        final cancel = tester.getRect(find.byType(OutlinedButton));
        final confirm = tester.getRect(find.byType(ElevatedButton));
        expect(cancel.top, confirm.top);
        expect(cancel.height, confirm.height);
        expect(cancel.width, closeTo(confirm.width, 0.1));
        expect(cancel.right, lessThan(confirm.left));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(result, isFalse);
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃修改'));
        await tester.pumpAndSettle();
        expect(result, isTrue);
      });
    }
  }
}
