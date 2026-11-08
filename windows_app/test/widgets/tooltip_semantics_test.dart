import 'dart:ui' as ui;

import 'package:dentist_app_windows/features/appointments/widgets/appointment_list.dart';
import 'package:dentist_app_windows/features/appointments/widgets/appointment_form_dialog.dart';
import 'package:dentist_app_windows/features/financial/widgets/financial_detail_record_card.dart';
import 'package:dentist_app_windows/features/materials/widgets/material_dropdown_container.dart';
import 'package:dentist_app_windows/features/materials/widgets/material_type_filter_dropdown.dart';
import 'package:dentist_app_windows/features/materials/widgets/material_unit_dropdown.dart';
import 'package:dentist_app_windows/features/patients/widgets/patient_list_item.dart';
import 'package:dentist_app_windows/features/settings/widgets/backup_log_dialog.dart';
import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/backup_log.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/data_list/data_list.dart';
import 'package:dentist_app_windows/widgets/pagination_control.dart';
import 'package:dentist_app_windows/widgets/patient_selection_dialog.dart';
import 'package:dentist_app_windows/widgets/stats/soft_stats_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/semantics_update_recorder.dart';

List<Patient> patientsForTest() => List.generate(
    20,
    (index) => Patient(
        id: index + 1,
        name: '测试患者$index',
        age: 30,
        gender: '男',
        phone: '13800000001',
        medicalRecordNumber: index + 300,
        firstVisitDate: DateTime(2024),
        updatedAt: DateTime(2026, 11, 6)));

class _Patients extends PatientProvider {
  @override
  Future<List<Patient>> getAllPatientsInDataSource(String type) async =>
      patientsForTest();
}

class _Appointments extends AppointmentProvider {
  @override
  Future<List<Appointment>> getAllAppointments(
          {bool forceRefresh = false}) async =>
      [];
}

