import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/theme/medical_semantic_colors.dart';
import 'package:dentist_app_windows/widgets/patient_selection_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

List<Patient> examplePatients() => [
      Patient(
          id: -7,
          name: '林晓',
          namePinyin: 'lin xiao',
          nameInitials: 'lx',
          age: 36,
          gender: '女',
          phone: '["13800000001","13800000101"]',
          medicalRecordNumber: 1844,
          firstVisitDate: DateTime(2024),
          updatedAt: DateTime(2026, 10, 26)),
      Patient(
          id: 2,
          name: '陈嘉禾',
          namePinyin: 'chen jia he',
          nameInitials: 'cjh',
          age: 42,
          gender: '男',
          phone: '13900000002',
          medicalRecordNumber: 1422,
          firstVisitDate: DateTime(2024),
          updatedAt: DateTime(2026, 10, 25)),
      Patient(
          id: 3,
          name: '林晓',
          namePinyin: 'lin xiao',
          nameInitials: 'lx',
          age: 58,
          gender: '男',
          phone: '13800000003',
          medicalRecordNumber: 2136,
          firstVisitDate: DateTime(2024),
          updatedAt: DateTime(2026, 10, 24)),
    ];

Future<void> mountPicker(
  WidgetTester tester,
  List<Patient?> results, {
  List<Patient>? patients,
  int? selectedId,
  String subtitle = '为本次预约选择患者',
  double scale = 1,
  WindowsThemeVariant variant = WindowsThemeVariant.purplePinkGray,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(variant),
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child ?? const SizedBox.shrink()),
    home: Scaffold(
        body: Builder(
            builder: (context) => Center(
                    child: TextButton(
                  onPressed: () async => results.add(await showDialog<Patient>(
                      context: context,
                      builder: (_) => PatientSelectionDialog(
                          patients: patients ?? examplePatients(),
                          subtitle: subtitle,
                          selectedPatientId: selectedId))),
                  child: const Text('打开患者选择'),
                )))),
  ));
  await tester.tap(find.text('打开患者选择'));
  await tester.pumpAndSettle();
}

