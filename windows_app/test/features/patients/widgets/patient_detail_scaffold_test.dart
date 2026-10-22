import 'package:dentist_app_windows/features/patients/widgets/patient_detail_scaffold.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('患者详情仅保留编辑操作，返回和五个页签正常工作', (tester) async {
    var edited = false;
    var returned = false;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: DefaultTabController(
        length: 5,
        child: Builder(builder: (context) {
          return PatientDetailScaffold(
            patientName: '测试患者',
            isLoading: false,
            tabController: DefaultTabController.of(context),
            onBack: () => returned = true,
            onEditPatient: () => edited = true,
            tabViews: [for (var i = 0; i < 5; i++) Text('内容$i')],
          );
        }),
      ),
    ));
    expect(tester.widget<AppBar>(find.byType(AppBar)).actions, hasLength(1));
    expect(find.byIcon(Icons.cloud_off_rounded), findsNothing);
    expect(find.byIcon(Icons.sync_rounded), findsNothing);
    await tester.tap(find.byTooltip('编辑患者'));
    expect(edited, isTrue);
    await tester.tap(find.text('患者材料'));
    await tester.pumpAndSettle();
    expect(find.text('内容2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    expect(returned, isTrue);
  });
}
