import 'package:dentist_app_windows/features/appointments/services/appointment_state_service.dart';
import 'package:dentist_app_windows/features/appointments/widgets/appointment_view_controls.dart';
import 'package:dentist_app_windows/features/appointments/widgets/appointment_list.dart';
import 'package:dentist_app_windows/features/appointments/widgets/appointment_filter_bar.dart';
import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:dentist_app_windows/screens/appointments_screen.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/widgets/compact_dropdown_form_field.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/widgets/data_list/data_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Appointments extends AppointmentProvider {
  @override
  Future<User?> getCurrentUser() async => null;
  @override
  Future<List<Appointment>> getAllAppointments(
          {bool forceRefresh = false}) async =>
      [];
}

void main() {
  testWidgets('预约状态和排序与逾期入口同高，保留下拉选择和排序', (tester) async {
    final state = AppointmentStateService(
        appointmentProvider: AppointmentProvider(),
        now: () => DateTime(2026, 10, 20));
    addTearDown(state.dispose);
    state.setAppointments([
      Appointment(
          id: 3,
          patientId: 1,
          appointmentDate: DateTime(2026, 10, 19),
          status: 'scheduled'),
      Appointment(
          id: 1,
          patientId: 1,
          appointmentDate: DateTime(2026, 10, 25),
          status: 'scheduled'),
      Appointment(
          id: 2,
          patientId: 1,
          appointmentDate: DateTime(2026, 10, 27),
          status: 'scheduled'),
    ]);
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: AnimatedBuilder(
                animation: state,
                builder: (_, __) => AppointmentViewControls(state: state)))));
    await tester.pumpAndSettle();
    final sort = find.byKey(const ValueKey('appointment-time-sort'));
    final status = find.byType(CompactPopupMenuButton<String>);
    final overdue = find.byType(ActionChip);
    expect(tester.getSize(sort).height, tester.getSize(overdue).height);
    expect(tester.getSize(status).height, tester.getSize(overdue).height);
    expect(find.byType(InputDecorator), findsNothing);
    expect(
        tester.widget<CompactPopupMenuButton<String>>(status).enabled, isFalse);
    expect(find.text('时间升序'), findsOneWidget);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(find.text('时间降序 · 较晚在前'));
    await tester.pumpAndSettle();
    expect(find.text('时间降序'), findsOneWidget);
    expect(state.filteredAppointments.map((a) => a.id), [2, 1]);
    expect(find.textContaining('从近到远'), findsNothing);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(find.text('时间升序 · 较早在前'));
    await tester.pumpAndSettle();
    expect(state.filteredAppointments.map((a) => a.id), [1, 2]);
    await tester.tap(find.text('全部记录'));
    await tester.pumpAndSettle();
    await tester.tap(status);
    await tester.pumpAndSettle();
    await tester.tap(find.text('已完成'));
    await tester.pumpAndSettle();
    expect(state.statusFilter?.storageValue, 'completed');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('历史视图在同页切换，逾期入口和窄窗口筛选可用', (tester) async {
    final state = AppointmentStateService(
        appointmentProvider: AppointmentProvider(),
        now: () => DateTime(2026, 10, 20));
    addTearDown(state.dispose);
    state.setAppointments([
      Appointment(
          id: 1,
          patientId: 1,
          appointmentDate: DateTime(2026, 10, 19),
          status: 'scheduled')
    ]);
    for (final width in [1200.0, 800.0, 420.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
              body: AnimatedBuilder(
                  animation: state,
                  builder: (_, __) => AppointmentViewControls(state: state)))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('全部时间'), findsNothing);
      expect(find.text('今天'), findsNothing);
      expect(find.text('未来 7 天'), findsNothing);
      final pendingY = tester.getCenter(find.text('待就诊')).dy;
      expect(tester.getCenter(find.text('历史记录')).dy, pendingY);
      expect(tester.getCenter(find.text('全部记录')).dy, pendingY);
      await tester.tap(find.text('历史记录'));
      await tester.pumpAndSettle();
      expect(state.view, AppointmentView.history);
      expect(state.filteredAppointments.single.id, 1);
      await tester.ensureVisible(find.text('逾期未处理（1）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('逾期未处理（1）'));
      await tester.pumpAndSettle();
      expect(state.overdueOnly, isTrue);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('预约筛选固定在搜索栏下方一行，日期仅保留一个入口', (tester) async {
    final previous = SyncRuntime.instance.requiresConfiguredSession;
    SyncRuntime.instance.requiresConfiguredSession = true;
    addTearDown(
        () => SyncRuntime.instance.requiresConfiguredSession = previous);
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider<AppointmentProvider>(
      create: (_) => _Appointments(),
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const AppointmentsScreen()),
    ));
    await tester.pumpAndSettle();
    final search = tester.getRect(find.byType(AppointmentFilterBar));
    final controls = tester.getRect(find.byType(AppointmentViewControls));
    expect(controls.top, greaterThanOrEqualTo(search.bottom));
    expect(controls.left, search.left - 16);
    expect(find.text('全部时间'), findsOneWidget);
    expect(find.text('今天'), findsNothing);
    expect(find.text('未来 7 天'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('列表按日期分组并标注逾期，不改变原预约状态', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final items = [
      Appointment(
          id: 1, patientId: 1, appointmentDate: today, status: 'scheduled'),
      Appointment(
          id: 2,
          patientId: 1,
          appointmentDate: today.add(const Duration(hours: 1)),
          status: 'scheduled'),
      Appointment(
          id: 3,
          patientId: 1,
          appointmentDate: DateTime(now.year, now.month, now.day - 1),
          status: 'scheduled')
    ];
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: DataListCard(
                columns: appointmentListColumns,
                body: AppointmentList(
                    appointments: items,
                    isLoading: false,
                    onRefresh: () {},
                    onView: (_) {},
                    onEdit: (_) {},
                    onDelete: (_) {},
                    onStatusChanged: (_, __) {})))));
    await tester.pumpAndSettle();
    expect(find.text('今天'), findsOneWidget);
    expect(find.textContaining('逾期未处理'), findsOneWidget);
    expect(items.every((a) => a.status == 'scheduled'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