Finder row(int id) => find.byKey(ValueKey('patient-choice-$id'));
void viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  for (final subtitle in ['为本次预约选择患者', '为本次财务记录选择患者']) {
    testWidgets('$subtitle 的整行及姓名提示上均显示小手', (tester) async {
      viewport(tester, const Size(1200, 900));
      await mountPicker(tester, <Patient?>[], subtitle: subtitle);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(row(2)));
      await tester.pump();
      expect(tester.binding.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.click);
      final name = find.descendant(of: row(2), matching: find.text('陈嘉禾'));
      await mouse.moveTo(tester.getCenter(name));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.mouseTracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.click);
      await mouse.removePointer();
    });
  }

  testWidgets('桌面按设计展示资料列，点击同名患者返回正确 ID 与原对象', (tester) async {
    viewport(tester, const Size(1440, 1000));
    final patients = examplePatients();
    final results = <Patient?>[];
    await mountPicker(tester, results, patients: patients);
    expect(tester.getSize(find.byKey(const ValueKey('patient-picker-panel'))),
        const Size(640, 520));
    for (final label in [
      '患者',
      '病历号',
      '联系电话',
      '最近就诊',
      '13800000001',
      '1844',
      '2136',
      '女 · 36 岁'
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(row(3));
    await tester.pumpAndSettle();
    expect(results.single, same(patients[2]));
    expect(results.single?.id, 3);
  });

  testWidgets('保留姓名、拼音、首字母、病历号和主要电话搜索，空结果可清空', (tester) async {
    viewport(tester, const Size(1200, 900));
    await mountPicker(tester, <Patient?>[]);
    for (final query in [
      '陈嘉禾',
      'CHEN JIA HE',
      'chenjiahe',
      'cjh',
      '1422',
      '13900000002',
      '  陈嘉禾  '
    ]) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(row(2), findsOneWidget);
      expect(row(-7), findsNothing);
    }
    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('未找到匹配的患者'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '清空搜索'));
    await tester.pumpAndSettle();
    expect(row(-7), findsOneWidget);
    expect(row(2), findsOneWidget);
    await tester.enterText(find.byType(TextField), '13800000001');
    await tester.pumpAndSettle();
    expect(row(-7), findsOneWidget);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(row(3), findsOneWidget);
  });

  testWidgets('方向键在搜索框中导航并 Enter 返回，改关键词重置游标', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Patient?>[];
    await mountPicker(tester, results);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.enterText(find.byType(TextField), '林晓');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(results.single?.id, 3);
  });

  testWidgets('长列表键盘导航滚动到可见范围，2000 位患者不全部构建', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Patient?>[];
    final patients = List.generate(2000,
        (i) => examplePatients()[1].copyWith(id: i + 10, name: '示例患者 $i'));
    await mountPicker(tester, results, patients: patients);
    expect(find.byType(InkWell).evaluate().length, lessThan(40));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(row(2009).hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(results.single?.id, 2009);
  });

  for (final method in ['cancel', 'close', 'barrier', 'escape', 'back']) {
    testWidgets('$method 不更改选中患者，重开仍高亮原选择', (tester) async {
      viewport(tester, const Size(1200, 900));
      final results = <Patient?>[];
      await mountPicker(tester, results, selectedId: 2);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      switch (method) {
        case 'cancel':
          await tester.tap(find.widgetWithText(OutlinedButton, '取消'));
        case 'close':
          await tester.tap(find.byTooltip('关闭'));
        case 'barrier':
          await tester.tapAt(const Offset(5, 5));
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'back':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(results, [null]);
      await tester.tap(find.text('打开患者选择'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    });
  }

  testWidgets('关闭动画期间旧行回调只返回一次，不弹出下层页面', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Patient?>[];
    await mountPicker(tester, results);
    final callback = tester.widget<InkWell>(row(-7)).onTap;
    callback?.call();
    callback?.call();
    await tester.pumpAndSettle();
    expect(results.length, 1);
    expect(find.text('打开患者选择'), findsOneWidget);
  });

  for (final subtitle in ['为本次预约选择患者', '为本次财务记录选择患者']) {
    testWidgets('$subtitle，已选 ID 高亮且返回负 ID 原对象', (tester) async {
      viewport(tester, const Size(1200, 900));
      final results = <Patient?>[];
      await mountPicker(tester, results, subtitle: subtitle, selectedId: -7);
      expect(find.text(subtitle), findsOneWidget);
      final avatarFemale = tester.widget<Text>(find.text('林').first);
      expect(
          avatarFemale.style?.color, MedicalSemanticColors.patientFemaleMuted);
      final avatarMale = tester.widget<Text>(find.text('陈'));
      expect(avatarMale.style?.color, MedicalSemanticColors.patientMaleMuted);
      await tester.tap(row(-7));
      await tester.pumpAndSettle();
      expect(results.single?.id, -7);
    });
  }

  testWidgets('空库、未知性别、缺失电话病历号不显示 null', (tester) async {
    viewport(tester, const Size(1200, 900));
    await mountPicker(tester, <Patient?>[], patients: []);
    expect(find.text('暂无患者数据'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(find.byType(PatientSelectionDialog), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await mountPicker(tester, <Patient?>[], patients: [
      Patient(
          id: 9,
          name: '',
          age: 0,
          gender: '',
          phone: '',
          firstVisitDate: DateTime(2025))
    ]);
    expect(find.text('未设置'), findsOneWidget);
    expect(find.text('未填写'), findsOneWidget);
    expect(find.text('?'), findsOneWidget);
    expect(find.text('null'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final variant in WindowsThemeVariant.values) {
    testWidgets('主题 ${variant.name} 自动继承，不固定为紫色', (tester) async {
      viewport(tester, const Size(1200, 900));
      await mountPicker(tester, <Patient?>[], variant: variant);
      expect(
          tester.widget<Icon>(find.byIcon(Icons.person_search_outlined)).color,
          AppTheme.resolve(variant).colorScheme.onPrimary);
      expect(tester.widget<Dialog>(find.byType(Dialog)).backgroundColor,
          variant.tokens.elevatedCardBackground);
    });
  }

  for (final size in [
    const Size(1024, 768),
    const Size(740, 650),
    const Size(360, 640)
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('${size.width} × ${size.height}，$scale 倍字体无溢出，取消可见',
          (tester) async {
        viewport(tester, size);
        await mountPicker(tester, <Patient?>[], scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.widgetWithText(OutlinedButton, '取消').hitTestable(),
            findsOneWidget);
        if (tester
                    .getSize(find.byKey(const ValueKey('patient-picker-panel')))
                    .width <
                600 ||
            scale > 1.5) {
          expect(find.text('联系电话'), findsNothing);
        }
        await tester.tap(row(2));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
