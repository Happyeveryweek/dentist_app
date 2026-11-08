import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/widgets/chat_image_message.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_duplicate_checker.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/patient_row_duplicates.dart';
import 'package:dentist_app/features/ai_assistant/widgets/patient_row_duplicate_card.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

PaperRow _row({
  String image = 'img',
  int index = 2,
  String teeth = '6',
  String treatment = '补牙',
  String? paid = '100',
  String? receivable = '100',
  String? payment = '微信',
  String date = '2026-10-08',
  String? appointment = '2026-10-27',
  String project = '复诊',
  String? phone = '13800000000',
  String? name = '隔离患者',
  String? age = '30',
  String? gender = '男',
  String? address,
  String? chargeItem = '补牙',
}) => PaperRow(
  imageId: image,
  rowIndex: index,
  name: name,
  gender: gender,
  ageText: age,
  address: address,
  phone: phone,
  visitDate: date,
  tooth: ToothCross(topLeft: teeth),
  visitItem: treatment,
  chargeItem: chargeItem,
  receivableText: receivable,
  receivedText: paid,
  paymentMethod: payment,
  appointmentDate: appointment,
  appointmentItem: appointment == null ? null : project,
);

EntryDraft _draft(List<PaperRow> rows, {int? patientId = 1}) {
  final items = <DraftItem>[];
  for (final (i, row) in rows.indexed) {
    final group = 'p$i';
    DraftItem item(String kind, Map<String, Object?> fields) => DraftItem(
      id: '$kind-$i',
      label: '$kind $i',
      kind: kind,
      groupKey: group,
      action: kind == 'patient' ? DraftAction.exists : DraftAction.create,
      source: '${row.imageId} 第 ${row.rowIndex} 行',
      fields: fields,
    );
    items.add(item('patient', {'patientId': patientId, 'name': row.name}));
    if (row.receivableText != null) {
      items.add(
        item('charge', {
          'chargeDate': row.chargeDate ?? row.visitDate,
          'itemName': row.chargeItem,
          'itemPrice': num.parse(row.receivableText!),
          'totalPrice': num.parse(row.receivedText!),
          'paymentMethod': row.paymentMethod,
          'baseReason': '疑似已录入',
          'baseAction': DraftAction.exists.name,
        }),
      );
    }
  }
  return EntryDraft(
    version: 1,
    mode: AiSessionMode.patient,
    scopes: {AiScope.patient, AiScope.finance},
    items: items,
    displayed: true,
  );
}

Future<int> _insert(
  Database db,
  String table,
  Map<String, Object?> values,
) async {
  final defaults = <String, Object?>{};
  for (final c in await db.rawQuery('PRAGMA table_info($table)')) {
    if (c['notnull'] == 1 && c['pk'] != 1 && c['dflt_value'] == null) {
      final name = c['name'] as String;
      final type = SyncTableRegistry.instance.require(table)[name]?.logicalType;
      defaults[name] =
          type == 'datetime'
              ? '2026-10-08 00:00:00'
              : type == 'date'
              ? '2026-10-08'
              : ['INTEGER', 'REAL'].contains(c['type'])
              ? 0
              : 'test';
    }
  }
  return db.insert(table, {...defaults, ...values});
}

Future<Database> _open() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await ReplicaDatabaseFactory(SyncTableRegistry.instance).createSchema(db);
  addTearDown(db.close);
  await _insert(db, 'patients', {
    'id': 1,
    'name': '隔离患者',
    'gender': '男',
    'age': 30,
    'phone': '13800000000',
    'medical_record_number': 42,
    'dental_condition': jsonEncode({
      'date-3': '2026/10/8 19:20:00.434',
      'chart1-top-left-3': '6',
      'chart1-note-3': '补牙',
    }),
  });
  await _insert(db, 'financial_records', {'id': 1, 'patient_id': 1});
  await _insert(db, 'financial_items', {
    'id': 1,
    'financial_record_id': 1,
    'charge_date': '2026-10-08',
    'item_name': '补牙',
    'item_price': 100,
    'total_price': 100,
    'payment_method': '微信',
    'quantity': 1,
  });
  await _insert(db, 'appointments', {
    'id': 1,
    'patient_id': 1,
    'appointment_date': '2026-10-27 00:00:00',
    'appointment_time': '09:10:00',
    'treatment_type': jsonEncode({
      'treatments': ['复诊'],
      'teethData': [
        {'topLeft': '6'},
      ],
    }),
  });
  return db;
}

