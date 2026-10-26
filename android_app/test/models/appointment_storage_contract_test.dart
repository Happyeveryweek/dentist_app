import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/models/database_models.dart' show Appointment;

void main() {
  Map<String, dynamic> row(Object? time) => {
    'id': 1,
    'patient_id': 1,
    'appointment_date': '2026-10-25 08:15:00',
    'appointment_time': time,
    'created_at': '2026-10-20 10:00:00',
    'updated_at': '2026-10-20 10:00:00',
  };
  test('MySQL Duration 和显式零点可正确读取', () {
    expect(
      Appointment.fromMap(
        row(const Duration(hours: 9, minutes: 30)),
      ).appointmentDate,
      DateTime(2026, 10, 25, 9, 30),
    );
    expect(
      Appointment.fromMap(row('00:00:00')).appointmentDate,
      DateTime(2026, 10, 25),
    );
    expect(
      Appointment.fromMap(row('9:30')).toMap()['appointment_time'],
      '09:30:00',
    );
  });
  test('未提供独立时间时保留日期字段中的时间', () {
    for (final value in [null, '']) {
      expect(
        Appointment.fromMap(row(value)).appointmentDate,
        DateTime(2026, 10, 25, 8, 15),
      );
    }
  });
  test('非法独立时间明确拒绝，不能静默变为零点', () {
    for (final value in [
      '24:00:00',
      '09:60',
      '09:30:60',
      'bad',
      930,
      const Duration(days: 1),
      const Duration(seconds: -1),
    ]) {
      expect(() => Appointment.fromMap(row(value)), throwsFormatException);
    }
  });
  test('日期与独立时间字段组合读取，复制和写回保留原预约时间', () {
    final appointment = Appointment.fromMap({
      'id': 1,
      'patient_id': 1,
      'appointment_date': '2026-10-25 00:00:00',
      'appointment_time': '09:30:00',
      'status': 'scheduled',
      'created_at': '2026-10-20 10:00:00',
      'updated_at': '2026-10-20 10:00:00',
    });
    expect(appointment.appointmentDate, DateTime(2026, 10, 25, 9, 30));
    final updated = appointment.copyWith(notes: '仅修改备注').toMap();
    expect(updated['appointment_time'], '09:30:00');
  });
}
