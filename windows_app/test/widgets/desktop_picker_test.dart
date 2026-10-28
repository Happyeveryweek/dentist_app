import 'package:dentist_app_windows/features/appointments/widgets/appointment_time_picker.dart';
import 'package:dentist_app_windows/features/patients/widgets/patient_form_fields.dart';
import 'package:dentist_app_windows/features/medical_records/widgets/medical_record_form_date_field.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/desktop_picker.dart';
import 'package:dentist_app_windows/widgets/modern_date_picker.dart';
import 'package:dentist_app_windows/widgets/reusable_date_range_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final surface = find.byKey(const ValueKey('desktop-picker-surface'));
final dateInput = find.widgetWithText(TextField, '输入日期');
Finder day(String value) => find.byKey(ValueKey('calendar-day-$value')).first;
Future<void> mount(WidgetTester tester,
    {String type = 'date',
    Alignment alignment = Alignment.topLeft,
    double scale = 1,
    bool banner = false,
    void Function(Object?)? result,
    bool asyncEntry = false}) async {
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: Column(children: [
            if (banner) const SizedBox(height: 56),
            Expanded(child: child ?? const SizedBox.shrink())
          ])),
      home: Scaffold(
          body: Padding(
              padding: const EdgeInsets.all(28),
              child: Align(
                  alignment: alignment,
                  child: Builder(
                      builder: (anchorContext) => SizedBox(
                          key: const ValueKey('picker-anchor'),
                          width: 260,
                          height: 42,
                          child: OutlinedButton(
                            onPressed: () =>
                                DesktopPicker.at(anchorContext, () async {
                              if (asyncEntry) {
                                await Future<void>.delayed(
                                    const Duration(milliseconds: 1));
                              }
                              Object? value;
                              switch (type) {
                                case 'date':
                                  value = await ModernDatePickerDialog.show(
                                      anchorContext,
                                      initialDate: DateTime(2026, 10, 27),
                                      firstDate: DateTime(2026, 10, 10, 8),
                                      lastDate: DateTime(2026, 11, 10, 20));
                                case 'time':
                                  value = await ModernTimePickerDialog.show(
                                      anchorContext,
                                      initialTime:
                                          const TimeOfDay(hour: 9, minute: 0));
                                case 'custom-time':
                                  value = await ModernTimePickerDialog.show(
                                      anchorContext,
                                      initialTime:
                                          const TimeOfDay(hour: 9, minute: 7));
                                case 'range':
                                  value = await ReusableDateRangePicker.show(
                                      anchorContext,
                                      start: DateTime(2026, 10, 1),
                                      end: DateTime(2026, 10, 27));
                              }
                              result?.call(value);
                            }),
                            child: const Text('打开选择器'),
                          ))))))));
  await tester.tap(find.text('打开选择器'));
  await tester.pumpAndSettle();
}

void viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('窗口缩放后重新对齐当前筛选入口，不丢失范围输入', (tester) async {
    viewport(tester, const Size(1200, 900));
    await mount(tester, type: 'range', alignment: Alignment.topRight);
    await tester.enterText(find.byType(TextField).first, '2026-10-12');
    tester.view.physicalSize = const Size(800, 700);
    await tester.pumpAndSettle();
    expect(
        tester.getRect(surface).right,
        closeTo(
            tester.getRect(find.byKey(const ValueKey('picker-anchor'))).right,
            1));
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        '2026-10-12');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tab 在浮层内循环，不移到下层页面', (tester) async {
    viewport(tester, const Size(1200, 900));
    await mount(tester);
    for (int i = 0; i < 70; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      bool inside = false;
      FocusManager.instance.primaryFocus?.context
          ?.visitAncestorElements((element) {
        if (element.widget is DesktopPickerPanel) inside = true;
        return !inside;
      });
      expect(inside, isTrue, reason: 'Tab $i 应保持在选择器内');
    }
  });

  for (final banner in [false, true]) {
    testWidgets('日期贴输入框左下方，带离线横幅=$banner 时仍对齐', (tester) async {
      viewport(tester, const Size(1200, 900));
      await mount(tester, banner: banner, asyncEntry: true);
      final anchor =
              tester.getRect(find.byKey(const ValueKey('picker-anchor'))),
          panel = tester.getRect(surface);
      expect(panel.left, closeTo(anchor.left, 1));
      expect(panel.top - anchor.bottom, closeTo(8, 1));
      final route =
          ModalRoute.of(tester.element(find.byType(ModernDatePickerDialog)));
      expect(route?.barrierColor, Colors.transparent);
    });
  }
  testWidgets('底部入口向上展开，右侧范围入口右对齐', (tester) async {
    viewport(tester, const Size(1200, 900));
    await mount(tester, alignment: Alignment.bottomLeft);
    final anchor = tester.getRect(find.byKey(const ValueKey('picker-anchor'))),
        panel = tester.getRect(surface);
    expect(anchor.top - panel.bottom, closeTo(8, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await mount(tester, type: 'range', alignment: Alignment.topRight);
    expect(tester.getRect(surface).right,
        tester.getRect(find.byKey(const ValueKey('picker-anchor'))).right);
  });
  testWidgets('有效日期点击即返回，首末日期包含端点且不可选越界日期', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, result: results.add);
    expect(tester.widget<TextButton>(day('2026-10-09')).onPressed, isNull);
    expect(tester.widget<TextButton>(day('2026-10-10')).onPressed, isNotNull);
    await tester.tap(day('2026-10-28'));
    await tester.pumpAndSettle();
    expect(results.single, DateTime(2026, 10, 28));
    expect(surface, findsNothing);
  });
  testWidgets('手动输入校验真实日历与范围，Enter 带入且支持原日期格式', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, result: results.add);
    await tester.enterText(find.byType(TextField), '2026-02-30');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('请输入有效日期，例如 2026-10-27'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2026-10-01');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('日期不在可选范围内'), findsOneWidget);
    expect(results, isEmpty);
    await tester.enterText(find.byType(TextField), '2026/10/30');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(results.single, DateTime(2026, 10, 30));
  });
  testWidgets('月年快捷选择不应用，取消和遮罩保持原值', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, result: results.add);
    await tester.tap(find.text('2026 年 10 月'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButton<int>), findsOneWidget);
    await tester.tap(find.text('11 月'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(results, [null]);
    await tester.tap(find.text('打开选择器'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1180, 880));
    await tester.pumpAndSettle();
    expect(results, [null, null]);
  });
  testWidgets('时间暂选后确认，保留四个分钟选项与返回值', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, type: 'time', result: results.add);
    expect(find.byKey(const ValueKey('picker-minute-45')).hitTestable(),
        findsOneWidget);
    final hour = find.byKey(const ValueKey('picker-hour-14'));
    await tester.scrollUntilVisible(hour, 90,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(hour);
    await tester.tap(find.byKey(const ValueKey('picker-minute-30')));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.tap(find.text('确定时间'));
    await tester.pumpAndSettle();
    expect(results.single, const TimeOfDay(hour: 14, minute: 30));
  });
  testWidgets('时间手填不接收无效或新分钟刻度，已有非整刻值可保留', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, type: 'time', result: results.add);
    await tester.enterText(find.byType(TextField), '25:00');
    await tester.tap(find.text('确定时间'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.enterText(find.byType(TextField), '10:12');
    await tester.tap(find.text('确定时间'));
    await tester.pumpAndSettle();
    expect(find.text('分钟请选择 00、15、30、45'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await mount(tester, type: 'custom-time', result: results.add);
    await tester.tap(find.text('确定时间'));
    await tester.pumpAndSettle();
    expect(results.last, const TimeOfDay(hour: 9, minute: 7));
  });
  testWidgets('日期范围在同一面板选择两端，应用前不回填，反向点击正常归一', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, type: 'range', result: results.add);
    expect(find.byType(DesktopCalendar), findsNWidgets(2));
    await tester.tap(day('2026-10-20'));
    await tester.pumpAndSettle();
    await tester.tap(day('2026-10-15'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    final range = results.single as DateTimeRange;
    expect(range.start, DateTime(2026, 10, 15));
    expect(range.end, DateTime(2026, 10, 20));
  });
  testWidgets('范围手填顺序校验与取消、预设仅暂选', (tester) async {
    viewport(tester, const Size(1200, 900));
    final results = <Object?>[];
    await mount(tester, type: 'range', result: results.add);
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '2026-11-01');
    await tester.enterText(fields.last, '2026-10-01');
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    expect(find.textContaining('开始日期不能晚于结束日期'), findsOneWidget);
    await tester.tap(find.text('上月'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(results, [null]);
  });
  testWidgets('真实患者首诊字段和病历字段走公共锚点入口', (tester) async {
    viewport(tester, const Size(1200, 900));
    for (final medical in [false, true]) {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.standardTheme(),
          home: Scaffold(
              body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                      width: 280,
                      child: medical
                          ? MedicalRecordFormDateField(
                              label: '病历日期',
                              value: DateTime(2026, 10, 27),
                              onChanged: (_) {})
                          : PatientFormDateField(
                              labelText: '首诊日期',
                              date: DateTime(2026, 10, 27),
                              onTap: () => ModernDatePickerDialog.show(
                                  tester.element(
                                      find.byType(PatientFormDateField)),
                                  initialDate: DateTime(2026, 10, 27))))))));
      await tester.tap(find.text(medical ? '2026年10月27日' : '2026-10-27'));
      await tester.pumpAndSettle();
      expect(surface, findsOneWidget);
      expect(tester.getRect(surface).left, lessThan(40));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });
  for (final type in ['date', 'time', 'range']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$type 在小窗口与 $scale 倍字体内可滚动到操作区', (tester) async {
        viewport(tester, const Size(400, 640));
        await mount(tester,
            type: type, alignment: Alignment.bottomRight, scale: scale);
        final rect = tester.getRect(surface);
        expect(rect.left, greaterThanOrEqualTo(16));
        expect(rect.right, lessThanOrEqualTo(384));
        expect(rect.bottom, lessThanOrEqualTo(624));
        final action = find.text(type == 'date'
            ? '取消'
            : type == 'time'
                ? '确定时间'
                : '应用');
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
