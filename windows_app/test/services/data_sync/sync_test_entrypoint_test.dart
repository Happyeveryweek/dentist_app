import 'dart:io';

import 'package:dentist_app_windows/features/appointments/widgets/appointment_form_dialog.dart';
import 'package:dentist_app_windows/features/appointments/widgets/appointment_date_time_section.dart';
import 'package:dentist_app_windows/features/patients/widgets/patient_form_dialog.dart';
import 'package:dentist_app_windows/features/users/services/password_service.dart';
import 'package:dentist_app_windows/main_sync_test.dart';
import 'package:dentist_app_windows/services/data_sync/isolated_sync_test_environment.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/utils/app_paths.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  testWidgets('隔离入口真实密码登录并打开复用的患者和预约表单，不初始化旧库', (tester) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = await tester
        .runAsync(() => Directory.systemTemp.createTemp('sync-entry-test-'));
    if (root == null) fail('临时测试目录未创建');
    final password = newSyncHexId();
    late int patientId;
    final session = await tester.runAsync(() async {
      await File('${root.path}/.dental_sync_test')
          .writeAsString('dental_clinic_test');
      await AppPaths.initializeIsolatedSyncTest(root.path);
      final opened = await SyncSessionFactory.openProfile(SyncProfileV2(
          databaseUuid: IsolatedSyncTestEnvironment.databaseUuid,
          deviceId: newSyncHexId(),
          actorUserId: 1,
          reconnectSeconds: 300,
          primaryKind: 'sqlite_surrogate',
          dataDirectory: AppPaths.dataDirectory,
          primarySqlitePath: '${root.path}/primary.sqlite'));
      patientId = await opened.createPatient({
        'name': '保真患者',
        'gender': '男',
        'age': 31,
        'doctor': '会话医生',
        'phone': null,
        'address': '',
        'dental_condition': '{"legacy":"keep"}',
        'medical_history': '保持病史',
        'medical_record_number': 4432,
        'total_cost': '12.50',
        'first_visit_date': '2026-10-18 09:00:00',
        'created_at': '2026-10-18 09:00:00',
        'updated_at': '2026-10-18 09:00:00',
      });
      await opened.cache.update(
          'users',
          {
            'username': IsolatedSyncTestEnvironment.username,
            'password': PasswordService().hashPassword(password),
          },
          where: 'id = ?',
          whereArgs: [1]);
      SyncRuntime.instance.bindSession(opened);
      return opened;
    });
    if (session == null) fail('测试会话未创建');
    Future<void> settleIo() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
        if (i >= 3 && find.byType(LinearProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
    }

    try {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: SyncTestApp(openSession: () async => session)));
      for (var i = 0;
          i < 15 && find.textContaining('使用独立测试账号登录').evaluate().isEmpty;
          i++) {
        await settleIo();
      }
      expect(find.textContaining('使用独立测试账号登录'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, newSyncHexId());
      await tester.tap(find.text('登录测试环境'));
      for (var i = 0;
          i < 15 && find.textContaining('测试账号密码错误').evaluate().isEmpty;
          i++) {
        await settleIo();
      }
      expect(find.textContaining('测试账号密码错误'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, password);
      await tester.tap(find.text('登录测试环境'));
      for (var i = 0;
          i < 10 && find.text('添加患者（可同时预约）').evaluate().isEmpty;
          i++) {
        await settleIo();
      }
      expect(find.text('添加患者（可同时预约）'), findsOneWidget);
      await tester.tap(find.text('保真患者 · ID $patientId'));
      await settleIo();
      expect(find.byType(PatientFormDialog), findsOneWidget);
      await tester.tap(find.text('更新'));
      for (var i = 0;
          i < 20 && find.byType(PatientFormDialog).evaluate().isNotEmpty;
          i++) {
        await settleIo();
      }
      expect(find.byType(PatientFormDialog), findsNothing);
      final raw = await tester.runAsync(() => session.cache
          .query('patients', where: 'id = ?', whereArgs: [patientId]));
      expect(raw?.single['phone'], isNull);
      expect(raw?.single['address'], '');
      expect(raw?.single['dental_condition'], '{"legacy":"keep"}');
      expect(raw?.single['medical_history'], '保持病史');
      await settleIo();
      await tester.tap(find.text('添加患者（可同时预约）'));
      await settleIo();
      expect(find.byType(PatientFormDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(PatientFormDialog))).pop();
      await settleIo();
      await tester.tap(find.text('添加预约'));
      await settleIo();
      expect(find.byType(AppointmentFormDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await tester.runAsync(() => File(AppPaths.databasePath).exists()),
          isFalse);
      await tester.tap(find.text('请选择患者'));
      await settleIo();
      await tester.tap(find.text('保真患者'));
      await settleIo();
      final defaultTime = tester
          .widget<AppointmentDateTimeSection>(
              find.byType(AppointmentDateTimeSection))
          .time;
      final expectedTime =
          '${defaultTime.hour.toString().padLeft(2, '0')}:${defaultTime.minute.toString().padLeft(2, '0')}:00';
      await tester.runAsync(() => session.cache.execute(
          "CREATE TRIGGER fail_appointment_save BEFORE INSERT ON app_local_outbox BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END"));
      await tester.tap(find.text('添加'));
      for (var i = 0;
          i < 20 && find.text('预约保存失败，输入已保留，请重试').evaluate().isEmpty;
          i++) {
        await settleIo();
      }
      expect(find.byType(AppointmentFormDialog), findsOneWidget);
      expect(find.text('预约保存失败，输入已保留，请重试'), findsOneWidget);
      expect(
          tester
              .widget<AppointmentDateTimeSection>(
                  find.byType(AppointmentDateTimeSection))
              .time,
          defaultTime);
      expect(await tester.runAsync(session.listAppointments), isEmpty);
      await tester.runAsync(
          () => session.cache.execute('DROP TRIGGER fail_appointment_save'));
      await tester.tap(find.text('添加'));
      for (var i = 0; i < 20; i++) {
        await settleIo();
      }
      final appointments = await tester.runAsync(session.listAppointments);
      expect(appointments, hasLength(1));
      expect(appointments?.single['appointment_time'], expectedTime);
      expect(appointments?.single['patient_id'], patientId);
      for (final label in [
        '财务',
        '采购',
        '材料',
        '病历模板',
        '治疗方案与医嘱',
        '用户',
        '患者详情与图片病历'
      ]) {
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, label));
        await settleIo();
        expect(find.text('$label · dental_clinic_test'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: label);
        final back = tester.widget<BackButton>(find.byType(BackButton).first);
        back.onPressed?.call();
        await settleIo();
        await tester.pumpAndSettle();
      }
      expect(await tester.runAsync(() => File(AppPaths.databasePath).exists()),
          isFalse);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await SyncRuntime.instance.releaseSession();
        await root.delete(recursive: true);
      });
    }
  });
}
