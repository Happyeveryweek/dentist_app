import 'dart:convert';
import 'dart:io';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:dentist_app/features/users/services/password_service.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _actor = ClinicActor(userId: 1, role: 'admin', doctor: '王医生');
const _dental = '{"date-1":"2026-10-20","chart1-topLeft-1":"6"}';

Future<(PatientSyncSession, Directory)> _open() async {
  final root = await Directory.systemTemp.createTemp('ai-submit-retry-');
  const uuid = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
  const device = 'ffffffffffffffffffffffffffffffff';
  SyncRuntime.instance.configurationRequiresRestart = false;
  final primary = await SqlitePrimaryStore.open(
    path: '${root.path}/primary.sqlite',
    databaseUuid: uuid,
  );
  await primary.ensureActor(1);
  await primary.database.update(
    'users',
    {'password': PasswordService().hashPassword('replica-test-password')},
    where: 'id = ?',
    whereArgs: [1],
  );
  await primary.database.close();
  final config = Directory('${root.path}/config');
  await config.create();
  await File('${config.path}/sync_profile_v2.json').writeAsString(
    jsonEncode({
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': uuid,
      'device_id': device,
      'actor_user_id': 1,
      'mysql_reconnect_interval_seconds': 300,
      'primary_kind': 'sqlite_surrogate',
      'primary_sqlite_path': '${root.path}/primary.sqlite',
      'data_directory': '${root.path}/data',
    }),
  );
  final session =
      (await SyncSessionFactory.attachFromConfigDirectory(config.path))!;
  await session.recoverAfterAuthentication(1);
  session.markOffline('ai-submit-retry-test');
  return (session, root);
}

DraftItem _item(
  String id,
  String label,
  String kind,
  String group,
  DraftAction action,
  Map<String, Object?> fields, {
  int? row,
  int? baseRevision,
}) => DraftItem(
  id: id,
  label: label,
  kind: kind,
  action: action,
  source: 'img-1 第 ${row ?? 1} 行',
  fields: fields,
  groupKey: group,
  baseRevision: baseRevision,
);

List<DraftItem> _newRecord(String group, String name, int row) => [
  _item('$group-p', '患者 $row', 'patient', group, DraftAction.create, {
    'name': name,
    'gender': '女',
    'age': '30',
    'phone': '1380000000$row',
    'visitDate': '2026-10-20',
    'candidates': const [],
  }, row: row),
  _item('$group-t', '牙位 $row', 'tooth', group, DraftAction.update, {
    'dentalJson': _dental,
  }, row: row),
  _item('$group-c1', '收费 ${row}1', 'charge', group, DraftAction.create, {
    'itemName': '补牙',
    'itemPrice': 200.0,
    'totalPrice': 150.0,
    'chargeDate': '2026-10-20',
    'paymentMethod': '现金',
  }, row: row),
  _item('$group-c2', '收费 ${row}2', 'charge', group, DraftAction.create, {
    'itemName': '洁牙',
    'itemPrice': 100.0,
    'totalPrice': 100.0,
    'chargeDate': '2026-10-20',
    'paymentMethod': '微信',
  }, row: row),
  _item('$group-a', '预约 $row', 'appointment', group, DraftAction.create, {
    'date': '2026-10-27',
    'item': '复诊',
  }, row: row),
];

EntryDraft _draft(List<DraftItem> items) => EntryDraft(
  version: 1,
  mode: AiSessionMode.patient,
  scopes: const {AiScope.patient},
  items: items,
);

AiSessionDocument _doc(EntryDraft draft) => AiSessionDocument(
  sessionId: 's-retry',
  accountUserId: 1,
  databaseUuid: 'db',
  mode: AiSessionMode.patient,
  scopes: const {AiScope.patient},
  anchorDate: DateTime(2026, 10, 20),
)..draft = draft;

