import 'package:dentist_app/data_sources/appointment_data_source.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  for (final amount in <double?>[null, 0, 12.5]) {
    test('只编辑预约备注保留原金额与日期：$amount', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      try {
        final original =
            Appointment(
              id: 1,
              patientId: 1,
              appointmentDate: DateTime(2022, 1, 2, 9, 30),
              cost: amount,
              createdAt: DateTime(2022, 1, 1),
              notes: '旧备注',
            ).toMap();
        await db.execute(
          'CREATE TABLE appointments (${original.keys.map((k) => k == 'id'
              ? 'id INTEGER PRIMARY KEY'
              : k == 'patient_id'
              ? 'patient_id INTEGER'
              : k == 'cost'
              ? 'cost REAL'
              : '$k TEXT').join(',')})',
        );
        await db.insert('appointments', original);
        final loaded = Appointment.fromMap(
          (await db.query('appointments')).single,
        );
        await SqliteAppointmentDataSource(
          db,
        ).updateAppointment(loaded.copyWith(notes: '手工改备注'));
        final saved = (await db.query('appointments')).single;
        expect(saved['cost'], amount);
        expect(saved['created_at'], original['created_at']);
        expect(saved['appointment_date'], original['appointment_date']);
        expect(saved['appointment_time'], original['appointment_time']);
        expect(saved['notes'], '手工改备注');
      } finally {
        await db.close();
      }
    });
  }
  test('费用为空与明确填写 0 含义不同，无效输入不能默认变为 0', () {
    final raw =
        Appointment(
          patientId: 1,
          appointmentDate: DateTime(2022, 1, 2),
        ).toMap();
    expect(Appointment.fromMap(raw).cost, isNull);
    expect(Appointment.fromMap({...raw, 'cost': 0}).cost, 0);
    expect(
      () => Appointment.fromMap({...raw, 'cost': 'invalid'}),
      throwsFormatException,
    );
  });
}