void main() {
  final binding = SemanticsRecordingBinding();

  Future<void> checkSemantics(
      WidgetTester tester, Future<void> Function() body) async {
    binding.resetRecording();
    final semantics = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    try {
      await body();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      semantics.dispose();
      await tester.binding.setSurfaceSize(null);
    }
  }

  Future<void> hoverTooltips(WidgetTester tester) async {
    final messages = tester
        .widgetList<Tooltip>(find.byType(Tooltip).hitTestable())
        .map((widget) => widget.message)
        .whereType<String>()
        .where((message) => message.isNotEmpty)
        .toSet();
    expect(messages, isNotEmpty);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    try {
      for (final message in messages) {
        final target = find
            .byWidgetPredicate(
                (widget) => widget is Tooltip && widget.message == message)
            .hitTestable()
            .first;
        await mouse.moveTo(tester.getCenter(target));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 200));
        expect(binding.failures, isEmpty, reason: '悬停：$message');
      }
    } finally {
      await mouse.removePointer();
    }
  }

  testWidgets('患者选择弹窗打开及同一患者多列提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      final patients = List.generate(
          20,
          (index) => Patient(
                id: index + 1,
                name: '测试患者$index',
                age: 30,
                gender: '男',
                phone: '13800000001',
                medicalRecordNumber: index + 300,
                firstVisitDate: DateTime(2024),
                updatedAt: DateTime(2026, 11, 6),
              ));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: Builder(builder: (context) {
          return TextButton(
              onPressed: () => showDialog<Patient>(
                    context: context,
                    builder: (_) => PatientSelectionDialog(
                        patients: patients, subtitle: '为本次预约选择患者'),
                  ),
              child: const Text('选择患者'));
        })),
      ));
      await tester.tap(find.text('选择患者'));
      await tester.pumpAndSettle();
      expect(binding.failures, isEmpty, reason: '弹窗打开');
      final mouse =
          await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final message in ['测试患者0', '300', '13800000001', '2026-11-06']) {
        final target = find
            .byWidgetPredicate(
                (widget) => widget is Tooltip && widget.message == message)
            .hitTestable()
            .first;
        await mouse.moveTo(tester.getCenter(target));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 200));
        expect(binding.failures, isEmpty, reason: '悬停：$message');
      }
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(binding.failures, isEmpty, reason: '移除弹窗');
    });
  });

  testWidgets('真实添加预约嵌套患者弹窗，提示显示中搜索、滚动、关闭及重开均可达', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final patients = _Patients();
    final appointments = _Appointments();
    try {
      await checkSemantics(tester, () async {
        await tester.pumpWidget(MultiProvider(
            providers: [
              ChangeNotifierProvider<PatientProvider>.value(value: patients),
              ChangeNotifierProvider<AppointmentProvider>.value(
                  value: appointments),
            ],
            child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(
                    body: Builder(
                        builder: (context) => TextButton(
                            onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => AppointmentFormDialog(
                                    initialDate: DateTime(2026, 11, 7))),
                            child: const Text('新建预约')))))));
        await tester.tap(find.text('新建预约'));
        await tester.pumpAndSettle();
        final input = find.text('搜索姓名 / 病历号…');
        for (var attempt = 0; attempt < 2; attempt++) {
          await tester.tap(input);
          await tester.pumpAndSettle();
          expect(find.byType(PatientSelectionDialog), findsOneWidget);
          await hoverTooltips(tester);
          final picker = find.byType(PatientSelectionDialog);
          await tester.enterText(
              find.descendant(of: picker, matching: find.byType(TextField)),
              '测试患者1');
          await tester.pumpAndSettle();
          await tester.drag(
              find.descendant(of: picker, matching: find.byType(ListView)),
              const Offset(0, -300));
          await tester.pumpAndSettle();
          await tester
              .tap(find.descendant(of: picker, matching: find.byTooltip('关闭')));
          await tester.pumpAndSettle();
          expect(binding.failures, isEmpty, reason: '第 $attempt 次患者选择关闭');
        }
      });
    } finally {
      patients.dispose();
      appointments.dispose();
    }
  });

  testWidgets('财务共用患者弹窗提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: PatientSelectionDialog(
                  patients: patientsForTest(), subtitle: '为本次财务记录选择患者'))));
      await tester.pumpAndSettle();
      await hoverTooltips(tester);
      expect(binding.failures, isEmpty);
    });
  });

  testWidgets('财务详情收费方式及操作提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      final date = DateTime(2026, 11, 7);
      final record = FinancialRecord(
          id: 1,
          patientId: 1,
          totalQuantity: 1,
          createdAt: date,
          updatedAt: date);
      final item = FinancialItem(
          id: 1,
          financialRecordId: 1,
          itemName: '测试收费',
          itemPrice: 100,
          quantity: 1,
          totalPrice: 100,
          processingFee: 0,
          paymentMethod: 'cash',
          chargeDate: date,
          createdAt: date,
          updatedAt: date);
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: ListView(
                  children: List.generate(
                      3,
                      (_) => FinancialDetailRecordCard(
                          record: record,
                          item: item,
                          isDetail: true,
                          onEdit: () {},
                          onDelete: () {}))))));
      await tester.pumpAndSettle();
      await hoverTooltips(tester);
      expect(binding.failures, isEmpty);
    });
  });

  testWidgets('患者管理列表资料及操作提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      final patient = Patient(
          id: 1,
          name: '测试患者',
          age: 30,
          gender: '男',
          phone: '13800000001',
          firstVisitDate: DateTime(2024),
          updatedAt: DateTime(2026, 11, 6));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: DataListCard(
                  columns: patientListColumns,
                  itemCount: 3,
                  itemBuilder: (_, index) => PatientListItem(
                      patient: patient.copyWith(id: index + 1),
                      canEdit: true,
                      canDelete: true,
                      onView: () {},
                      onEdit: () {},
                      onDelete: () {},
                      onEditPermissionDenied: () {},
                      onDeletePermissionDenied: () {})))));
      await tester.pumpAndSettle();
      await hoverTooltips(tester);
      expect(binding.failures, isEmpty);
    });
  });

  testWidgets('预约列表牙位与项目提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      final appointment = Appointment(
          id: 1,
          patientId: 1,
          appointmentDate: DateTime(2026, 11, 7),
          status: 'scheduled',
          treatmentType:
              '{"teethData":[{"topLeft":"12"}],"treatments":["测试治疗项目"]}');
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: DataListCard(
                  columns: appointmentListColumns,
                  itemCount: 3,
                  itemBuilder: (_, index) => AppointmentListRow(
                      appointment: appointment,
                      onView: () {},
                      onEdit: () {},
                      onDelete: () {},
                      onStatusChanged: (_) {})))));
      await tester.pumpAndSettle();
      await hoverTooltips(tester);
      expect(binding.failures, isEmpty);
    });
  });

  for (final kind in ['类型', '单位', '筛选']) {
    testWidgets('材料$kind菜单提示切换不提交孤立节点', (tester) async {
      final controller = TextEditingController(text: '选项0');
      await checkSemantics(tester, () async {
        final items = List.generate(12, (index) => '选项$index');
        final Widget input = switch (kind) {
          '类型' => MaterialDropdownContainer(
              value: '选项0', items: items, onChanged: (_) {}),
          '单位' => MaterialUnitDropdown(
              controller: controller, options: items, onSelected: (_) {}),
          _ => MaterialTypeFilterDropdown(
              value: '选项0', items: ['全部', ...items], onChanged: (_) {}),
        };
        await tester.pumpWidget(MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
                body: Center(child: SizedBox(width: 300, child: input)))));
        await tester
            .tap(kind == '单位' ? find.byTooltip('常用单位') : find.byWidget(input));
        await tester.pumpAndSettle();
        await hoverTooltips(tester);
        expect(binding.failures, isEmpty);
      });
      controller.dispose();
    });
  }

  testWidgets('备份日志路径及操作提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: BackupLogDialog(
                  logs: List.generate(
                      3,
                      (index) => BackupLog(
                          backupDate: DateTime(2026, 11, 7),
                          backupPath: 'test-backups/backup-$index.sqlite',
                          success: true))))));
      await tester.pumpAndSettle();
      await hoverTooltips(tester);
      expect(binding.failures, isEmpty);
    });
  });

  for (final kind in ['行操作', '统计', '标准图标']) {
    for (final enabled in [true, false]) {
      testWidgets('公共$kind按钮${enabled ? '可用' : '禁用'}提示不提交孤立节点', (tester) async {
        await checkSemantics(tester, () async {
          final onPressed = enabled ? () {} : null;
          final children = switch (kind) {
            '行操作' => [
                GhostIconButton(
                    icon: Icons.edit, tooltip: '编辑', onPressed: onPressed),
                GhostIconButton(
                    icon: Icons.delete, tooltip: '删除', onPressed: onPressed),
              ],
            '统计' => [
                SoftStatsIconBtn(
                    icon: Icons.refresh, tooltip: '刷新', onTap: onPressed),
                SoftStatsIconBtn(
                    icon: Icons.close, tooltip: '关闭', onTap: onPressed),
              ],
            _ => [
                IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: '查询',
                    onPressed: onPressed),
                IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: '添加',
                    onPressed: onPressed),
              ],
          };
          await tester.pumpWidget(MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                  body: ListView(children: [Row(children: children)]))));
          await tester.pumpAndSettle();
          await hoverTooltips(tester);
          expect(binding.failures, isEmpty);
        });
      });
    }
  }

  testWidgets('公共分页及跳页提示切换不提交孤立节点', (tester) async {
    await checkSemantics(tester, () async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: Align(
                  alignment: Alignment.bottomCenter,
                  child: PaginationControl(
                      currentPage: 2,
                      pageSize: 10,
                      totalRecords: 100,
                      onPageChanged: (_) {},
                      onPageSizeChanged: (_) {})))));
      await tester.pumpAndSettle();
      await hoverTooltips(tester);
      expect(binding.failures, isEmpty);
    });
  });
}
