import 'dart:convert';

import 'package:dentist_app/features/appointments/widgets/appointment_teeth_crosses.dart';
import 'package:dentist_app/features/appointments/widgets/treatment_info_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('查看预约没有牙位时显示「未填写牙位」', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TreatmentInfoDisplay(treatmentTypeJson: '')),
      ),
    );
    expect(find.text('未填写牙位'), findsOneWidget);
    expect(find.text('十字图 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('查看预约固定两个十字，不显示横线和第三个', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TreatmentInfoDisplay(
            treatmentTypeJson: jsonEncode({
              'teethData': [
                {
                  'topLeft': '6',
                  'topRight': '',
                  'bottomLeft': '',
                  'bottomRight': '',
                },
                {
                  'topLeft': '',
                  'topRight': '',
                  'bottomLeft': '',
                  'bottomRight': '',
                },
                {
                  'topLeft': '8',
                  'topRight': '',
                  'bottomLeft': '',
                  'bottomRight': '',
                },
              ],
            }),
          ),
        ),
      ),
    );
    expect(find.text('十字图 1'), findsOneWidget);
    expect(find.text('十字图 2'), findsOneWidget);
    expect(find.text('十字图 3'), findsNothing);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('8'), findsNothing);
    expect(find.text('—'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑：点象限打开选牙面板（无治疗项目），保留第三个历史牙位', (tester) async {
    List<Map<String, String>>? changed;
    final data = [
      {'topLeft': '', 'topRight': '', 'bottomLeft': '', 'bottomRight': ''},
      {'topLeft': '', 'topRight': '', 'bottomLeft': '', 'bottomRight': ''},
      {'topLeft': '8', 'topRight': '', 'bottomLeft': '', 'bottomRight': ''},
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppointmentTeethCrosses(
            teethData: data,
            onChanged: (v) => changed = v,
          ),
        ),
      ),
    );
    expect(find.text('点此填写'), findsNWidgets(8));
    await tester.tap(find.byKey(const ValueKey('quadrant-bottom-right')).first);
    await tester.pumpAndSettle();
    expect(find.text('横线上的治疗项目'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tooth-6')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('picker-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('picker-done')));
    await tester.pumpAndSettle();
    expect(changed, isNotNull);
    expect(changed![0]['bottomRight'], isNotEmpty);
    expect(changed![2]['topLeft'], '8');
  });
}
