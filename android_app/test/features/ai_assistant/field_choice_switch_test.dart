import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/features/ai_assistant/widgets/field_choice_tag.dart';

Future<void> _pump(WidgetTester tester, bool conflict, String initial) async {
  var pick = initial;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder:
              (context, set) => FieldChoiceSwitch(
                conflict: conflict,
                usePaper: pick == 'paper',
                onToggle:
                    () => set(() => pick = pick == 'paper' ? 'db' : 'paper'),
              ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('冲突字段：默认旧，点一下变新，再点回旧', (tester) async {
    await _pump(tester, true, 'db');
    expect(find.text('旧'), findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
    await tester.tap(find.byType(FieldChoiceSwitch));
    await tester.pump();
    expect(find.text('新'), findsOneWidget);
    expect(find.text('旧'), findsNothing);
    await tester.tap(find.byType(FieldChoiceSwitch));
    await tester.pump();
    expect(find.text('旧'), findsOneWidget);
  });

  testWidgets('库里为空：默认补上，点一下变不补', (tester) async {
    await _pump(tester, false, 'paper');
    expect(find.text('补上'), findsOneWidget);
    await tester.tap(find.byType(FieldChoiceSwitch));
    await tester.pump();
    expect(find.text('不补'), findsOneWidget);
    expect(find.text('补上'), findsNothing);
  });
}
