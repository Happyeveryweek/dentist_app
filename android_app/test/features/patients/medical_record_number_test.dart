import 'package:dentist_app/features/patients/services/medical_record_number.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('本机库最大病历号与查重分配', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(
      'CREATE TABLE patients (id INTEGER PRIMARY KEY, medical_record_number INTEGER)',
    );
    expect(await maxMedicalRecordNumber(db), 0);
    expect(await allocateMedicalRecordNumber(db), 1);
    await db.insert('patients', {'medical_record_number': 41});
    await db.insert('patients', {'medical_record_number': null});
    expect(await maxMedicalRecordNumber(db), 41);
    expect(await allocateMedicalRecordNumber(db, candidate: 41), 42);
    expect(await allocateMedicalRecordNumber(db, candidate: 50), 50);
    await db.close();
  });

  test('读不到病历号时抛错，不再按 0 继续', () async {
    final provider = PatientProvider();
    await expectLater(provider.getMaxMedicalRecordNumber(), throwsStateError);
  });
}