/// 一次提交：可指定在某一项写库前“崩溃”（persist 抛错），返回回执行与已录入记录。
Future<(List<String>, List<SubmittedRecord>)> _run(
  PatientSyncSession session,
  AiSessionDocument doc, {
  String? crashBefore,
  Map<String, SubmittedRecord> submitted = const {},
  void Function(String json)? saved,
}) async {
  final draft = doc.draft!;
  lockSubmittedRecords(draft, submitted);
  final plan = planSubmit(
    draft,
    shownVersion: draft.version,
    displayed: true,
    partial: true,
  );
  var crashed = false;
  final results = await submitEntryDraft(
    session: session,
    actor: _actor,
    draft: draft,
    plan: plan,
    persist: () async {
      saved?.call(jsonEncode(doc.toJson()));
      final target = crashBefore == null ? null : draft.byLabel(crashBefore);
      if (!crashed && target != null && target.operationId != null) {
        crashed = true;
        throw StateError('模拟写库前中断');
      }
    },
    lookupPatients:
        (name) async => [
          for (final row in await session.cache.query(
            'patients',
            where: 'name = ?',
            whereArgs: [name],
          ))
            PatientCandidate(
              id: row['id'] as int,
              name: '${row['name']}',
              gender: '${row['gender']}',
              age: (row['age'] as int?) ?? 0,
            ),
        ],
  );
  final lines = [for (final r in results) '${r.label}：${r.state}。${r.detail}'];
  final records = recordsFromResults(
    draft: draft,
    submittedItems: plan.ready,
    results: lines,
    at: DateTime(2026, 10, 20),
  );
  return (lines, records);
}

