import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    db = await openDatabase(inMemoryDatabasePath);
    for (final sql in [
      'CREATE TABLE patients (id INTEGER PRIMARY KEY, name TEXT, medical_record_number TEXT, doctor TEXT, phone TEXT)',
      'CREATE TABLE financial_records (id INTEGER PRIMARY KEY, patient_id INTEGER)',
      'CREATE TABLE financial_items (id INTEGER PRIMARY KEY, financial_record_id INTEGER, item_name TEXT, item_price REAL, total_price REAL, charge_date TEXT, payment_method TEXT)',
      SyncTableRegistry.instance.createTableSql(
        SyncTableRegistry.instance.require('appointments'),
      ),
      'CREATE TABLE purchase_records (id INTEGER PRIMARY KEY, purchase_date TEXT, supplier TEXT, total_amount REAL, total_quantity INTEGER, doctor TEXT, notes TEXT)',
      'CREATE TABLE purchase_items (id INTEGER PRIMARY KEY, purchase_record_id INTEGER, material_id INTEGER, material_name TEXT, quantity INTEGER, unit TEXT, unit_price REAL, total_price REAL)',
      'CREATE TABLE materials (id INTEGER PRIMARY KEY, material_name TEXT, material_code TEXT, material_type TEXT, specification TEXT, unit TEXT, default_price REAL, stock_quantity INTEGER, min_stock INTEGER, supplier TEXT, description TEXT, created_at TEXT, updated_at TEXT)',
      'CREATE TABLE app_local_sync_state (last_success_at TEXT)',
    ]) {
      await db.execute(sql);
    }
    await db.insert('app_local_sync_state', {
      'last_success_at': '2026-10-22 10:00:00',
    });
    await db.insert('patients', {
      'id': 1,
      'name': '测试患者',
      'medical_record_number': '1001',
      'doctor': '甲医生',
    });
    await db.insert('financial_records', {'id': 1, 'patient_id': 1});
    await db.insert('financial_items', {
      'id': 1,
      'financial_record_id': 1,
      'item_name': '检查',
      'item_price': 200,
      'total_price': 100,
      'charge_date': '2026-10-22',
      'payment_method': 'wechat',
    });
    await db.insert('appointments', {
      'id': 1,
      'patient_id': 1,
      'appointment_date': '2026-10-23',
      'appointment_time': '10:30',
      'status': 'cancelled',
      'notes': '本条预约备注',
      'created_at': '2026-10-22 10:00:00',
      'updated_at': '2026-10-22 10:00:00',
    });
    for (final id in [1, 2]) {
      await db.insert('materials', {
        'id': id,
        'material_name': id == 1 ? '树脂' : '牙胶',
        'material_type': '牙科材料',
        'specification': '独立包装',
        'unit': '支',
        'default_price': 8,
        'stock_quantity': 120,
        'min_stock': 10,
        'created_at': '2026-10-22',
        'updated_at': '2026-10-22',
      });
      await db.insert('purchase_records', {
        'id': id,
        'purchase_date': '2026-10-22',
        'supplier': id == 1 ? '本单供应商' : '其他医生供应商',
        'total_amount': 820,
        'total_quantity': 102,
        'doctor': id == 1 ? '甲医生' : '乙医生',
      });
    }
    for (final id in [1, 2]) {
      await db.insert('purchase_items', {
        'id': id,
        'purchase_record_id': 1,
        'material_id': id,
        'material_name': id == 1 ? '树脂' : '牙胶',
        'quantity': id == 1 ? 100 : 2,
        'unit': '支',
        'unit_price': id == 1 ? 8 : 10,
        'total_price': id == 1 ? 800 : 20,
      });
    }
    await db.insert('purchase_items', {
      'id': 3,
      'purchase_record_id': 2,
      'material_id': 1,
      'material_name': '其他医生材料',
      'quantity': 1,
      'unit': '支',
      'unit_price': 8,
      'total_price': 8,
    });
  });
  tearDown(() => db.close());

  Future<QueryOutcome> query(
    String subject, {
    String? materialName,
    ClinicActor actor = const ClinicActor(userId: 1, role: 'admin'),
  }) => executeQuery(
    database: db,
    actor: actor,
    offline: true,
    spec: QuerySpec(
      kind: QueryKind.query,
      subject: subject,
      materialName: materialName,
    ),
  );

  test('采购按单加载明细，行数不混用数量汇总，保留医生范围', () async {
    final result = await query(
      'purchase',
      actor: const ClinicActor(userId: 1, role: 'doctor', doctor: '甲医生'),
    );
    expect(result.failed, isFalse);
    final record = result.records.single;
    expect(record.title, '本单供应商');
    expect(record.fields, contains(equals(['明细', '2 项'])));
    expect(record.amount, '¥820');
    expect(record.detailSections, hasLength(2));
    expect(
      record.detailSections.first.fields,
      contains(equals(['数量', '100 支'])),
    );
    expect(record.detailSections.first.fields, contains(equals(['单价', '¥8'])));
    expect(
      record.detailSections.first.fields,
      contains(equals(['小计', '¥800'])),
    );
    expect(
      record.detailSections.any((section) => section.title.contains('其他医生材料')),
      isFalse,
    );
    final restored = QueryRecord.fromJson(record.toJson());
    expect(
      restored?.detailSections.first.fields,
      record.detailSections.first.fields,
    );
  });

  test('收费应收实收分开，支付方式中文；真实预约表无 doctor 列也能查询并显示患者所属医生', () async {
    final charge = (await query('charge')).records.single;
    expect(charge.fields, contains(equals(['应收', '¥200'])));
    expect(charge.fields, contains(equals(['实收', '¥100'])));
    expect(charge.fields, contains(equals(['支付方式', '微信'])));
    final appointment = (await query('appointment')).records.single;
    expect(appointment.badge, '已取消');
    expect(appointment.fields, contains(equals(['医生', '甲医生'])));
    expect(appointment.fields, contains(equals(['备注', '本条预约备注'])));
  });

  test('材料精确名称查询参数化，库存单位正确，未授权账号不能查询', () async {
    final result = await query('material', materialName: '树脂');
    expect(result.failed, isFalse);
    expect(result.records.single.title, '树脂');
    expect(result.records.single.fields, contains(equals(['库存', '120 支'])));
    expect(result.conditions, contains('材料 树脂'));
    expect(
      (await query('material', materialName: "树脂' OR 1=1 --")).records,
      isEmpty,
    );
    expect(
      (await query(
        'material',
        actor: const ClinicActor(userId: 2, role: 'user'),
      )).failed,
      isTrue,
    );
  });

  test('未识别的支付方式不误标成微信，不直接显示数据库英文值', () async {
    await db.update('financial_items', {
      'payment_method': 'bank_transfer',
    }, where: 'id = 1');
    final record = (await query('charge')).records.single;
    expect(record.fields, contains(equals(['支付方式', '未识别支付方式'])));
    expect(formatQueryPaymentMethod('微信支付'), '微信');
    expect(formatQueryPaymentMethod('alipay'), '支付宝');
    expect(formatQueryPaymentMethod('cash'), '现金');
    expect(formatQueryPaymentMethod(null), '');
  });

  test('材料解析接受合法字段，拒绝串用姓名、排序和未知过滤条件', () {
    final raw = <String, Object?>{
      'kind': 'query',
      'subject': 'material',
      'materialName': '树脂',
      'orderBy': 'stock_quantity',
    };
    expect(querySpecFromModel(raw)?.materialName, '树脂');
    expect(querySpecFromModel({...raw, 'patientName': '测试患者'}), isNull);
    expect(querySpecFromModel({...raw, 'orderBy': 'total_amount'}), isNull);
    expect(querySpecFromModel({...raw, 'supplier': '不得忽略的条件'}), isNull);
    expect(querySpecFromModel({...raw, 'subject': 'purchase'}), isNull);
  });

  test('采购明细超过展示上限时明确提示，避免误认为只有已展示的明细', () async {
    for (var id = 4; id < 55; id++) {
      await db.insert('purchase_items', {
        'id': id,
        'purchase_record_id': 1,
        'material_name': '材料 $id',
        'quantity': 1,
        'unit_price': 1,
        'total_price': 1,
      });
    }
    final records = (await query('purchase')).records;
    final record = records.singleWhere((r) => r.title == '本单供应商');
    expect(record.fields, contains(equals(['明细', '53 项'])));
    expect(record.detailSections, hasLength(maxPurchaseDetailRows));
    expect(record.footnote, contains('仅展示前 $maxPurchaseDetailRows 项'));
  });
}
