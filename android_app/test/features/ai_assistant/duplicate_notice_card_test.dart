import 'package:dentist_app/features/ai_assistant/widgets/duplicate_notice_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('判重提示320宽$scale倍字体默认简略，离线及动作保留，展开后可完整核对', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opens = 0, skips = 0, keeps = 0;
      final details = List.generate(
        15,
        (i) => '已有记录 $i：日期、牙位和项目完整证据',
      ).join('\n');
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
            body: SingleChildScrollView(
              child: DuplicateNoticeCard(
                title: '测试患者 · 2026-11-02',
                source: '图2 第3行',
                summary: '整行疑似重复；收费相似；牙位待核对',
                details: details,
                offline: true,
                actions: [
                  TextButton(
                    onPressed: () => opens++,
                    child: const Text('查看原图'),
                  ),
                  TextButton(
                    onPressed: () => skips++,
                    child: const Text('跳过此行'),
                  ),
                  TextButton(
                    onPressed: () => keeps++,
                    child: const Text('仍然录入'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('图2 第3行'), findsOneWidget);
      expect(find.text(details), findsNothing);
      expect(find.text('当前离线，仅核对本地已知记录。'), findsOneWidget);
      final collapsed = tester.getSize(find.byType(DuplicateNoticeCard)).height;
      await tester.tap(find.text('查看原图'));
      await tester.tap(find.text('跳过此行'));
      await tester.tap(find.text('仍然录入'));
      expect([opens, skips, keeps], [1, 1, 1]);
      await tester.tap(find.byKey(const ValueKey('duplicate-details-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(details), findsOneWidget);
      expect(
        tester.getSize(find.byType(DuplicateNoticeCard)).height,
        greaterThan(collapsed + 200),
      );
      expect([opens, skips, keeps], [1, 1, 1]);
      await tester.tap(find.byKey(const ValueKey('duplicate-details-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(details), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