Future<int> _count(PatientSyncSession s, String table, [String? where]) async =>
    (await s.cache.query(table, where: where)).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(() async => SyncRuntime.instance.releaseSession());
  medicalRecordNumberTests();

  test('新旧草稿的患者空年龄直接录入为 0，不要求补充说明', () async {
    final (session, root) = await _open();
    try {
      final values = <String?>[null, '', '  ', '0', '7岁'];
      for (var index = 0; index < values.length; index++) {
        final patient =
            _newRecord('age-$index', '空年龄患者$index', index + 1).first;
        if (index == 0) {
          patient.fields.remove('age');
        } else {
          patient.fields['age'] = values[index];
        }
        final (lines, _) = await _run(session, _doc(_draft([patient])));
        final saved = await session.cache.query(
          'patients',
          where: 'name = ?',
          whereArgs: ['空年龄患者$index'],
        );
        expect(saved, hasLength(1), reason: lines.join('\n'));
        expect(saved.single['age'], index == values.length - 1 ? 7 : 0);
      }
    } finally {
      await session.close();
      await root.delete(recursive: true);
    }
  });

  test('年龄标记为看不清的旧草稿不按空白写入 0', () async {
    final (session, root) = await _open();
    try {
      final patient = _newRecord('uncertain-age', '年龄不清患者', 1).first;
      patient.fields['age'] = null;
      patient.fields['ageUncertain'] = true;
      final (lines, _) = await _run(session, _doc(_draft([patient])));
      expect(
        await session.cache.query('patients'),
        isEmpty,
        reason: lines.join('\n'),
      );
      expect(lines.join('\n'), contains('年龄看不清'));
    } finally {
      await session.close();
      await root.delete(recursive: true);
    }
  });

  test('新患者：收费中断 → 不算录入；重启后重试只补收费，患者／牙位／预约不重复', () async {
    final (session, root) = await _open();
    try {
      final doc = _doc(_draft(_newRecord('g1', '重试甲', 1)));
      var stored = '';
      final (lines1, done1) = await _run(
        session,
        doc,
        crashBefore: '收费 12',
        saved: (json) => stored = json,
      );
      expect(done1, isEmpty, reason: lines1.join('\n'));
      expect(lines1.any((l) => l.startsWith('收费 12：结果待核实')), isTrue);
      final outcome = recordOutcome(
        draft: doc.draft!,
        submittedItems: doc.draft!.items,
        results: lines1,
        succeededKeys: const {},
        order: paperOrder(doc.draft!, ['img-1']),
      );
      expect(outcome.failed, hasLength(1));
      expect(await _count(session, 'patients'), 1);
      expect(await _count(session, 'financial_items'), 1);
      final opsBefore = await _count(session, 'app_local_outbox');

      // 模拟 App 重启：从会话存档还原草稿（含操作号），再重试。
      final reloaded = parseAiSession(stored)!;
      expect(reloaded.draft!.byLabel('患者 1')!.operationId, isNotNull);
      final (lines2, done2) = await _run(session, reloaded);
      expect(done2, hasLength(1), reason: lines2.join('\n'));
      expect(await _count(session, 'patients'), 1);
      expect(await _count(session, 'financial_records'), 1);
      expect(await _count(session, 'financial_items'), 2);
      expect(await _count(session, 'appointments'), 1);
      // 只新增了收费 12 这一条操作。
      expect(await _count(session, 'app_local_outbox'), opsBefore + 1);
      final patient = (await session.cache.query('patients')).single;
      expect(patient['dental_condition'], _dental);
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });

  test('老患者：更新资料后预约中断；重试不重复更新、不重复牙位，预约只写一次', () async {
    final (session, root) = await _open();
    try {
      final now = DateTime(2026, 10, 19, 9);
      final id = await session.saveAggregate(
        type: CommandType.patientSave,
        operationId: newSyncHexId(),
        fields: replicaFields(
          session,
          'patients',
          Patient(
            name: '老乙',
            age: 40,
            gender: '男',
            phone: '13900000000',
            createdAt: now,
            updatedAt: now,
          ).toMap(),
        ),
      );
      final revision =
          (await session.readPatient(id))!['_sync_revision'] as int?;
      final items = [
        _item('g2-p', '患者 1', 'patient', 'g2', DraftAction.update, {
          'name': '老乙',
          'patientId': id,
          'gender': '男',
          'age': '41',
          'phone': '13900000000',
          'address': '新地址',
        }, baseRevision: revision),
        _item('g2-t', '牙位 1', 'tooth', 'g2', DraftAction.update, {
          'patientId': id,
          'dentalJson': _dental,
        }),
        _item('g2-a', '预约 1', 'appointment', 'g2', DraftAction.create, {
          'patientId': id,
          'date': '2026-10-27',
          'item': '复诊',
        }),
      ];
      var stored = '';
      final doc = _doc(_draft(items));
      final (lines1, done1) = await _run(
        session,
        doc,
        crashBefore: '预约 1',
        saved: (json) => stored = json,
      );
      expect(done1, isEmpty, reason: lines1.join('\n'));
      expect(await _count(session, 'appointments'), 0);
      final opsBefore = await _count(session, 'app_local_outbox');

      final reloaded = parseAiSession(stored)!;
      final (lines2, done2) = await _run(session, reloaded);
      expect(done2, hasLength(1), reason: lines2.join('\n'));
      expect(await _count(session, 'patients'), 1);
      expect(await _count(session, 'appointments'), 1);
      expect(await _count(session, 'app_local_outbox'), opsBefore + 1);
      final patient = await session.readPatient(id);
      expect(patient!['age'], 41);
      expect(patient['address'], '新地址');
      expect(patient['dental_condition'], _dental);
      final patientReceipt = lines2.singleWhere(
        (line) => line.startsWith('患者 1：'),
      );
      expect(patientReceipt, contains('更新资料：年龄：40 → 41、地址：未填 → 新地址'));
      expect(patientReceipt, isNot(contains('电话：')));
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });

  test('全部录入：一条失败一条成功；再次全部录入只重试失败的那条', () async {
    final (session, root) = await _open();
    try {
      final doc = _doc(
        _draft([..._newRecord('g1', '全部甲', 1), ..._newRecord('g2', '全部乙', 2)]),
      );
      final (lines1, done1) = await _run(session, doc, crashBefore: '收费 21');
      expect(done1.map((r) => r.name), ['全部甲'], reason: lines1.join('\n'));
      final submitted = {for (final r in done1) r.key: r};
      final opsBefore = await _count(session, 'app_local_outbox');

      final (lines2, done2) = await _run(session, doc, submitted: submitted);
      expect(done2.map((r) => r.name), ['全部乙'], reason: lines2.join('\n'));
      // 甲已锁定不再提交，乙只补收费 21。
      expect(lines2.any((l) => l.startsWith('患者 1：')), isFalse);
      expect(await _count(session, 'app_local_outbox'), opsBefore + 1);
      expect(await _count(session, 'patients'), 2);
      expect(await _count(session, 'financial_records'), 2);
      expect(await _count(session, 'financial_items'), 4);
      expect(await _count(session, 'appointments'), 2);
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });

  test('预约牙位：只写该行十字图，回查牙位与项目一致；没有牙位留空', () async {
    final (session, root) = await _open();
    try {
      final items = _newRecord('g9', '李明远', 1);
      final appointment = items.last;
      appointment.fields['tooth'] = {
        'topLeft': '',
        'topRight': '',
        'bottomLeft': '6',
        'bottomRight': '',
      };
      appointment.fields['item'] = '种植一期';
      final doc = _doc(_draft(items));
      final (lines, done) = await _run(session, doc);
      expect(done, hasLength(1), reason: lines.join('\n'));
      expect(lines.where((l) => l.contains('结果待核实')), isEmpty);
      final stored = (await session.cache.query('appointments')).single;
      final type = jsonDecode('${stored['treatment_type']}') as Map;
      expect(type['teethData'], [
        {'topLeft': '', 'topRight': '', 'bottomLeft': '6', 'bottomRight': ''},
      ]);
      expect(type['treatments'], ['种植一期']);
      expect(appointmentWriteMismatch(appointment, stored), isNull);
      // 回查发现牙位被改动 → 报不一致。
      final tampered = {
        ...stored,
        'treatment_type': jsonEncode({
          'teethData': [
            {
              'topLeft': '21',
              'topRight': '',
              'bottomLeft': '',
              'bottomRight': '',
            },
          ],
          'treatments': ['种植一期'],
        }),
      };
      expect(appointmentWriteMismatch(appointment, tampered), '牙位');
      // 格式化查询结果：项目 + 牙位十字图，不显示原始 JSON。
      final entry = formatAppointmentEntry(stored);
      expect(entry.items, ['种植一期']);
      expect(entry.dentalJson, contains('"chart1-bottom-left-1":"6"'));
      expect(appointmentTeethText(entry.teeth), '左下6');
      // 没有牙位的预约：teethData 为空。
      final plain = DraftItem(
        id: 'x',
        label: '预约 9',
        kind: 'appointment',
        action: DraftAction.create,
        source: 'img-1 第 2 行',
        fields: {'date': '2026-10-27', 'item': '拍片'},
      );
      expect(jsonDecode(appointmentTreatmentJson(plain))['teethData'], isEmpty);
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });
}

void medicalRecordNumberTests() {
  test('AI 新患者：病历号 max+1 依次递增；中断重试沿用原号', () async {
    final (session, root) = await _open();
    try {
      await session.saveAggregate(
        type: CommandType.patientSave,
        fields: {
          'name': '老患者',
          'age': 50,
          'gender': '男',
          'phone': '[]',
          'medical_record_number': 41,
          'first_visit_date': '2026-01-01',
          'created_at': '2026-01-01T00:00:00',
          'updated_at': '2026-01-01T00:00:00',
        },
      );
      final doc = _doc(
        _draft([..._newRecord('g1', '病历甲', 1), ..._newRecord('g2', '病历乙', 2)]),
      );
      var stored = '';
      final (lines1, _) = await _run(
        session,
        doc,
        crashBefore: '收费 22',
        saved: (json) => stored = json,
      );
      expect(lines1.first, '患者 1：主库已确认。新增患者；病历号 42');
      expect(
        lines1.any((l) => l.startsWith('患者 2：') && l.endsWith('病历号 43')),
        isTrue,
      );
      final reloaded = parseAiSession(stored)!;
      expect(
        reloaded.draft!.byLabel('患者 2')!.fields['medicalRecordNumber'],
        43,
      );
      final (lines2, _) = await _run(session, reloaded);
      expect(
        lines2.where((l) => l.startsWith('患者 2：')).single,
        endsWith('病历号 43'),
      );
      final numbers = <int>[
        for (final row in await session.cache.query('patients', orderBy: 'id'))
          row['medical_record_number'] as int,
      ];
      // 每个号码只出现一次（本地新建的 id 为负数，不按 id 排序比较）。
      expect(numbers.toList()..sort(), [41, 42, 43]);
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });
}
