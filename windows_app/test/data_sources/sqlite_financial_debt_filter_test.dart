import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:dentist_app_windows/data_sources/sqlite_financial_data_source.dart';

void main() {
  late Database database;
  late SqliteFinancialDataSource dataSource;

  setUp(() async {
    sqfliteFfiInit();
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    dataSource = SqliteFinancialDataSource(database);

    await database.execute(
      'CREATE TABLE patients (id INTEGER PRIMARY KEY, doctor TEXT)',
    );
    await database.execute('''
      CREATE TABLE financial_records (
        id INTEGER PRIMARY KEY,
        patient_id INTEGER NOT NULL,
        notes TEXT,
        created_at TEXT,
        updated_at TEXT,
        total_quantity INTEGER
      )
    ''');
    await database.execute('''
      CREATE TABLE financial_items (
        id INTEGER PRIMARY KEY,
        financial_record_id INTEGER NOT NULL,
        item_name TEXT,
        item_price REAL,
        quantity INTEGER,
        total_price REAL,
        charge_date TEXT,
        created_at TEXT,
        updated_at TEXT,
        processing_fee REAL,
        payment_method TEXT
      )
    ''');

    // 患者1：应收200 已收200（结清）；患者2：应收300 已收100（欠费200）；
    // 患者3：应收100 已收99.999（误差内，视为结清）
    final cases = {
      1: [100.0, 2, 200.0],
      2: [150.0, 2, 100.0],
      3: [100.0, 1, 99.999],
    };
    for (final entry in cases.entries) {
      final id = entry.key;
      await database.insert('patients', {'id': id, 'doctor': '医生甲'});
      await database.insert('financial_records', {
        'id': id,
        'patient_id': id,
        'notes': '记录$id',
        'created_at': '2026-07-19 10:00:00',
        'updated_at': '2026-07-19 10:00:00',
        'total_quantity': 1,
      });
      await database.insert('financial_items', {
        'id': id,
        'financial_record_id': id,
        'item_name': '项目$id',
        'item_price': entry.value[0],
        'quantity': entry.value[1],
        'total_price': entry.value[2],
        'charge_date': '2026-07-19 10:00:00',
        'created_at': '2026-07-19 10:00:00',
        'updated_at': '2026-07-19 10:00:00',
        'processing_fee': 0.0,
      });
    }
  });

  tearDown(() => database.close());

  test('默认返回全部患者', () async {
    final result = await dataSource.getPatientAggregatesPage();
    expect(result['total'], 3);
  });

  test('有欠费筛选只返回 应收-已收 > 0 的患者，总数同步', () async {
    final result = await dataSource.getPatientAggregatesPage(debtOnly: true);
    expect(result['total'], 1);
    final rows = result['rows'] as List;
    expect(rows.single['patient_id'], 2);
  });

  test('有欠费筛选与医生过滤叠加', () async {
    final none = await dataSource.getPatientAggregatesPage(
      debtOnly: true,
      doctorFilter: '医生乙',
    );
    expect(none['total'], 0);
  });
}
