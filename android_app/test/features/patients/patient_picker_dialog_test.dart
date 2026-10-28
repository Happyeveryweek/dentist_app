import 'dart:async';

import 'package:dentist_app/features/financial/widgets/patient_search_dialog.dart';
import 'package:dentist_app/features/patients/widgets/patient_picker_dialog.dart';
import 'package:dentist_app/features/patients/widgets/patient_selection_dialog.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  for (final width in [320.0, 400.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final keyboard in [0.0, 280.0]) {
        testWidgets('$width 宽、$scale 倍文字、键盘 $keyboard 下选择患者无溢出', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              builder:
                  (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scale)),
                    child: child ?? const SizedBox.shrink(),
                  ),
              home: Scaffold(
                body: PatientSelectionDialog(
                  patients: _patients(),
                  selectedPatientId: -1,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(PatientPickerDialog), findsOneWidget);
          expect(
            tester.widget<Dialog>(find.byType(Dialog)).backgroundColor,
            Colors.white,
          );
          expect(
            tester.widget<TextField>(find.byType(TextField)).autofocus,
            isFalse,
          );
          expect(find.byTooltip('关闭选择患者'), findsOneWidget);
        });
      }
    }
  }

  testWidgets('预约搜索和清空仍使用原筛选，离线患者可以选择并返回', (tester) async {
    Patient? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed: () async {
                    selected = await showDialog<Patient>(
                      context: context,
                      builder:
                          (_) => PatientSelectionDialog(patients: _patients()),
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
    await tester.enterText(find.byType(TextField), 'zs');
    await tester.pumpAndSettle();
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('李四'), findsNothing);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('李四'), findsOneWidget);
    await tester.tap(find.text('张三'));
    await tester.pumpAndSettle();
    expect(selected?.id, -1);
    expect(find.byType(PatientPickerDialog), findsNothing);
  });

  testWidgets('财务使用同一弹窗，拼音和 ID 搜索不重复加载全部患者', (tester) async {
    final provider = _Patients(() async => _patients());
    await tester.pumpWidget(
      ChangeNotifierProvider<PatientProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(body: PatientSearchDialog(selectedPatientId: -1)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PatientPickerDialog), findsOneWidget);
    expect(
      tester
          .widget<PatientPickerDialog>(find.byType(PatientPickerDialog))
          .selectedPatientId,
      -1,
    );
    await tester.enterText(find.byType(TextField), 'lisi');
    await tester.pumpAndSettle();
    expect(find.text('李四'), findsOneWidget);
    expect(find.text('张三'), findsNothing);
    await tester.enterText(find.byType(TextField), '-1');
    await tester.pumpAndSettle();
    expect(find.text('张三'), findsOneWidget);
    expect(provider.loads, 1);
  });

  testWidgets('财务查询失败可重试，加载过程中关闭不会 setState after dispose', (tester) async {
    var attempts = 0;
    final pending = Completer<List<Patient>>();
    final provider = _Patients(() {
      if (++attempts == 1) return Future.error(StateError('隔离测试'));
      return pending.future;
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<PatientProvider>.value(
        value: provider,
        child: const MaterialApp(home: Scaffold(body: PatientSearchDialog())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('加载患者失败'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(_patients());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

List<Patient> _patients() => [
  Patient(
    id: -1,
    name: '张三',
    age: 35,
    gender: '男',
    phone: '',
    medicalRecordNumber: 2195,
    updatedAt: DateTime(2026, 10, 26),
  ),
  Patient(
    id: 2,
    name: '李四',
    age: 50,
    gender: '女',
    phone: '',
    medicalRecordNumber: 2194,
    updatedAt: DateTime(2026, 10, 25),
  ),
  Patient(
    id: 3,
    name: '用于检验窄屏显示的较长患者姓名',
    age: 0,
    gender: '未填',
    phone: '',
    updatedAt: DateTime(2026, 10, 24),
  ),
];

class _Patients extends PatientProvider {
  _Patients(this.loader);
  final Future<List<Patient>> Function() loader;
  int loads = 0;
  @override
  Future<List<Patient>> getAllPatients() {
    loads++;
    return loader();
  }
}
