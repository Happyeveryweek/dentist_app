import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_duplicate_checker.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/widgets/submit_receipt.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _actor = ClinicActor(userId: 1, role: 'admin');

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await ReplicaDatabaseFactory(SyncTableRegistry.instance).createSchema(db);
  addTearDown(db.close);
  return db;
}

// 按真实 manifest 建表；测试无关的必填资料仅在隔离库中填入固定样本。
Future<int> _insert(
  Database db,
  String table,
  Map<String, Object?> data,
) async {
  final row = <String, Object?>{};
  for (final column in await db.rawQuery('PRAGMA table_info($table)')) {
    if (column['notnull'] != 1 ||
        column['pk'] == 1 ||
        column['dflt_value'] != null) {
      continue;
    }
    row[column['name'] as String] =
        ['INTEGER', 'REAL'].contains(column['type']) ? 0 : 'test';
  }
  return db.insert(table, {...row, ...data});
}

Future<void> _patient(
  Database db,
  int id, {
  String name = '同名患者',
  String doctor = '甲医生',
}) async {
  await _insert(db, 'patients', {
    'id': id,
    'name': name,
    'doctor': doctor,
    'age': 30,
    'gender': '男',
    'phone': '1300000000$id',
    'medical_record_number': id,
    'created_at': '2026-10-01',
  });
}

Future<void> _charge(
  Database db,
  int record,
  int patient,
  num price,
  num paid, {
  String date = '2026-10-20',
}) async {
  if ((await db.query(
    'financial_records',
    where: 'id = ?',
    whereArgs: [record],
  )).isEmpty) {
    await _insert(db, 'financial_records', {
      'id': record,
      'patient_id': patient,
    });
  }
  await _insert(db, 'financial_items', {
    'financial_record_id': record,
    'item_name': '补牙',
    'item_price': price,
    'total_price': paid,
    'charge_date': date,
  });
}

