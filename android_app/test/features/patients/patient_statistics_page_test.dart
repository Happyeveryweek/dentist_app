import 'dart:convert';
import 'package:dentist_app/features/patients/widgets/patient_statistics_page.dart';
import 'package:dentist_app/features/patients/widgets/patient_statistics_distribution_card.dart';
import 'package:dentist_app/features/patients/widgets/patient_statistics_style.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Patient sample(
  int id, {
  String? address,
  String gender = '女',
  DateTime? date,
  String? dental,
}) => Patient(
  id: id,
  medicalRecordNumber: 1000 + id,
  name: '测试患者$id',
  age: 31,
  gender: gender,
  phone: '',
  address: address,
  firstVisitDate: date ?? DateTime.now(),
  dentalCondition: dental,
);

Future<void> openPage(
  WidgetTester tester, {
  Future<List<Patient>> Function()? load,
  double scale = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
      home: PatientStatisticsPage(
        loadPatients: load ?? () async => [sample(1)],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> changeTab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(Tab, label));
  await tester.pumpAndSettle();
}

Finder distribution(PatientDistributionKind kind) => find.byWidgetPredicate(
  (widget) =>
      widget is PatientStatisticsDistributionCard && widget.kind == kind,
);

void main() {
  testWidgets('按设计四项指标两列显示，三个标签切换，两个折线图及三个环形图', (tester) async {
    await openPage(tester);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(PatientStatsMetric), findsNWidgets(4));
    expect(
      tester.getTopLeft(find.widgetWithText(PatientStatsMetric, '患者总数')).dy,
      tester.getTopLeft(find.widgetWithText(PatientStatsMetric, '平均年龄')).dy,
    );
    expect(
      tester.getTopLeft(find.widgetWithText(PatientStatsMetric, '男性患者')).dy,
      tester.getTopLeft(find.widgetWithText(PatientStatsMetric, '女性患者')).dy,
    );
    expect(find.byType(LineChart), findsNWidgets(2));
    expect(find.byType(BarChart), findsNothing);
    await changeTab(tester, '就诊趋势');
    expect(find.byType(LineChart), findsNWidgets(2));
    await changeTab(tester, '人群分布');
    expect(find.byType(PieChart), findsNWidgets(3));
    expect(find.text('未填写／其他性别单列，占比按患者总数计算。'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('读取失败可重试，窄屏大字体可切日期、查看患者列表', (tester) async {
    var attempts = 0;
    await openPage(
      tester,
      size: const Size(320, 700),
      scale: 1.5,
      load: () async {
        if (++attempts == 1) throw StateError('隔离读取失败');
        return [sample(1)];
      },
    );
    expect(find.text('患者统计加载失败，请重试'), findsOneWidget);
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '本月'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('patient-stats-total')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('patient-stats-total')));
    await tester.pumpAndSettle();
    expect(find.text('测试患者1'), findsOneWidget);
    expect(find.text('病历号 1001 · 女 · 31 岁'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空数据三个分布显示零及空态，不生成 NaN 或布局异常', (tester) async {
    await openPage(tester, load: () async => []);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('patient-stats-total')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    await changeTab(tester, '人群分布');
    expect(find.byType(PieChart), findsNWidgets(3));
    expect(find.text('所选日期范围暂无患者'), findsNWidgets(3));
    expect(find.textContaining('NaN'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320 宽双倍字体：性别可筛选，地址可下钻且继续查看患者', (tester) async {
    await openPage(
      tester,
      size: const Size(320, 700),
      scale: 2,
      load: () async => [sample(42, address: '濮阳市华龙区示例村')],
    );
    expect(tester.takeException(), isNull);
    await changeTab(tester, '人群分布');
    final female = find.descendant(
      of: distribution(PatientDistributionKind.gender),
      matching: find.text('女'),
    );
    await tester.ensureVisible(female);
    await tester.pumpAndSettle();
    await tester.tap(female);
    await tester.pumpAndSettle();
    expect(find.text('测试患者42'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭面板'));
    await tester.pumpAndSettle();
    final city = find.descendant(
      of: distribution(PatientDistributionKind.address),
      matching: find.text('濮阳市'),
    );
    await tester.ensureVisible(city);
    await tester.pumpAndSettle();
    await tester.tap(city);
    await tester.pumpAndSettle();
    expect(find.text('濮阳市 · 详细地址'), findsOneWidget);
    await tester.tap(find.text('濮阳市华龙区示例村'));
    await tester.pumpAndSettle();
    expect(find.text('测试患者42'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('日期范围在标签切换及刷新后保持，刷新不重置当前标签', (tester) async {
    var loads = 0;
    await openPage(
      tester,
      load: () async {
        loads++;
        return [sample(1)];
      },
    );
    await tester.tap(find.widgetWithText(ChoiceChip, '上个月'));
    await tester.pumpAndSettle();
    final label =
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('patient-stats-date-range')),
                matching: find.textContaining(' — '),
              ),
            )
            .data;
    await changeTab(tester, '就诊趋势');
    await tester.tap(find.byTooltip('刷新统计'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 1);
    expect(find.text(label ?? ''), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '上个月'))
          .selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('地址默认前五项，可以展开全部和收起，未知性别单列', (tester) async {
    await openPage(
      tester,
      load:
          () async => [
            for (var i = 0; i < 7; i++)
              sample(i, address: '示例村$i', gender: i == 6 ? '' : '女'),
          ],
    );
    await changeTab(tester, '人群分布');
    expect(find.text('示例村6'), findsNothing);
    final expand = find.byKey(const ValueKey('patient-stats-expand-address'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.text('示例村6'), findsOneWidget);
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.text('示例村6'), findsNothing);
    expect(find.text('未填写／其他性别单列，占比按患者总数计算。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击初诊折线当月数据点，打开对应月份患者列表', (tester) async {
    final now = DateTime.now();
    await openPage(
      tester,
      load:
          () async => [
            for (var i = 0; i < 6; i++)
              sample(i, date: DateTime(now.year, now.month - i, 1)),
          ],
    );
    final chart = find.byType(LineChart).first;
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    final rect = tester.getRect(chart);
    await tester.tapAt(Offset(rect.right - 2, rect.top + 2));
    await tester.pumpAndSettle();
    expect(find.text('测试患者0'), findsOneWidget);
    expect(find.text('共 1 人'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('异常历史日期有简短提示，说明面板可核对，原始牙位不改变', (tester) async {
    final raw = jsonEncode({'date-0': 'bad', 'chart1-top-left-0': '6'});
    final patient = sample(1, dental: raw);
    await openPage(tester, load: () async => [patient]);
    await tester.tap(find.text('1 项历史日期未计入趋势 · 查看说明'));
    await tester.pumpAndSettle();
    expect(find.textContaining('有 1 项历史牙位日期无法解析'), findsOneWidget);
    expect(patient.dentalCondition, raw);
    expect(tester.takeException(), isNull);
  });
}
