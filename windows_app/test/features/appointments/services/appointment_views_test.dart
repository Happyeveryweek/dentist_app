import 'package:dentist_app_windows/features/appointments/services/appointment_state_service.dart';
import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/appointment_status.dart';
import 'package:dentist_app_windows/providers/appointment_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Appointment row(int id, DateTime time, [String status = 'scheduled']) =>
    Appointment(id: id, patientId: id, appointmentDate: time, status: status);

void main() {
  late AppointmentStateService state;
  setUp(() {
    state = AppointmentStateService(
        appointmentProvider: AppointmentProvider(),
        now: () => DateTime(2026, 10, 20, 15));
  });
  tearDown(() => state.dispose());

  test('默认待就诊含今天和未来，不混入已完成或昨天', () {
    state.setAppointments([
      row(3, DateTime(2026, 10, 21, 9)),
      row(2, DateTime(2026, 10, 20, 9)),
      row(1, DateTime(2026, 10, 19, 9)),
      row(4, DateTime(2026, 10, 20, 10), 'completed'),
    ]);
    expect(state.filteredAppointments.map((a) => a.id), [2, 3]);
    expect(state.overdueCount, 1);
    expect(state.isFiltering, isFalse);
  });

  test('历史包含所有过去状态、从近到远，逾期入口不修改原状态', () {
    state.setAppointments([
      row(1, DateTime(2026, 10, 18, 9), 'completed'),
      row(2, DateTime(2026, 10, 19, 9)),
      row(3, DateTime(2026, 10, 20)),
      row(4, DateTime(2026, 10, 19, 10), 'cancelled'),
    ]);
    state.selectView(AppointmentView.history);
    expect(state.filteredAppointments.map((a) => a.id), [4, 2, 1]);
    state.showOverdue();
    expect(state.filteredAppointments.map((a) => a.id), [2]);
    expect(state.filteredAppointments.single.status, 'scheduled');
  });

  test('相同时刻按 ID 稳定排序，全部记录可切换升序和筛选状态', () {
    state.selectView(AppointmentView.all);
    state.setAppointments([
      row(3, DateTime(2026, 10, 21)),
      row(2, DateTime(2026, 10, 20)),
      row(1, DateTime(2026, 10, 20)),
      row(4, DateTime(2026, 10, 22), 'missed')
    ]);
    expect(state.filteredAppointments.map((a) => a.id), [4, 3, 1, 2]);
    state.toggleSort();
    expect(state.filteredAppointments.map((a) => a.id), [1, 2, 3, 4]);
    state.selectStatus(AppointmentStatus.missed);
    expect(state.filteredAppointments.map((a) => a.id), [4]);
  });

  test('未来七天包含今天到第七天末尾，自定义区间包含末日毫秒', () {
    state.setAppointments([
      row(1, DateTime(2026, 10, 20)),
      row(2, DateTime(2026, 10, 26, 23, 59, 59, 999)),
      row(3, DateTime(2026, 10, 27))
    ]);
    state.selectDatePreset(AppointmentDatePreset.nextSevenDays);
    expect(state.filteredAppointments.map((a) => a.id), [1, 2]);
    state.selectDateRange(DateTime(2026, 10, 26), DateTime(2026, 10, 26));
    expect(state.filteredAppointments.map((a) => a.id), [2]);
  });

  test('数据刷新保留筛选、排序和有效页码，查询条件改变才回第一页', () {
    state.selectView(AppointmentView.all);
    state.setAppointments(
        List.generate(25, (i) => row(i + 1, DateTime(2026, 10, 20, 9, i))));
    state.setPage(2);
    state.setAppointments(List.from(state.appointments));
    expect(state.currentPage, 2);
    expect(state.view, AppointmentView.all);
    expect(state.sortAscending, isFalse);
    state.setSearchQuery('2026');
    expect(state.currentPage, 1);
  });
}