EntryDraft _draft(List<DraftItem> items) => EntryDraft(
  version: 1,
  mode: AiSessionMode.patient,
  scopes: {AiScope.finance},
  items: items,
  displayed: true,
);
DraftItem _item(
  String label,
  String kind,
  Map<String, Object?> fields, {
  String group = 'p1',
}) => DraftItem(
  id: label,
  label: label,
  kind: kind,
  action: DraftAction.create,
  source: '$label 第 1 行',
  groupKey: group,
  fields: fields,
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('累计欠费跨主记录、截至指定日，同名不合并，最高金额并列', () async {
    final db = await _open();
    await _patient(db, 1);
    await _patient(db, 2);
    await _patient(db, 3, doctor: '乙医生');
    await _charge(db, 1, 1, 100, 0);
    await _charge(db, 2, 1, 0, 40);
    await _charge(db, 3, 2, 60, 0);
    await _charge(db, 4, 3, 500, 0);
    await _charge(db, 1, 1, 1000, 0, date: '2026-10-21');
    final result = await executeQuery(
      database: db,
      actor: const ClinicActor(userId: 2, role: 'doctor', doctor: '甲医生'),
      offline: false,
      spec: QuerySpec(
        kind: QueryKind.query,
        subject: 'patient',
        view: 'debt',
        end: DateTime(2026, 10, 20),
        highestOnly: true,
        limit: 1,
      ),
    );
    expect(result.failed, isFalse, reason: result.message);
    expect(result.records.map((r) => r.patientId), [1, 2]);
    expect(result.records.every((r) => r.amount == '¥60'), isTrue);
    final details = await executeQuery(
      database: db,
      actor: _actor,
      offline: false,
      spec: QuerySpec(
        kind: QueryKind.query,
        subject: 'patient',
        view: 'debt',
        recordNumber: '1',
        end: DateTime(2026, 10, 20),
      ),
    );
    expect(details.records.single.fields, contains(equals(['累计实收', '¥40'])));
  });

  for (final count in [19, 20, 21]) {
    test('$count 条患者：上限 20，仅有更多时提示，下一页不重复', () async {
      final db = await _open();
      for (var i = 1; i <= count; i++) {
        await _patient(db, i);
      }
      final result = await executeQuery(
        database: db,
        actor: _actor,
        offline: false,
        spec: const QuerySpec(kind: QueryKind.query, subject: 'patient'),
      );
      expect(result.records.length, count > 20 ? 20 : count);
      expect(result.hasMore, count > 20);
      final next = await executeQuery(
        database: db,
        actor: _actor,
        offline: false,
        spec: const QuerySpec(
          kind: QueryKind.query,
          subject: 'patient',
          offset: 20,
        ),
      );
      expect(next.records.length, count > 20 ? 1 : 0);
      expect(
        next.records
            .map((r) => r.patientId)
            .toSet()
            .intersection(result.records.map((r) => r.patientId).toSet()),
        isEmpty,
      );
    });
  }

  test('汇总计算所有 25 条收费，不受列表 limit 影响；电话筛选和采购供应商有效', () async {
    final db = await _open();
    await _patient(db, 1);
    for (var i = 0; i < 25; i++) {
      await _charge(db, 1, 1, 10, 3);
    }
    final result = await executeQuery(
      database: db,
      actor: _actor,
      offline: false,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'charge',
        view: 'summary',
        phone: '13000000001',
        limit: 1,
      ),
    );
    expect(result.failed, isFalse, reason: result.message);
    expect(
      result.records.single.fields,
      containsAll([
        ['应收', '¥250'],
        ['实收', '¥75'],
        ['区间差额', '¥175'],
      ]),
    );
    await _insert(db, 'purchase_records', {
      'supplier': '供应商甲',
      'purchase_date': '2026-10-20',
      'total_amount': 12,
    });
    await _insert(db, 'purchase_records', {
      'supplier': '供应商乙',
      'purchase_date': '2026-10-20',
      'total_amount': 99,
    });
    final purchase = await executeQuery(
      database: db,
      actor: _actor,
      offline: false,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'purchase',
        view: 'summary',
        supplier: '供应商甲',
      ),
    );
    expect(
      purchase.records.single.fields,
      containsAll([
        ['采购单', '1 张'],
        ['采购总额', '¥12'],
      ]),
    );
  });

  test('中英文预约状态、低库存与零下限、病历号精确筛选', () async {
    final db = await _open();
    await _patient(db, 1);
    for (final status in ['completed', '已完成', 'scheduled']) {
      await _insert(db, 'appointments', {
        'patient_id': 1,
        'appointment_date': '2026-10-20',
        'status': status,
      });
    }
    final result = await executeQuery(
      database: db,
      actor: _actor,
      offline: false,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'appointment',
        status: '已完成',
        recordNumber: '1',
      ),
    );
    expect(result.records.length, 2, reason: result.message);
    for (final (index, min) in [5, 2, 0].indexed) {
      await _insert(db, 'materials', {
        'material_name': '材料$index',
        'stock_quantity': 2,
        'min_stock': min,
      });
    }
    final stock = await executeQuery(
      database: db,
      actor: _actor,
      offline: false,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'material',
        lowStock: true,
      ),
    );
    expect(stock.records.single.title, '材料0');
  });

  test('拒绝非法查询组合与 21 条要求，不静默忽略条件', () {
    for (final patch in [
      {'subject': 'patient', 'view': 'summary'},
      {'view': 'debt', 'start': '2026-10-01'},
      {'subject': 'purchase', 'phone': '123'},
      {'status': 'completed'},
      {'lowStock': true},
      {'limit': 21},
    ]) {
      expect(
        querySpecFromModel({'kind': 'query', 'subject': 'patient', ...patch}),
        isNull,
      );
    }
  });

  test('同额超过 20 人，最高欠费仍按 20 条分页，缺失库存值不当作零', () async {
    final db = await _open();
    for (var i = 1; i <= 21; i++) {
      await _patient(db, i);
      await _charge(db, i, i, 10, 0);
    }
    final result = await executeQuery(
      database: db,
      actor: _actor,
      offline: false,
      spec: QuerySpec(
        kind: QueryKind.query,
        subject: 'patient',
        view: 'debt',
        highestOnly: true,
        limit: 1,
        end: DateTime(2026, 10, 20),
      ),
    );
    expect(result.records.length, 20);
    expect(result.hasMore, isTrue);
    final old = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(old.close);
    await old.execute(
      'CREATE TABLE materials (id INTEGER PRIMARY KEY, material_name TEXT, stock_quantity REAL, min_stock REAL)',
    );
    await old.execute(
      'CREATE TABLE app_local_sync_state (last_success_at TEXT)',
    );
    for (final values in [
      [null, 5],
      [0, null],
      [0, 5],
    ]) {
      await old.insert('materials', {
        'material_name': '材料',
        'stock_quantity': values[0],
        'min_stock': values[1],
      });
    }
    final stock = await executeQuery(
      database: old,
      actor: _actor,
      offline: true,
      spec: const QuerySpec(
        kind: QueryKind.query,
        subject: 'material',
        lowStock: true,
      ),
    );
    expect(stock.records.length, 1);
  });

  test('预约查重合并独立时间，解析 JSON 和牙位，不误判不同时间或牙位', () async {
    final db = await _open();
    await _patient(db, 1);
    final item = _item('预约 1', 'appointment', {
      'patientId': 1,
      'date': '2026-10-20',
      'item': '复诊',
      'tooth': {'topLeft': '6'},
    });
    final id = await _insert(db, 'appointments', {
      'patient_id': 1,
      'appointment_date': '2026-10-20',
      'appointment_time': '$appointmentDefaultTime:00',
      'treatment_type': jsonEncode({
        'treatments': ['复诊'],
        'teethData': [
          {'topLeft': '6'},
        ],
      }),
    });
    final draft = _draft([item]);
    await checkDraftDuplicates(db, draft);
    expect(hasUnconfirmedDuplicate(item), isTrue);
    approveDuplicate(item);
    await checkDraftDuplicates(db, draft);
    expect(hasUnconfirmedDuplicate(item), isFalse);
    await db.update(
      'appointments',
      {'appointment_time': '23:59:00'},
      where: 'id = ?',
      whereArgs: [id],
    );
    await checkDraftDuplicates(db, draft);
    expect(item.fields['duplicateMatches'], isEmpty);
    await db.update(
      'appointments',
      {'appointment_time': '$appointmentDefaultTime:00'},
      where: 'id = ?',
      whereArgs: [id],
    );
    item.fields['tooth'] = {'topLeft': '7'};
    await checkDraftDuplicates(db, draft);
    expect(item.fields['duplicateMatches'], isEmpty);
  });

  test('收费放行绑定输入与命中，新增命中后失效；已有操作优先恢复，不重复拦截', () async {
    final db = await _open();
    await _patient(db, 1);
    await _charge(db, 1, 1, 100, 50);
    final item = _item('收费 1', 'charge', {
      'patientId': 1,
      'chargeDate': '2026-10-20',
      'itemName': '补牙',
      'itemPrice': 100,
      'totalPrice': 50,
    });
    final draft = _draft([item]);
    await checkDraftDuplicates(db, draft);
    expect(item.blocksSubmit, isTrue);
    approveDuplicate(item);
    await checkDraftDuplicates(db, draft);
    expect(item.blocksSubmit, isFalse);
    await _charge(db, 2, 1, 100, 50);
    await checkDraftDuplicates(db, draft);
    expect(item.blocksSubmit, isTrue);
    await checkDraftDuplicates(db, draft, savedLabels: {'收费 1'});
    expect(item.blocksSubmit, isFalse);
    item.fields['totalPrice'] = 70;
    await checkDraftDuplicates(db, draft);
    expect(item.fields['duplicateMatches'], isEmpty);
  });

  test('本批新患者的相同收费可疑重复，不需要先保存患者', () async {
    final db = await _open();
    final fields = <String, Object?>{
      'chargeDate': '2026-10-20',
      'itemName': '补牙',
      'itemPrice': 100,
      'totalPrice': 50,
    };
    final a = _item('收费 1', 'charge', {...fields});
    final b = _item('收费 2', 'charge', {...fields});
    await checkDraftDuplicates(db, _draft([a, b]));
    expect(hasUnconfirmedDuplicate(a), isTrue);
    expect(hasUnconfirmedDuplicate(b), isTrue);
  });

  test('采购行换序仍重复，重复行次数不同不误判', () async {
    final db = await _open();
    final id = await _insert(db, 'purchase_records', {
      'purchase_date': '2026-10-20',
      'supplier': '甲',
    });
    for (final name in ['A', 'B']) {
      await _insert(db, 'purchase_items', {
        'purchase_record_id': id,
        'material_name': name,
        'quantity': 2,
        'unit': '盒',
        'unit_price': 10,
      });
    }
    final head = _item('采购单 1', 'purchaseSheet', {
      'date': '2026-10-20',
      'supplier': '甲',
    });
    final a = _item('采购 1', 'purchase', {
      'name': 'B',
      'quantity': 2,
      'unit': '盒',
      'unitPrice': 10,
    });
    final b = _item('采购 2', 'purchase', {
      'name': 'A',
      'quantity': 2,
      'unit': '盒',
      'unitPrice': 10,
    });
    final draft = _draft([head, a, b]);
    await checkDraftDuplicates(db, draft);
    expect(hasUnconfirmedDuplicate(head), isTrue);
    draft.items.add(_item('采购 3', 'purchase', {...b.fields}));
    await checkDraftDuplicates(db, draft);
    expect(head.fields['duplicateMatches'], isEmpty);
  });

  test('回执最后成功覆盖历史失败，采购数量、失败及待同步独立统计', () {
    final draft = _draft([
      _item('采购单 1', 'purchaseSheet', {}),
      _item('采购 1', 'purchase', {}),
      _item('采购单 2', 'purchaseSheet', {}),
      _item('采购 2', 'purchase', {}),
    ]);
    final summary = ReceiptSummary(draft, [
      '采购单 1、采购 1：写入失败。断开',
      '采购单 1、采购 1：本地已保存／待同步。成功',
      '采购单 2、采购 2：写入失败。无效',
    ]);
    expect(summary.purchases, 1);
    expect(summary.purchaseItems, 1);
    expect(summary.failed, 2);
    expect(summary.local, 2);
    expect(summary.title, '本次录入尚未全部完成');
    expect(summary.lines, hasLength(2));
  });
}
