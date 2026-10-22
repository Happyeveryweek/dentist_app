import 'package:dentist_app/features/ai_assistant/widgets/compact_dental_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('紧凑十字：四个象限与就诊项目', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 104,
            child: CompactToothCross(
              cross: DentalCross('76', '', '', '45', '根管治疗'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('76'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);
    expect(find.text('根管治疗'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
