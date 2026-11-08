import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/data_sources/sqlite_financial_data_source.dart';
import 'package:dentist_app_windows/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';

class _Reads extends Fake implements Database {
  _Reads(this.database);
  @override
  final Database database;
  int queries = 0;
  int patientRows = 0;
  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql,
      [List<Object?>? arguments]) async {
    queries++;
    final rows = await database.rawQuery(sql, arguments);
    if (sql.contains('FROM patients p')) patientRows += rows.length;
    return rows;
  }
}

void main() {
  late Database database;
  late _Reads reads;
  late PatientSyncSession session;
  setUpAll(() {
    sqfliteFfiInit();
  });
  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute(
        'CREATE TABLE patients (id INTEGER PRIMARY KEY, name TEXT, age INTEGER, gender TEXT, first_visit_date TEXT, created_at TEXT, updated_at TEXT, total_cost REAL)');
    await database.execute(
        'CREATE TABLE app_local_row_state (table_name TEXT, record_id INTEGER, revision INTEGER)');
    await database.execute(
        'CREATE TABLE financial_records (id INTEGER PRIMARY KEY, patient_id INTEGER, total_quantity INTEGER, notes TEXT, created_at TEXT, updated_at TEXT)');
    final batch = database.batch();
    for (var id = 1; id <= 1000; id++) {
      batch.insert('patients', {
        'id': id,
        'name': '患者$id',
        'age': 30,
        'gender': '男',
        'first_visit_date': '2026-01-01 00:00:00',
        'created_at': '2026-01-01 00:00:00',
        'updated_at': '2026-01-01 00:00:00',
        'total_cost': 0
      });
    }
    await batch.commit(noResult: true);
    reads = _Reads(database);
    session = PatientSyncSession(
        store: MemoryPrimaryStore(
            databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'),
        cache: reads,
        databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        actorUserId: 1,
        registry: SyncTableRegistry.instance,
        reconnectSeconds: 30)
      ..snapshotComplete = true;
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncRuntime.instance.session = session;
  });
  tearDown(() async {
    SyncRuntime.instance.session = null;
    await database.close();
  });

  test('当前页两位患者只读取两行，空ID不发查询，保留行版本', () async {
    await database.insert('app_local_row_state',
        {'table_name': 'patients', 'record_id': 2, 'revision': 7});
    final provider = PatientProvider();
    final patients = await provider.getPatientsByIds([2, 800, 2]);
    expect(patients.map((patient) => patient.id), [2, 800]);
    expect(patients.first.syncRevision, 7);
    expect(reads.patientRows, 2);
    expect(reads.queries, 1);
    expect(await provider.getPatientsByIds([]), isEmpty);
    expect(reads.queries, 1);
    session.priorIds['local:${session.deviceId}:patients:-2'] = 2;
    expect((await provider.getPatientsByIds([-2])).single.id, 2);
    expect(reads.patientRows, 3);
    provider.dispose();
  });
  test('长ID列表分批读取，重复和缺失ID不增加结果', () async {
    final rows = await session
        .readPatientsByIds([...List.generate(1000, (i) => i + 1), 1, 2000]);
    expect(rows, hasLength(1000));
    expect(reads.queries, 3);
    expect(reads.patientRows, 1000);
  });
  test('批量代表记录只查询一次，最新时间及同时间ID确定，未请求患者不进入结果', () async {
    for (final (id, patient, time) in [
      (1, 2, '2026-01-01'),
      (2, 2, '2026-02-01'),
      (3, 2, '2026-02-01'),
      (4, 800, '2026-01-01'),
      (5, 900, '2026-03-01')
    ]) {
      await database.insert('financial_records', {
        'id': id,
        'patient_id': patient,
        'total_quantity': 1,
        'created_at': '$time 00:00:00',
        'updated_at': '$time 00:00:00'
      });
    }
    final source = SqliteFinancialDataSource(reads);
    final records = await source.getLatestRecordsForPatients([2, 800, 2, 999]);
    expect(records.keys.toSet(), {2, 800});
    expect(records[2]?.id, 3);
    expect(reads.queries, 1);
    expect(await source.getLatestRecordsForPatients([]), isEmpty);
    expect(reads.queries, 1);
    session.offline = true;
    expect(
        (await ReplicaFinancialDataSource(session)
                .getLatestRecordsForPatients([2]))[2]
            ?.id,
        3);
  });
}
