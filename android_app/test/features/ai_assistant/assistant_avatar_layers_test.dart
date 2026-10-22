import 'dart:io';

import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _tooth = assistantAvatars.firstWhere((a) => a.id == 'tooth');

Iterable<String> _assets(WidgetTester tester) => tester
    .widgetList<Image>(find.byType(Image))
    .map((i) => (i.image as AssetImage).assetName);

Future<void> _pump(
  WidgetTester tester, {
  bool talking = false,
  int celebrate = 0,
  bool reduce = false,
}) => tester.pumpWidget(
  MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: MaterialApp(
      home: Center(
        child: AnimatedAssistantAvatar(
          choice: _tooth,
          size: 64,
          talking: talking,
          celebrate: celebrate,
        ),
      ),
    ),
  ),
);

void main() {
  test('五个角色都用分层黏土头像，素材文件都在', () {
    expect(assistantAvatars, hasLength(5));
    for (final avatar in assistantAvatars) {
      expect(avatar.layers, isNotNull, reason: avatar.id);
      expect(avatar.asset, startsWith('assets/images/ai_clay_'));
      for (final path in [
        avatar.asset,
        ...avatar.layers!.all.map((p) => p.asset),
      ]) {
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    }
  });

  test('图层位置都在底图内，同类图层共用位置', () {
    for (final avatar in assistantAvatars) {
      final l = avatar.layers!;
      for (final p in l.all) {
        expect(p.left, inInclusiveRange(0, 1), reason: avatar.id);
        expect(p.top, inInclusiveRange(0, 1), reason: avatar.id);
        expect(p.left + p.width, lessThanOrEqualTo(1), reason: avatar.id);
        expect(p.top + p.height, lessThanOrEqualTo(1), reason: avatar.id);
      }
      // 眨眼与眯眼、两种嘴型分别共用同一位置，切换时不会错位。
      expect(
        [
          l.eyesClosed.left,
          l.eyesClosed.top,
          l.eyesClosed.width,
          l.eyesClosed.height,
        ],
        [
          l.eyesHappy.left,
          l.eyesHappy.top,
          l.eyesHappy.width,
          l.eyesHappy.height,
        ],
      );
      expect(
        [
          l.mouthHalf.left,
          l.mouthHalf.top,
          l.mouthHalf.width,
          l.mouthHalf.height,
        ],
        [
          l.mouthClosed.left,
          l.mouthClosed.top,
          l.mouthClosed.width,
          l.mouthClosed.height,
        ],
      );
      // 眼睛在嘴上面。
      expect(l.eyesClosed.top, lessThan(l.mouthClosed.top), reason: avatar.id);
    }
  });

  test('说话嘴型帧在 张/半/闭 之间切换', () {
    final frames = {
      for (var ms = 0; ms < 5000; ms += 110) talkingMouthFrame(ms),
    };
    expect(frames, {0, 1, 2});
  });

  testWidgets('静止时只画底图；完成时眯眼', (tester) async {
    await _pump(tester);
    expect(_assets(tester), ['assets/images/ai_clay_tooth.webp']);
    await _pump(tester, celebrate: DateTime.now().millisecondsSinceEpoch);
    await tester.pump(const Duration(milliseconds: 16));
    expect(_assets(tester), contains(_tooth.layers!.eyesHappy.asset));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('减少动画：不说话、不眯眼，只显示底图', (tester) async {
    await _pump(
      tester,
      talking: true,
      celebrate: DateTime.now().millisecondsSinceEpoch,
      reduce: true,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(_assets(tester), ['assets/images/ai_clay_tooth.webp']);
  });
}