class _Store extends AiSessionStore {
  bool fail = false;
  String? snapshot;
  @override
  Future<void> save(AiSessionDocument document) async {
    if (fail) throw StateError('隔离保存失败');
    snapshot = jsonEncode(document.toJson());
  }

  @override
  Future<AiSessionDocument?> load(
    int accountUserId,
    String databaseUuid,
    String sessionId,
  ) async {
    final raw = snapshot;
    return raw == null ? null : parseAiSession(raw);
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('独立收费日期按本笔日期核对，不能拿牙位日期代替或沿用旧放行签名', () async {
    final db = await _open();
    final row = _row().copyWith(chargeDate: '2026-11-05');
    final missing = _draft([row]);
    await checkDraftDuplicates(db, missing, paperRows: [row]);
    expect(pendingPatientRowDuplicates(missing), isEmpty);
    await db.update('financial_items', {'charge_date': '2026-11-05'});
    final found = _draft([row]);
    await checkDraftDuplicates(db, found, paperRows: [row]);
    expect(pendingPatientRowDuplicates(found), hasLength(1));
    expect(
      patientRowSourceSignature(row),
      isNot(patientRowSourceSignature(row.copyWith(chargeDate: '2026-11-06'))),
    );
  });
  test('控制器跳过仅指定行，保留同患者新行；选择保存失败恢复旧状态', () async {
    final cache = await _open();
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final primary = await SqlitePrimaryStore.open(
      path: inMemoryDatabasePath,
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    for (final table in [
      'patients',
      'financial_records',
      'financial_items',
      'appointments',
    ]) {
      for (final row in await cache.query(table)) {
        await primary.readCommitted((tx) async {
          await tx.insertRow(table, row);
          await tx.writeRowState(
            table: table,
            id: row['id'] as int,
            revision: 1,
            deleted: false,
          );
        });
      }
    }
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: uuid,
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      registry: SyncTableRegistry.instance,
      reconnectSeconds: 30,
    );
    addTearDown(session.close);
    await session.publishInitialSnapshot();
    final rows = [_row(), _row(index: 3, teeth: '7', project: '新项目')];
    final store = _Store();
    var document = AiSessionDocument(
      sessionId: 'local',
      accountUserId: 1,
      databaseUuid: uuid,
      mode: AiSessionMode.patient,
      scopes: {AiScope.patient, AiScope.finance},
      anchorDate: DateTime(2026, 10, 8),
      rows: rows,
      draft: _draft(rows),
    );
    final controller =
        AiAssistantController(store: store)
          ..document = document
          ..boundSession = session
          ..actor = const ClinicActor(userId: 1, role: 'admin');
    addTearDown(controller.dispose);
    final oldFee = document.draft!.items.firstWhere(
      (item) => item.kind == 'charge',
    );
    oldFee.fields['duplicateMatches'] = ['旧版收费独立提醒'];
    oldFee.fields['duplicateSignature'] = 'old';
    await store.save(document);
    controller.document = null;
    await controller.resume('local');
    document = controller.document!;
    expect(
      document.draft!.items
          .where((item) => item.kind == 'charge')
          .any(hasUnconfirmedDuplicate),
      isFalse,
    );
    expect(pendingPatientRowDuplicates(document.draft!), hasLength(1));
    store.fail = true;
    await controller.chooseRowDuplicate('img#2', keep: true);
    expect(document.rowDuplicateApprovals, isEmpty);
    expect(controller.banner, contains('未执行本次选择'));
    store.fail = false;
    await controller.chooseRowDuplicate('img#2', keep: false);
    expect(controller.banner, isNull);
    expect(document.rowDuplicateSkips.keys, ['img#2']);
    expect(
      document.draft?.items.any((i) => i.source.contains('第 2 行')),
      isFalse,
    );
    expect(
      document.draft?.items.any((i) => i.source.contains('第 3 行')),
      isTrue,
    );
    expect(parseAiSession(store.snapshot!)?.rowDuplicateSkips.keys, ['img#2']);
    expect(
      (await cache.query('patients')).single['dental_condition'].toString(),
      contains('top-left-3":"6'),
    );
    expect(await cache.query('financial_items'), hasLength(1));
  });
  for (final financeSelected in [true, false]) {
    test('空财务：勾选财务=$financeSelected，纸面与库中同日都空且资料牙位相符可疑似，不写收费', () async {
      final db = await _open();
      await db.delete('financial_items');
      final row = _row(
        paid: null,
        receivable: null,
        payment: null,
        chargeItem: null,
      );
      final draft = _draft([row]);
      if (!financeSelected) draft.scopes.remove(AiScope.finance);
      final before = jsonEncode(await db.query('financial_records'));
      await checkDraftDuplicates(db, draft, paperRows: [row]);
      final notice = pendingPatientRowDuplicates(draft).single;
      expect(notice['matches'].toString(), contains('同日均无收费记录'));
      expect(draft.items.where((item) => item.kind == 'charge'), isEmpty);
      expect(await db.query('financial_items'), isEmpty);
      expect(jsonEncode(await db.query('financial_records')), before);
    });
  }
  test('空财务：纸面空但数据库同日有收费，不能直接当作空白一致', () async {
    final db = await _open();
    final row = _row(
      paid: null,
      receivable: null,
      payment: null,
      chargeItem: null,
    );
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
    expect(
      patientRowDuplicateNotices(draft).single['summary'],
      contains('库中同日有收费'),
    );
  });
  test('空财务：数据库其它日期的收费不影响本日空白一致，零金额记录仍不是空', () async {
    final db = await _open();
    final row = _row(
      paid: null,
      receivable: null,
      payment: null,
      chargeItem: null,
    );
    await db.update('financial_items', {'charge_date': '2026-10-07'});
    final otherDay = _draft([row]);
    await checkDraftDuplicates(db, otherDay, paperRows: [row]);
    expect(pendingPatientRowDuplicates(otherDay), hasLength(1));
    await db.update('financial_items', {
      'charge_date': '2026-10-08',
      'item_price': 0,
      'total_price': 0,
    });
    final zero = _draft([row]);
    await checkDraftDuplicates(db, zero, paperRows: [row]);
    expect(pendingPatientRowDuplicates(zero), isEmpty);
  });
  test('空财务：识别不清、仅支付方式有字或只有基本资料均不能按两边空判疑似', () async {
    final db = await _open();
    await db.delete('financial_items');
    final blank = _row(
      paid: null,
      receivable: null,
      payment: null,
      chargeItem: null,
    );
    for (final row in [
      blank.copyWith(uncertainFields: ['received']),
      blank.copyWith(paymentMethod: '微信'),
      blank.copyWith(clearTooth: true, clearVisitItem: true),
    ]) {
      final draft = _draft([row]);
      await checkDraftDuplicates(db, draft, paperRows: [row]);
      expect(pendingPatientRowDuplicates(draft), isEmpty);
    }
  });
  test('空财务：双空不能掩盖新牙位、新治疗或不相似身份', () async {
    final db = await _open();
    await db.delete('financial_items');
    final blank = _row(
      paid: null,
      receivable: null,
      payment: null,
      chargeItem: null,
    );
    for (final row in [
      blank.copyWith(tooth: const ToothCross(topLeft: '7')),
      blank.copyWith(visitItem: '拔牙'),
      blank.copyWith(name: '完全不同的人'),
    ]) {
      final draft = _draft([row]);
      await checkDraftDuplicates(db, draft, paperRows: [row]);
      expect(pendingPatientRowDuplicates(draft), isEmpty);
    }
  });
  test('空财务：本批同样空白仍可疑似，但不清楚的财务不能当作空白匹配', () async {
    final db = await _open();
    final rows = [
      for (final image in ['a', 'b'])
        _row(
          image: image,
          paid: null,
          receivable: null,
          payment: null,
          chargeItem: null,
        ),
    ];
    final draft = _draft(rows, patientId: null);
    await checkDraftDuplicates(db, draft, paperRows: rows);
    expect(pendingPatientRowDuplicates(draft), hasLength(2));
    final uncertain = [
      for (final row in rows) row.copyWith(uncertainFields: ['received']),
    ];
    final unknownDraft = _draft(uncertain, patientId: null);
    await checkDraftDuplicates(db, unknownDraft, paperRows: uncertain);
    expect(pendingPatientRowDuplicates(unknownDraft), isEmpty);
  });
  test('空财务：未勾选财务仍只读比较纸面收费，不向草稿增加收费任务', () async {
    final db = await _open();
    final row = _row();
    final draft = _draft([row]);
    draft.scopes.remove(AiScope.finance);
    draft.items.removeWhere((item) => item.kind == 'charge');
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), hasLength(1));
    expect(draft.items.where((item) => item.kind == 'charge'), isEmpty);
    final changed = _row(paid: '200');
    final newDraft = _draft([changed]);
    newDraft.scopes.remove(AiScope.finance);
    newDraft.items.removeWhere((item) => item.kind == 'charge');
    await checkDraftDuplicates(db, newDraft, paperRows: [changed]);
    expect(pendingPatientRowDuplicates(newDraft), isEmpty);
  });
  test('整行均已存在才提醒，只阻断患者分组，不再生成独立收费预约警告；核对不写库', () async {
    final db = await _open();
    final row = _row();
    final draft = _draft([row]);
    final before = jsonEncode(await db.query('patients'));
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    final notices = pendingPatientRowDuplicates(draft);
    expect(notices, hasLength(1));
    expect(notices.single['ref'], 'img#2');
    expect(notices.single['matches'].toString(), contains('已有牙位'));
    expect(notices.single['matches'].toString(), contains('已有收费'));
    expect(notices.single['matches'].toString(), isNot(contains('已有预约')));
    expect(draft.items.where(hasUnconfirmedDuplicate).map((i) => i.kind), [
      'patient',
    ]);
    expect(
      planSubmit(draft, shownVersion: 1, displayed: true, partial: true).ready,
      isEmpty,
    );
    expect(jsonEncode(await db.query('patients')), before);
  });
  for (final entry
      in <String, PaperRow>{
        '只有姓名性别相同，其他三项明显不同': _row(
          age: '79',
          phone: '13900000000',
          address: '另一村',
        ),
        '只有姓名相同': _row(gender: null, age: null, phone: null),
        '只有电话相同': _row(name: null, gender: null, age: null),
        '姓名加性别不能代替第二项关键身份依据': _row(age: null, phone: null),
        '电话加年龄性别相同但姓名明显不符': _row(name: '完全不同的人', address: '另一村'),
      }.entries) {
    test('收紧：${entry.key}，即使两类业务相同也不能判疑似', () async {
      final db = await _open();
      final row = entry.value;
      final draft = _draft([row]);
      await checkDraftDuplicates(db, draft, paperRows: [row]);
      expect(draft.items.any(hasUnconfirmedDuplicate), isFalse);
      expect(pendingPatientRowDuplicates(draft), isEmpty);
    });
  }
  test('收紧：两字姓名只同姓，不能凭电话和其他栏目相同当作姓名相似', () async {
    final db = await _open();
    await db.update('patients', {'name': '王甲'});
    final row = _row(name: '王乙');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
  });
  test('收紧：本批两张内容一致但只有单个姓名，也不能绕过身份门槛', () async {
    final db = await _open();
    final rows = [
      _row(image: 'a', gender: null, age: null, phone: null),
      _row(image: 'b', gender: null, age: null, phone: null),
    ];
    final draft = _draft(rows, patientId: null);
    await checkDraftDuplicates(db, draft, paperRows: rows);
    expect(draft.items.any(hasUnconfirmedDuplicate), isFalse);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
  });
  test('收紧：资料4/5但业务仅1/2，不因资料相近就判疑似', () async {
    final db = await _open();
    await db.update('patients', {
      'address': '张家门',
      'dental_condition': jsonEncode({
        'date-3': '2026-10-08',
        'chart1-top-left-3': '6',
      }),
    });
    final row = _row(age: '79', address: '张家门');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
    expect(draft.items.any(hasUnconfirmedDuplicate), isFalse);
  });
  test('收紧：姓名地址等大部分资料高度相似，只有年龄不同且业务都匹配仍可提醒', () async {
    final db = await _open();
    await db.update('patients', {'address': '张家门'});
    final row = _row(age: '79', address: '张家门村');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), hasLength(1));
  });
  for (final entry
      in <String, PaperRow>{
        '新牙位': _row(teeth: '7'),
        '新治疗': _row(treatment: '拔牙'),
        '新收费金额': _row(paid: '200'),
        '不同就诊日期': _row(date: '2026-10-09'),
      }.entries) {
    test('${entry.key}不能被其余相同栏目误判为整行重复', () async {
      final db = await _open();
      final draft = _draft([entry.value]);
      await checkDraftDuplicates(db, draft, paperRows: [entry.value]);
      expect(pendingPatientRowDuplicates(draft), isEmpty);
      expect(draft.items.any(hasUnconfirmedDuplicate), isFalse);
      expect(
        draft.items
            .where((i) => i.kind != 'patient')
            .any((i) => i.action == DraftAction.exists),
        isFalse,
      );
    });
  }
  test('仅基本信息或业务证据不足均不判疑似，保留部分相似说明', () async {
    final db = await _open();
    for (final row in [
      const PaperRow(
        imageId: 'img',
        rowIndex: 2,
        name: '隔离患者',
        visitDate: '2026-10-08',
      ),
      _row().copyWith(uncertainFields: ['received']),
      _row().copyWith(
        tooth: const ToothCross(
          topLeft: '6',
          uncertain: true,
          checkReason: '待核对',
        ),
      ),
    ]) {
      final draft = _draft([row]);
      await checkDraftDuplicates(db, draft, paperRows: [row]);
      final notices = pendingPatientRowDuplicates(draft);
      if (row.receivableText == null) {
        expect(notices, isEmpty);
      } else {
        expect(notices, isEmpty);
        final partial = patientRowDuplicateNotices(draft).single;
        expect(partial['summary'], contains('业务内容匹配 1/2 类'));
        expect(partial['summary'], contains('识别待核对，不计为已匹配'));
      }
    }
  });
  test('只有牙位和收费两类，牙位待核对不能凭收费一类判疑似', () async {
    final db = await _open();
    final row = _row(
      appointment: null,
    ).copyWith(tooth: const ToothCross(topLeft: '6', uncertain: true));
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(
      patientRowDuplicateNotices(draft).single['summary'],
      contains('业务内容匹配 1/2 类'),
    );
  });
  test('基本资料仅3/5相似不足以判疑似', () async {
    final db = await _open();
    await db.update('patients', {'address': '张家门', 'age': 0});
    final row = _row(phone: '13900000000', age: '79', address: '张家门村');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
  });
  test('姓名识别偏差和治疗收费文字相近，可匹配历史中的记录', () async {
    final db = await _open();
    await db.update('patients', {
      'dental_condition': jsonEncode({
        'date-0': '2020-01-01',
        'chart1-top-left-0': '7',
        'chart1-note-0': '其他历史',
        'date-3': '2026-10-08',
        'chart1-top-left-3': '6',
        'chart1-note-3': '根管治疗',
      }),
    });
    await db.update('financial_items', {'item_name': '根管治疗'});
    await db.update('appointments', {
      'treatment_type': jsonEncode({
        'treatments': ['根管治疗'],
        'teethData': [
          {'topLeft': '6'},
        ],
      }),
    });
    final row = _row(
      name: '隔黎患者',
      treatment: '根管冶疗',
      chargeItem: '根管冶疗',
      project: '根管冶疗',
    );
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(
      pendingPatientRowDuplicates(draft).single['summary'],
      contains('业务内容匹配 2/2 类'),
    );
  });
  test('两类业务只有收费匹配、牙位历史文字缺失，不判疑似', () async {
    final db = await _open();
    await db.update('patients', {
      'dental_condition': jsonEncode({
        'date-3': '2026-10-08',
        'chart1-top-left-3': '6',
      }),
    });
    final row = _row();
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
    final notice = patientRowDuplicateNotices(draft).single;
    expect(notice['summary'], contains('业务内容匹配 1/2 类'));
    expect(notice['summary'], contains('历史治疗文字未填'));
  });
  test('部分旧内容相符但存在明确新增时展示差异，不标为整行重复或阻断', () async {
    final db = await _open();
    final row = _row(teeth: '7', project: '新项目');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
    final notice = patientRowDuplicateNotices(draft).single;
    expect(notice['suspected'], isFalse);
    expect(notice['summary'], contains('业务内容匹配 1/2 类'));
    expect(draft.items.any(hasUnconfirmedDuplicate), isFalse);
  });
  test('只有年龄性别相同但身份依据不匹配，不能拼接别人的历史', () async {
    final db = await _open();
    final row = _row(name: '另一患者', phone: '13900000000');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(patientRowDuplicateNotices(draft), isEmpty);
  });
  for (final entry
      in <String, (String, String, Object)>{
        '收费数量变化': ('charge', 'quantity', 2),
        '加工费变化': ('charge', 'processingFee', 10),
        '支付方式变化': ('charge', 'paymentMethod', '现金'),
      }.entries) {
    test('${entry.key}按最终草稿判断，不能被原识别值覆盖', () async {
      final db = await _open();
      final row = _row();
      final draft = _draft([row]);
      final (kind, field, value) = entry.value;
      final item = draft.items.firstWhere((i) => i.kind == kind);
      item.fields[field] = value;
      if (field == 'time') item.fields['timeManual'] = true;
      await checkDraftDuplicates(db, draft, paperRows: [row]);
      expect(pendingPatientRowDuplicates(draft), isEmpty);
    });
  }
  test('标点空白和牙位顺序可兼容，明确新增治疗文字不相似', () async {
    final db = await _open();
    await db.update('patients', {
      'dental_condition': jsonEncode({
        'date-3': '2026-10-08',
        'chart1-top-left-3': '76',
        'chart1-note-3': '补牙',
      }),
    });
    await db.update('appointments', {
      'treatment_type': jsonEncode({
        'treatments': ['复诊'],
        'teethData': [
          {'topLeft': '76'},
        ],
      }),
    });
    final row = _row(teeth: '67', treatment: '补 牙。');
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), hasLength(1));
    final added = _row(treatment: '补牙并拔牙');
    final changed = _draft([added]);
    await checkDraftDuplicates(db, changed, paperRows: [added]);
    expect(pendingPatientRowDuplicates(changed), isEmpty);
  });
  test('同批重复照片按行互相提示，但新治疗的另一行正常保留', () async {
    final db = await _open();
    final rows = [
      _row(image: 'a'),
      _row(image: 'b'),
      _row(image: 'c', treatment: '新治疗'),
    ];
    final draft = _draft(rows, patientId: null);
    await checkDraftDuplicates(db, draft, paperRows: rows);
    expect(pendingPatientRowDuplicates(draft).map((r) => r['imageId']), [
      'a',
      'b',
    ]);
    final filtered =
        excludeDuplicateRows(
          applyVisitScope(
            rows: rows,
            scope: VisitScope(anchorDate: DateTime(2026, 10, 8)),
          ),
          {'a#2': patientRowSourceSignature(rows.first)},
        ).included;
    final rebuilt = _draft(filtered, patientId: null);
    await checkDraftDuplicates(db, rebuilt, paperRows: filtered);
    expect(pendingPatientRowDuplicates(rebuilt), isEmpty);
    expect(filtered.map((r) => r.imageId), ['b', 'c']);
  });
  test('跳过重复首行不破坏后续续行归属；修改该行新增内容后旧跳过决定失效', () {
    final first = _row();
    const next = PaperRow(
      imageId: 'img',
      rowIndex: 3,
      continuesPrevious: true,
      tooth: ToothCross(topLeft: '7'),
      visitItem: '新治疗',
    );
    final scope = VisitScope(anchorDate: DateTime(2026, 10, 8));
    final scoped = applyVisitScope(rows: [first, next], scope: scope);
    final original = scoped.included.first;
    final skips = {'img#2': patientRowSourceSignature(original)};
    final remaining = excludeDuplicateRows(scoped, skips).included;
    expect(remaining, hasLength(1));
    expect(remaining.single.name, first.name);
    expect(remaining.single.visitDate, first.visitDate);
    final changed = applyVisitScope(
      rows: [first.copyWith(visitItem: '新治疗'), next],
      scope: scope,
    );
    expect(excludeDuplicateRows(changed, skips).included, hasLength(2));
  });
  test('实际草稿生成与整行判重衔接，保留原收费校验和全部业务条目', () async {
    final db = await _open();
    final row = _row();
    final scope = VisitScope(anchorDate: DateTime(2026, 10, 8));
    final draft = buildPatientDraft(
      scoped: applyVisitScope(rows: [row], scope: scope),
      scopes: {AiScope.patient, AiScope.finance},
      visitScope: scope,
      matchOf:
          (_) => const PatientMatch(MatchKind.unique, [
            PatientCandidate(
              id: 1,
              name: '隔离患者',
              gender: '男',
              age: 30,
              phone: '13800000000',
            ),
          ], '测试'),
      dentalJsonOf:
          (_) => jsonEncode({
            'date-3': '2026-10-08',
            'chart1-top-left-3': '6',
            'chart1-note-3': '补牙',
          }),
      existingCharges: [],
      existingAppointments: [],
    );
    final kinds = draft.items.map((i) => i.kind).toList();
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingPatientRowDuplicates(draft), hasLength(1));
    expect(draft.items.map((i) => i.kind), kinds);
    expect(kinds, containsAll(['patient', 'tooth', 'charge']));
    final charge = draft.items.firstWhere((item) => item.kind == 'charge');
    charge.fields.remove('paymentMethod');
    refreshDraftItem(charge);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    expect(pendingChecks(charge), contains('payment'));
    expect(charge.action, DraftAction.incomplete);
    expect(
      planSubmit(
        draft,
        shownVersion: draft.version,
        displayed: true,
        partial: false,
      ).allowed,
      isFalse,
    );
  });
  test('本批 OCR 略有差异仍按高相似整行核对，新增牙位和收费保留', () async {
    final db = await _open();
    final rows = [
      _row(
        image: 'a',
        name: '王素茹',
        address: '张家门',
        treatment: '根管治疗',
        chargeItem: '根管治疗',
      ),
      _row(
        image: 'b',
        name: '王素如',
        address: '张家门村',
        treatment: '根管冶疗',
        chargeItem: '根管冶疗',
      ),
      _row(image: 'c', name: '王素如', address: '张家门村', teeth: '7', paid: '200'),
    ];
    final draft = _draft(rows, patientId: null);
    await checkDraftDuplicates(db, draft, paperRows: rows);
    expect(pendingPatientRowDuplicates(draft).map((row) => row['imageId']), [
      'a',
      'b',
    ]);
  });
  test('患者判重完全忽略纸面末尾预约两列及对应确认签名', () async {
    final db = await _open();
    final original = _row();
    final changed = _row(appointment: '2030-12-31', project: '新预约项目');
    expect(
      patientRowSourceSignature(original),
      patientRowSourceSignature(changed),
    );
    final draft = _draft([changed]);
    await checkDraftDuplicates(db, draft, paperRows: [changed]);
    expect(pendingPatientRowDuplicates(draft), hasLength(1));
  });
  test('本批两张全部业务不确定不能仅凭表面内容相同绕过门槛', () async {
    final db = await _open();
    final rows = [
      for (final image in ['a', 'b'])
        _row(image: image).copyWith(uncertainFields: ['tooth', 'received']),
    ];
    final draft = _draft(rows, patientId: null);
    await checkDraftDuplicates(db, draft, paperRows: rows);
    expect(pendingPatientRowDuplicates(draft), isEmpty);
  });
  test('放行按行签名持久化，内容改变或新增命中后重新确认，已保存操作不拦截', () async {
    final db = await _open();
    final row = _row();
    final draft = _draft([row]);
    await checkDraftDuplicates(db, draft, paperRows: [row]);
    final notice = pendingPatientRowDuplicates(draft).single;
    final approvals = {'img#2': notice['signature'] as String};
    final document = AiSessionDocument(
      sessionId: 'local',
      accountUserId: 1,
      databaseUuid: 'db',
      mode: AiSessionMode.patient,
      scopes: {AiScope.patient, AiScope.finance},
      anchorDate: DateTime(2026, 10, 8),
      rowDuplicateApprovals: approvals,
    );
    final restored = parseAiSession(jsonEncode(document.toJson()));
    expect(restored?.rowDuplicateApprovals, approvals);
    await checkDraftDuplicates(
      db,
      draft,
      paperRows: [row],
      rowApprovals: approvals,
    );
    expect(pendingPatientRowDuplicates(draft), isEmpty);
    final fee = Map<String, Object?>.from(
      (await db.query('financial_items')).single,
    )..remove('id');
    await db.insert('financial_items', fee);
    await checkDraftDuplicates(
      db,
      draft,
      paperRows: [row],
      rowApprovals: approvals,
    );
    expect(pendingPatientRowDuplicates(draft), hasLength(1));
    await checkDraftDuplicates(
      db,
      draft,
      paperRows: [row],
      savedLabels: {'patient 0'},
    );
    expect(pendingPatientRowDuplicates(draft), isEmpty);
  });
  testWidgets('整行卡明确姓名日期原图行号，显示两边内容，三个动作各自独立', (tester) async {
    var opens = 0, skips = 0, keeps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientRowDuplicateCard(
            name: '隔离患者',
            date: '2026-10-08',
            source: '图2 第3行',
            paper: '牙位 6；补牙；100',
            matches: const ['已有牙位 6，补牙', '已有收费 100'],
            onOpenImage: () => opens++,
            onSkip: () => skips++,
            onKeep: () => keeps++,
          ),
        ),
      ),
    );
    expect(find.text('图2 第3行'), findsOneWidget);
    expect(find.textContaining('整行疑似重复'), findsOneWidget);
    expect(find.textContaining('本次识别'), findsNothing);
    await tester.tap(find.text('查看原图 · 图2 第3行'));
    expect(opens, 1);
    expect(skips, 0);
    expect(keeps, 0);
    await tester.tap(find.byKey(const ValueKey('duplicate-details-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('本次识别'), findsOneWidget);
    expect(find.textContaining('已有牙位 6，补牙'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('duplicate-details-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('本次识别'), findsNothing);
    await tester.tap(find.text('跳过此行'));
    await tester.tap(find.text('此行仍然录入'));
    expect(skips, 1);
    expect(keeps, 1);
  });
  testWidgets('原图查看器保留纸表行号，图片丢失明确提示且不影响草稿', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChatImageViewer(
          images: const [
            AiSessionImage(
              id: 'img',
              sha256: 'test',
              relativePath: 'local',
              mimeType: 'image/png',
            ),
          ],
          initial: 0,
          sourceLabel: '纸表第 3 行',
          load: (_) async => throw StateError('隔离图片不存在'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('图片 1 / 1 · 纸表第 3 行'), findsOneWidget);
    expect(find.text('图片已不在本机'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('部分相似卡显示匹配数量和差异，明确保留新增且不提供整行跳过', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PatientRowDuplicateCard(
            name: '隔离患者',
            date: '2026-10-08',
            source: '第2行',
            paper: '新增牙位 7',
            matches: const ['已有收费 100'],
            suspected: false,
            summary: '基本资料匹配 3/4 项；业务内容匹配 1/2 类，牙位新增',
            onOpenImage: () {},
            onSkip: () {},
            onKeep: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('业务内容匹配 1/2 类'), findsNothing);
    expect(find.textContaining('部分相似'), findsOneWidget);
    expect(find.textContaining('整行疑似重复'), findsNothing);
    expect(find.text('跳过此行'), findsNothing);
    expect(find.textContaining('本提示不拦截'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('duplicate-details-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('业务内容匹配 1/2 类'), findsOneWidget);
  });
}
