import 'dart:io';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('预约采用指定日期，收费同时采用姓名日期金额，不把条件丢掉', () async {
    final db = await _open(withRows: true);
    await db.insert('appointments', {
      'id': 1,
      'patient_id': 1,
      'appointment_date': '2026-10-19 10:00:00',
    });
    await db.insert('appointments', {
      'id': 2,
      'patient_id': 2,
      'appointment_date': '2026-10-20 09:00:00',
    });
    const actor = ClinicActor(userId: 1, role: 'admin');
    final tomorrow = await executeQuery(
      database: db,
      actor: actor,
      offline: false,
      spec: QuerySpec(
        kind: QueryKind.query,
        subject: 'appointment',
        start: DateTime(2026, 10, 20),
        end: DateTime(2026, 10, 20),
      ),
    );
    expect(tomorrow.failed, isFalse);
    expect(tomorrow.lines, hasLength(1));
    expect(tomorrow.lines.single, contains('乙'));
    final charge = await executeQuery(
      database: db,
      actor: actor,
      offline: false,
      spec: QuerySpec(
        kind: QueryKind.query,
        subject: 'charge',
        patientName: '甲',
        amount: 1000,
        start: DateTime(2026, 10, 19),
        end: DateTime(2026, 10, 19),
        latestDayTies: true,
      ),
    );
    expect(charge.failed, isFalse);
    expect(charge.lines, hasLength(1));
    expect(charge.lines.single, contains('甲'));
    final past = await executeQuery(
      database: db,
      actor: actor,
      offline: false,
      spec: QuerySpec(
        kind: QueryKind.query,
        subject: 'charge',
        patientName: '甲',
        amount: 1000,
        end: DateTime(2026, 10, 18),
      ),
    );
    expect(past.failed, isFalse);
    expect(past.lines, isEmpty);
    final malicious = await executeQuery(
      database: db,
      actor: actor,
      offline: false,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'patient',
        orderBy: 'name; DROP TABLE patients',
      ),
    );
    expect(malicious.failed, isTrue);
    expect(await db.query('patients'), hasLength(3));
  });

  test('权限不足和查询异常都不是空结果，同日并列金额全部列出', () async {
    final denied = await executeQuery(
      database: await _open(withRows: false),
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'patient',
        patientName: '王测试',
      ),
      actor: const ClinicActor(userId: 2, role: 'doctor'),
      offline: false,
    );
    expect(denied.failed, isTrue);
    expect(denied.message, contains('不是空结果'));

    final brokenDirectory = await Directory.systemTemp.createTemp(
      'ai-query-broken-',
    );
    addTearDown(() async {
      await brokenDirectory.delete(recursive: true);
    });
    final brokenDatabase = await databaseFactoryFfi.openDatabase(
      '${brokenDirectory.path}/broken.sqlite',
    );
    addTearDown(brokenDatabase.close);
    final broken = await executeQuery(
      database: brokenDatabase,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'charge',
        amount: 1000,
        latestDayTies: true,
      ),
      actor: const ClinicActor(userId: 1, role: 'admin'),
      offline: false,
    );
    expect(broken.failed, isTrue);
    expect(broken.message, contains('查询失败'));
    expect(broken.message, isNot(contains('确无结果')));

    final empty = await executeQuery(
      database: await _open(withRows: false),
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'patient',
        patientName: '没有的人',
      ),
      actor: const ClinicActor(userId: 1, role: 'admin'),
      offline: true,
    );
    expect(empty.failed, isFalse);
    expect(empty.message, '确无结果。');
    expect(empty.replicaNote, contains('本地副本'));

    final listed = await executeQuery(
      database: await _open(withRows: true),
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'charge',
        amount: 1000,
        latestDayTies: true,
      ),
      actor: const ClinicActor(userId: 3, role: 'doctor', doctor: '李医生'),
      offline: false,
    );
    expect(listed.failed, isFalse);
    expect(listed.lines, hasLength(2));
    expect(listed.lines.join('\n'), contains('甲'));
    expect(listed.lines.join('\n'), contains('乙'));
    expect(listed.lines.join('\n'), isNot(contains('别人的患者')));
    expect(listed.lines.every((line) => line.contains('不能判断谁更晚')), isTrue);
  });
}

Future<Database> _open({required bool withRows}) async {
  final directory = await Directory.systemTemp.createTemp('ai-query-');
  addTearDown(() async {
    await directory.delete(recursive: true);
  });
  final database = await databaseFactoryFfi.openDatabase(
    '${directory.path}/clinic.sqlite',
  );
  addTearDown(database.close);
  await database.execute('''
CREATE TABLE patients (
  id INTEGER PRIMARY KEY,
  name TEXT,
  gender TEXT,
  age INTEGER,
  phone TEXT,
  address TEXT,
  medical_record_number TEXT,
  doctor TEXT
)''');
  await database.execute(
    'CREATE TABLE financial_records (id INTEGER PRIMARY KEY, patient_id INTEGER)',
  );
  await database.execute('''
CREATE TABLE financial_items (
  id INTEGER PRIMARY KEY,
  financial_record_id INTEGER,
  total_price REAL,
  charge_date TEXT,
  item_name TEXT
)''');
  await database.execute('''
CREATE TABLE appointments (
  id INTEGER PRIMARY KEY,
  patient_id INTEGER,
  appointment_date TEXT,
  appointment_time TEXT,
  status TEXT,
  treatment_type TEXT
)''');
  await database.execute('''
CREATE TABLE purchase_records (
  id INTEGER PRIMARY KEY,
  purchase_date TEXT,
  supplier TEXT,
  total_amount REAL,
  total_quantity INTEGER,
  doctor TEXT
)''');
  await database.execute(
    'CREATE TABLE app_local_sync_state (last_success_at TEXT)',
  );
  await database.insert('app_local_sync_state', {
    'last_success_at': '2026-10-19 09:00:00',
  });
  if (!withRows) return database;
  await database.insert('patients', {
    'id': 1,
    'name': '甲',
    'gender': '男',
    'age': 30,
    'doctor': '李医生',
    'medical_record_number': 'A1',
  });
  await database.insert('patients', {
    'id': 2,
    'name': '乙',
    'gender': '女',
    'age': 31,
    'doctor': '李医生',
    'medical_record_number': 'A2',
  });
  await database.insert('patients', {
    'id': 3,
    'name': '别人的患者',
    'gender': '男',
    'age': 32,
    'doctor': '王医生',
  });
  await database.insert('financial_records', {'id': 10, 'patient_id': 1});
  await database.insert('financial_records', {'id': 11, 'patient_id': 2});
  await database.insert('financial_records', {'id': 12, 'patient_id': 3});
  await database.insert('financial_items', {
    'id': 1,
    'financial_record_id': 10,
    'total_price': 1000,
    'charge_date': '2026-10-19 08:00:00',
    'item_name': '检查',
  });
  await database.insert('financial_items', {
    'id': 2,
    'financial_record_id': 11,
    'total_price': 1000,
    'charge_date': '2026-10-19 18:00:00',
    'item_name': '补牙',
  });
  await database.insert('financial_items', {
    'id': 3,
    'financial_record_id': 12,
    'total_price': 1000,
    'charge_date': '2026-10-19 12:00:00',
    'item_name': '他人收费',
  });
  return database;
}
