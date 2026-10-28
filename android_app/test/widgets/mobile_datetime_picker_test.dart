import 'package:dentist_app/features/appointments/widgets/time_picker_dialog.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/features/financial/widgets/charge_info_section.dart';
import 'package:dentist_app/features/patients/widgets/patient_dental_editor.dart';
import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';
import 'package:dentist_app/widgets/modern_date_range_picker.dart';
import 'package:dentist_app/widgets/picker_sheet.dart';
import 'package:dentist_app/widgets/reusable_date_range_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const _confirm = ValueKey('picker-confirm');
const _toggle = ValueKey('picker-input-toggle');

void main() {
  setUpAll(() => initializeDateFormatting('zh_CN'));

  Future<void> host(
    WidgetTester tester,
    Widget picker, {
    ValueChanged<Object?>? returned,
    Size size = const Size(393, 852),
    double scale = 1,
    double keyboard = 0,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                viewInsets: EdgeInsets.only(bottom: keyboard),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
        home: Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  key: const ValueKey('open-picker'),
                  onPressed: () async {
                    final result = await showPickerSheet<Object>(
                      context: context,
                      builder: (_) => picker,
                    );
                    returned?.call(result);
                  },
                  child: const Text('打开'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-picker')));
    await tester.pumpAndSettle();
  }

  Widget date({DateTime? first, DateTime? last}) => ModernDatePickerDialog(
    initialDate: DateTime(2026, 10, 15),
    firstDate: first ?? DateTime(2020),
    lastDate: last ?? DateTime(2100),
    accentColor: AppTheme.financeAccent,
    title: '选择收费日期',
  );

  Widget range({void Function(DateTime, DateTime)? onSelected}) =>
      ModernDateRangePicker(
        initialStartDate: DateTime(2026, 10, 1),
        initialEndDate: DateTime(2026, 10, 27),
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
        accentColor: AppTheme.financeAccent,
        onDateRangeSelected: onSelected ?? (_, _) {},
      );

  Future<void> inputDate(
    WidgetTester tester,
    String label,
    int year,
    int month,
    int day,
  ) async {
    for (final entry in {'年': '$year', '月': '$month', '日': '$day'}.entries) {
      final field = find.byKey(ValueKey('$label-${entry.key}'));
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
    }
  }

  testWidgets('日期在底部打开且默认不显示手动输入，暂选后确认才返回', (tester) async {
    Object? result;
    await host(tester, date(), returned: (value) => result = value);
    final rect = tester.getRect(find.byKey(const ValueKey('picker-sheet')));
    expect(rect.bottom, 852);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-16')));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 10, 16));
  });

  for (final cancel in ['取消', '关闭', '遮罩', '返回', '下滑']) {
    testWidgets('日期暂选后$cancel不返回新日期', (tester) async {
      var completed = false;
      Object? result;
      await host(
        tester,
        date(),
        returned: (value) {
          completed = true;
          result = value;
        },
      );
      await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-16')));
      await tester.pumpAndSettle();
      switch (cancel) {
        case '取消':
          await tester.tap(find.text('取消'));
        case '关闭':
          await tester.tap(find.byTooltip('关闭选择器'));
        case '遮罩':
          await tester.tapAt(const Offset(10, 30));
        case '返回':
          await tester.binding.handlePopRoute();
        case '下滑':
          await tester.drag(
            find.byKey(const ValueKey('picker-sheet')),
            const Offset(0, 700),
          );
      }
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(result, isNull);
      expect(find.byKey(const ValueKey('open-picker')), findsOneWidget);
    });
  }

  testWidgets('日期上下限作用于日历和手动输入，无效闰日不能提交', (tester) async {
    Object? result;
    await host(
      tester,
      date(first: DateTime(2026, 10, 10), last: DateTime(2026, 10, 20)),
      returned: (v) => result = v,
    );
    expect(
      tester
          .widget<TextButton>(
            find.byKey(const ValueKey('picker-day-2026-10-09')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(
            find.byKey(const ValueKey('picker-day-2026-10-21')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(_toggle));
    await tester.pumpAndSettle();
    await inputDate(tester, '输入日期', 2025, 2, 29);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(find.text('请输入可选范围内的有效日期'), findsOneWidget);
    expect(result, isNull);
    await inputDate(tester, '输入日期', 2026, 10, 21);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await inputDate(tester, '输入日期', 2026, 10, 20);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, DateTime(2026, 10, 20));
  });

  testWidgets('手填闰日再切回日历保留暂选，确认返回正确日期', (tester) async {
    Object? result;
    await host(tester, date(), returned: (v) => result = v);
    await tester.tap(find.byKey(_toggle));
    await tester.pumpAndSettle();
    await inputDate(tester, '输入日期', 2024, 2, 29);
    await tester.tap(find.byKey(_toggle));
    await tester.pumpAndSettle();
    expect(find.text('2024年 2月'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, DateTime(2024, 2, 29));
  });

  testWidgets('年月快捷选择可切换到历史年份和月份', (tester) async {
    await host(tester, date());
    await tester.tap(find.byKey(const ValueKey('picker-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026年'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2024年'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2月'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picker-day-2024-02-29')), findsOneWidget);
  });

  testWidgets('范围选择一个日历内完成，未选齐禁用，确认仅回调一次', (tester) async {
    var calls = 0;
    DateTimeRange? selected;
    Object? result;
    await host(
      tester,
      range(
        onSelected: (s, e) {
          calls++;
          selected = DateTimeRange(start: s, end: e);
        },
      ),
      returned: (v) => result = v,
    );
    await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-05')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(_confirm)).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-03')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(_confirm)).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-09')));
    await tester.pumpAndSettle();
    expect(calls, 0);
    final confirm = tester.widget<FilledButton>(find.byKey(_confirm)).onPressed;
    await tester.tap(find.byKey(_confirm));
    confirm?.call();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(
      selected,
      DateTimeRange(start: DateTime(2026, 10, 3), end: DateTime(2026, 10, 9)),
    );
    expect(result, selected);
  });

  testWidgets('范围预设仍须确认，取消不触发回调', (tester) async {
    var calls = 0;
    await host(tester, range(onSelected: (_, _) => calls++));
    await tester.tap(find.text('上月'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('范围手填拒绝倒序和无效日期，合法同日范围可以提交', (tester) async {
    Object? result;
    await host(tester, range(), returned: (v) => result = v);
    await tester.tap(find.byKey(_toggle));
    await tester.pumpAndSettle();
    await inputDate(tester, '开始日期', 2026, 10, 10);
    await inputDate(tester, '结束日期', 2026, 10, 9);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('请输入有效的起止日期，开始日期不能晚于结束日期'), findsOneWidget);
    await inputDate(tester, '结束日期', 2026, 2, 30);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await inputDate(tester, '结束日期', 2026, 10, 10);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(
      result,
      DateTimeRange(start: DateTime(2026, 10, 10), end: DateTime(2026, 10, 10)),
    );
  });

  testWidgets('时分保留原有非整5分钟，滚轮改变只暂存，确认返回', (tester) async {
    Object? result;
    await host(
      tester,
      const CustomTimePickerDialog(initialTime: TimeOfDay(hour: 9, minute: 37)),
      returned: (v) => result = v,
    );
    expect(find.text('09 : 37'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('picker-wheel-小时')),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    final state = tester.state<CustomTimePickerDialogState>(
      find.byType(CustomTimePickerDialog),
    );
    expect(state.hour, isNot(9));
    expect(result, isNull);
    final expected = TimeOfDay(hour: state.hour, minute: state.minute);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, expected);
  });

  testWidgets('时分手填拒绝越界，允许任意分钟，切换模式保持值', (tester) async {
    Object? result;
    await host(
      tester,
      const CustomTimePickerDialog(initialTime: TimeOfDay(hour: 9, minute: 0)),
      returned: (v) => result = v,
    );
    await tester.tap(find.byKey(_toggle));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('picker-time-小时')), '24');
    await tester.enterText(find.byKey(const ValueKey('picker-time-分钟')), '60');
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(find.text('请输入有效时间：小时 00–23，分钟 00–59'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.byKey(const ValueKey('picker-time-小时')), '23');
    await tester.enterText(find.byKey(const ValueKey('picker-time-分钟')), '59');
    await tester.tap(find.byKey(_toggle));
    await tester.pumpAndSettle();
    expect(find.text('23 : 59'), findsOneWidget);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(result, const TimeOfDay(hour: 23, minute: 59));
  });

  testWidgets('时分取消不提交暂选', (tester) async {
    Object? result;
    await host(
      tester,
      const CustomTimePickerDialog(initialTime: TimeOfDay(hour: 0, minute: 0)),
      returned: (v) => result = v,
    );
    await tester.drag(
      find.byKey(const ValueKey('picker-wheel-分钟')),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  for (final type in ['date', 'time', 'range']) {
    for (final configuration in [
      (320.0, 640.0, 1.0, 0.0),
      (320.0, 640.0, 2.0, 240.0),
      (400.0, 852.0, 2.0, 0.0),
    ]) {
      testWidgets('$type 小屏／大字体／键盘布局 $configuration', (tester) async {
        final (width, height, scale, keyboard) = configuration;
        final picker =
            type == 'date'
                ? date()
                : type == 'range'
                ? range()
                : const CustomTimePickerDialog(
                  initialTime: TimeOfDay(hour: 9, minute: 0),
                );
        await host(
          tester,
          picker,
          size: Size(width, height),
          scale: scale,
          keyboard: keyboard,
        );
        expect(tester.takeException(), isNull);
        var button = tester.getRect(find.byKey(_confirm));
        expect(button.bottom, lessThanOrEqualTo(height - keyboard));
        expect(button.top, greaterThan(0));
        await tester.tap(find.byKey(_toggle));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        button = tester.getRect(find.byKey(_confirm));
        expect(button.bottom, lessThanOrEqualTo(height - keyboard));
        expect(button.top, greaterThan(0));
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('财务列表范围入口保留主题和返回契约，不再嵌套日期弹窗', (tester) async {
    DateTimeRange? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed: () async {
                  result = await ReusableDateRangePicker.show(
                    context,
                    theme: ThemeData(colorSchemeSeed: AppTheme.financeAccent),
                    start: DateTime(2026, 10, 1),
                    end: DateTime(2026, 10, 27),
                  );
                },
                child: const Text('打开范围'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('打开范围'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(PickerSheet), findsOneWidget);
    expect(
      tester.widget<PickerSheet>(find.byType(PickerSheet)).accent,
      ThemeData(colorSchemeSeed: AppTheme.financeAccent).colorScheme.primary,
    );
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(
      result,
      DateTimeRange(start: DateTime(2026, 10, 1), end: DateTime(2026, 10, 27)),
    );
  });

  testWidgets('实际收费日期入口贴底、带入当前值，确认后重新打开恢复选择', (tester) async {
    final controllers = List.generate(5, (_) => TextEditingController());
    final focusNodes = List.generate(3, (_) => FocusNode());
    controllers.first.text = '2026-10-16';
    addTearDown(() {
      for (final c in controllers) {
        c.dispose();
      }
      for (final f in focusNodes) {
        f.dispose();
      }
    });
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ChargeInfoSection(
              chargeDateController: controllers[0],
              itemNameController: controllers[1],
              receivableAmountController: controllers[2],
              collectedAmountController: controllers[3],
              processingFeeController: controllers[4],
              paymentMethod: null,
              receivableFocusNode: focusNodes[0],
              collectedFocusNode: focusNodes[1],
              processingFocusNode: focusNodes[2],
              onPaymentMethodChanged: (_) {},
              itemNameValidator: (_) => null,
              receivableValidator: (_) => null,
              collectedValidator: (_) => null,
              processingValidator: (_) => null,
            ),
          ),
        ),
      ),
    );
    final field = find.byWidgetPredicate(
      (w) => w is TextFormField && w.controller == controllers[0],
    );
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('picker-sheet'))).bottom,
      852,
    );
    expect(
      tester.widget<PickerSheet>(find.byType(PickerSheet)).accent,
      AppTheme.financeAccent,
    );
    expect(find.textContaining('2026年10月16日'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-17')));
    await tester.pumpAndSettle();
    expect(controllers[0].text, '2026-10-16');
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(controllers[0].text, '2026-10-17');
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.textContaining('2026年10月17日'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('患者牙位改日期真实入口使用患者青绿并只更新当前日期', (tester) async {
    List<DentalVisit>? updated;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientDentalEditor(
            initialVisits: [
              DentalVisit(
                date: DateTime(2026, 10, 15),
                charts: [DentalChartData(treatment: '复诊')],
              ),
            ],
            currentDoctor: '示例医生',
            onChanged: (v) => updated = v,
          ),
        ),
      ),
    );
    await tester.tap(find.text('改日期'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PickerSheet>(find.byType(PickerSheet)).accent,
      AppTheme.pagePatient,
    );
    await tester.tap(find.byKey(const ValueKey('picker-day-2026-10-16')));
    await tester.pumpAndSettle();
    expect(updated, isNull);
    await tester.tap(find.byKey(_confirm));
    await tester.pumpAndSettle();
    expect(updated?.single.date, DateTime(2026, 10, 16));
    expect(updated?.single.charts.single.treatment, '复诊');
  });
}
