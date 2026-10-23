import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/services/data_sync/structure_report.dart';
import 'package:dentist_app/services/data_sync/structure_report_panel.dart';

void main() {
  test('空字符串默认值、无默认值和时间表达式正确区分', () {
    expect(normalizedStructureDefault(null), isNull);
    expect(normalizedStructureDefault("''"), '');
    expect(normalizedStructureDefault("'NULL'"), 'NULL');
    expect(normalizedStructureDefault('NULL', sqlExpression: false), 'NULL');
    expect(
      normalizedStructureDefault('CURRENT_TIMESTAMP()'),
      'CURRENT_TIMESTAMP',
    );
    expect(
      normalizedStructureDefault('(CURRENT_TIMESTAMP)'),
      'CURRENT_TIMESTAMP',
    );
  });
  test('历史报告可识别，损坏的新报告必须显示未完成', () {
    expect(
      StructureReport.readResult({'errors': []}, StructureTarget.mysqlReplica),
      isNull,
    );
    final report = StructureReport.readResult({
      'structureReport': {'bad': 'value'},
    }, StructureTarget.mysqlReplica);
    expect(report?.completed, isFalse);
    expect(report?.count(StructureSeverity.unknown), 1);
  });
  for (final width in [320.0, 400.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('大量诊断按级别与表折叠，宽 $width 字体 $scale 不溢出', (tester) async {
        tester.view.physicalSize = Size(width, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final report = StructureReport(
          target: StructureTarget.mysqlPrimary,
          tables: ['patients'],
          issues: List.generate(
            500,
            (i) => StructureIssue(
              severity: StructureSeverity.difference,
              kind: StructureIssueKind.column,
              table: 'patients',
              field: 'field_$i',
              expected: '文本类型，默认值明确',
              actual: '历史声明，内容保留',
              impact: '兼容差异不阻止保存连接配置',
              suggestion: '先核对用途，再审核修改方案',
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: ListView(
                  children: [
                    StructureReportPanel(report: report),
                    FilledButton(onPressed: () {}, child: const Text('返回设置')),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('一般差异（500）'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('patients'));
        await tester.tap(find.text('patients'));
        await tester.pumpAndSettle();
        expect(find.text('期望：文本类型，默认值明确'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('返回设置'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
