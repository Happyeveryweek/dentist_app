import 'dart:convert';
import 'package:dentist_app/features/ai_assistant/services/entry_start_review.dart';
import 'dart:typed_data';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';

import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/appointment_book.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_client.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_duplicate_checker.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/paper_table_cell.dart';
import 'package:dentist_app/features/ai_assistant/services/paper_table_recognize.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:dentist_app/features/ai_assistant/services/visit_revision.dart';
import 'package:dentist_app/features/ai_assistant/widgets/appointment_book_editor.dart';
import 'package:dentist_app/features/ai_assistant/widgets/compact_dental_chart.dart';
import 'package:dentist_app/features/ai_assistant/widgets/draft_patient_search_sheet.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_visual.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_screen.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _candidate = PatientCandidate(
  id: 1,
  name: '预约测试患者',
  gender: '女',
  age: 50,
  medicalRecordNumber: '42',
  revision: 1,
);
const _actor = ClinicActor(userId: 1, role: 'admin');
PaperRow _row({
  String image = 'photo',
  int index = 1,
  String? name = '预约测试患者',
  String? number = '42',
  String project = '根管治疗',
  String date = '2026-11-15',
  String teeth = '6',
}) => PaperRow(
  imageId: image,
  rowIndex: index,
  name: name,
  recordNumber: number,
  appointmentDate: date,
  appointmentItem: project,
  visitDate: date,
  tooth: ToothCross(bottomLeft: teeth),
);
EntryDraft _draft(List<PaperRow> rows) => buildAppointmentBookDraft(
  rows: rows,
  matchOf: (_) => const PatientMatch(MatchKind.unique, [_candidate], '测试关联'),
);

class _Store extends AiSessionStore {
  String? saved;
  bool fail = false;
  @override
  Future<void> save(AiSessionDocument document) async {
    if (fail) throw StateError('isolated save failure');
    saved = jsonEncode(document.toJson());
  }

  @override
  Future<List<int>> readImage(
    AiSessionDocument document,
    AiSessionImage image,
  ) async => img.encodePng(img.Image(width: 100, height: 100));
}

class _HistoryStore extends _Store {
  @override
  Future<AiSessionDocument?> load(
    int accountUserId,
    String databaseUuid,
    String sessionId,
  ) async => saved == null ? null : parseAiSession(saved!);

  @override
  Future<List<AiSessionDocument>> list(
    int accountUserId,
    String databaseUuid,
  ) async => [if (saved != null) parseAiSession(saved!)!];
}

class _HistoryController extends AiAssistantController {
  _HistoryController(_HistoryStore store) : super(store: store);
  Future<void>? resuming;

  @override
  Future<void> resume(String sessionId) => resuming = super.resume(sessionId);
}

class _Client extends AiClient {
  _Client({this.rows});
  final List<Map<String, Object?>>? rows;
  final bodies = <Map<String, Object?>>[];
  final efforts = <String?>[];
  @override
  Future<Map<String, Object?>> respond({
    required String apiKey,
    required String baseUrl,
    required Map<String, Object?> body,
    String? reasoningEffort,
  }) async {
    bodies.add(body);
    efforts.add(reasoningEffort);
    return {
      'output_text': jsonEncode({
        'rows':
            rows ??
            [
              {
                'imageId': 'photo',
                'rowIndex': 1,
                'name': '预约测试患者',
                'recordNumber': '42',
                'visitDate': '2026-10-31',
                'gender': '女',
                'ageText': '50',
                'phone': '13800000000',
                'appointmentDate': '11月15日',
                'appointmentItem': '根管治疗',
                'tooth': {
                  'topLeft': '',
                  'topRight': '',
                  'bottomLeft': '6',
                  'bottomRight': '',
                  'note': '',
                  'uncertain': false,
                },
                'uncertainFields': [],
              },
            ],
      }),
    };
  }
}

class _UiController extends AiAssistantController {
  String patientPhone = '13800000000';
  _UiController() : super(store: _Store()) {
    document = _document([_row()]);
    showSetup = false;
  }
  @override
  Future<Map<String, Object?>> appointmentPatientDetails(int patientId) async =>
      {
        'name': _candidate.name,
        'medicalRecordNumber': '42',
        'gender': '女',
        'age': 50,
        'phone': patientPhone,
        'address': '测试村',
        'dentalCondition': jsonEncode({
          'date-9': '2025-11-06',
          'chart1-bottom-left-9': '6',
          'chart1-note-9': '旧治疗',
        }),
      };
}

class _StrikeUiController extends _UiController {
  String? choice;
  _StrikeUiController() {
    document = _document([
      _row().copyWith(strikeUncertain: true, strikeNote: '项目格有划线，无法判断是否作废'),
    ]);
  }
  @override
  Future<void> chooseStrike(String rowRef, {required bool keep}) async {
    choice = '$rowRef/$keep';
  }
}

class _ReviewUiController extends _UiController {
  String? confirmed;
  _ReviewUiController() {
    document = _document([
      _row().copyWith(
        tooth: const ToothCross(bottomLeft: '6', uncertain: true),
        uncertainFields: ['tooth', 'appointmentItem'],
      ),
    ]);
  }
  @override
  Future<bool> confirmTooth(DraftItem item) async {
    confirmed = item.id;
    return false;
  }
}

class _AcceptToothUiController extends _UiController {
  @override
  Future<bool> confirmTooth(DraftItem item) async {
    final current = document;
    final draft = current?.draft;
    if (current == null || draft == null) return false;
    markAppointmentTeethReviewed(draft, current.rows);
    notifyListeners();
    return true;
  }
}

Future<PatientSyncSession> _session() async {
  final cache = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await ReplicaDatabaseFactory(SyncTableRegistry.instance).createSchema(cache);
  final primary = await SqlitePrimaryStore.open(
    path: inMemoryDatabasePath,
    databaseUuid: _uuid,
  );
  await primary.ensureActor(1);
  await primary.readCommitted((tx) async {
    await tx.insertRow(
      'patients',
      Patient(
          id: 1,
          name: _candidate.name,
          medicalRecordNumber: 42,
          age: 50,
          gender: '女',
          phone: '13800000000',
          dentalCondition: jsonEncode({
            'date-9': '2025/11/6 19:20:00.434',
            'chart1-bottom-left-9': '6',
            'chart1-note-9': '旧治疗',
          }),
        ).toMap()
        ..['id'] = 1,
    );
    await tx.writeRowState(
      table: 'patients',
      id: 1,
      revision: 1,
      deleted: false,
    );
  });
  final session = PatientSyncSession(
    store: primary,
    cache: cache,
    databaseUuid: _uuid,
    deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    actorUserId: 1,
    registry: SyncTableRegistry.instance,
    reconnectSeconds: 30,
  );
  await session.publishInitialSnapshot();
  SyncRuntime.instance.configurationRequiresRestart = false;
  SyncRuntime.instance.bindSession(session);
  await session.recoverAfterAuthentication(1);
  addTearDown(() async {
    if (identical(SyncRuntime.instance.session, session)) {
      SyncRuntime.instance.session = null;
    }
    await session.close();
    await cache.close();
  });
  return session;
}

AiSessionDocument _document(List<PaperRow> rows) => AiSessionDocument(
  sessionId: 'appointment-test',
  accountUserId: 1,
  databaseUuid: _uuid,
  mode: AiSessionMode.patient,
  scopes: {AiScope.appointment},
  anchorDate: DateTime(2026, 10, 31),
  allDates: true,
  rows: rows,
  draft: _draft(rows),
);
AiAssistantController _controller(
  PatientSyncSession session,
  _Store store,
  AiSessionDocument document, {
  _Client? client,
}) {
  final controller =
      AiAssistantController(
          store: store,
          client: client,
          clock: () => DateTime(2026, 10, 31),
        )
        ..boundSession = session
        ..actor = _actor
        ..document = document;
  addTearDown(controller.dispose);
  return controller;
}

Future<List<SubmitItemResult>> _submit(
  PatientSyncSession session,
  EntryDraft draft,
) => submitEntryDraft(
  session: session,
  actor: _actor,
  draft: draft,
  plan: planSubmit(
    draft,
    shownVersion: draft.version,
    displayed: true,
    partial: false,
  ),
  persist: () async {},
  lookupPatients: (_) async => [_candidate],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('患者财务可多选，预约与两者互斥；再次点击可取消', () {
    expect(toggleEntryScope({AiScope.patient}, AiScope.finance), {
      AiScope.patient,
      AiScope.finance,
    });
    expect(
      toggleEntryScope({AiScope.patient, AiScope.finance}, AiScope.appointment),
      {AiScope.appointment},
    );
    expect(toggleEntryScope({AiScope.appointment}, AiScope.finance), {
      AiScope.finance,
    });
    expect(toggleEntryScope({AiScope.appointment}, AiScope.patient), {
      AiScope.patient,
    });
    expect(
      toggleEntryScope({AiScope.appointment}, AiScope.appointment),
      isEmpty,
    );
    expect(validEntryScopes(AiScope.values.toSet()), isFalse);
  });
  test('六种会话文字与颜色可区分', () {
    final types = [
      (AiSessionMode.query, <AiScope>{}),
      (AiSessionMode.purchase, <AiScope>{}),
      (AiSessionMode.patient, {AiScope.patient}),
      (AiSessionMode.patient, {AiScope.finance}),
      (AiSessionMode.patient, {AiScope.patient, AiScope.finance}),
      (AiSessionMode.patient, {AiScope.appointment}),
    ];
    expect(types.map((t) => entryBookLabel(t.$1, t.$2)).toSet(), hasLength(6));
    expect(
      types.map((t) => AssistantVisual.entryColor(t.$1, t.$2)).toSet(),
      hasLength(6),
    );
  });
  test('患者财务 schema 不含预约，解析也强制忽略模型额外返回的预约两列', () {
    for (final table in [true, false]) {
      final schema = entryBookSchema(appointment: false, table: table);
      final fields =
          (((schema['properties'] as Map)['rows'] as Map)['items']
                  as Map)['properties']
              as Map;
      expect(fields.containsKey('appointmentDate'), isFalse);
      expect(fields.containsKey('appointmentItem'), isFalse);
      final row =
          parseRecognition({
            'rows': [
              {
                'imageId': 'photo',
                'rowIndex': 1,
                'visitDate': '2026-10-31',
                'name': '测试',
                'appointmentDate': '2026-11-15',
                'appointmentItem': '复诊',
              },
            ],
          }, patientFinanceBook: true).rows.single;
      expect(row.appointmentDate, isNull);
      expect(row.appointmentItem, isNull);
      expect(row.visitDate, '2026-10-31');
    }
    expect(patientFinanceBookInstructions, contains('共11列'));
    expect(patientFinanceBookInstructions, contains('必须忽略'));
  });
  test('预约与患者共用手写日期解析，11.5和11月5日等写法均归一为同一天', () {
    for (final raw in [
      '11.5',
      '11月5日',
      '11/5',
      '11-5',
      '11，5',
      '2026.11.5',
      '2026年11月5日',
      '20261105',
      '2026,1105',
    ]) {
      final row = normalizeRowDates(
        parseRecognition({
          'rows': [
            {...paperRowJson(_row()), 'appointmentDate': raw},
          ],
        }, appointmentBook: true).rows.single,
        year: 2026,
      );
      expect(row.appointmentDate, '2026-11-05', reason: raw);
      expect(normalizePaperDate(raw, year: 2026), '2026-11-05', reason: raw);
      expect(
        _draft([row]).items.last.fields['date'],
        '2026-11-05',
        reason: raw,
      );
    }
    for (final instruction in ['只录入11.5', '只录入11月5日', '只录入2026-11-05']) {
      expect(
        explicitVisitScope(
          instruction,
          today: DateTime(2026, 11, 1),
        )?.explicitStart,
        DateTime(2026, 11, 5),
        reason: instruction,
      );
    }
  });
  test('预约五列 schema、病历号和短日期在规整与会话存取中保留', () {
    final schema = entryBookSchema(appointment: true);
    final fields =
        (((schema['properties'] as Map)['rows'] as Map)['items']
                as Map)['properties']
            as Map;
    expect(
      fields.keys,
      containsAll([
        'recordNumber',
        'name',
        'tooth',
        'appointmentDate',
        'appointmentItem',
      ]),
    );
    expect(fields.keys, isNot(contains('receivableText')));
    final row = normalizeRowDates(
      parseRecognition({
        'rows': [
          {
            'imageId': 'photo',
            'rowIndex': 1,
            'recordNumber': '0042',
            'appointmentDate': '11月15日',
            'appointmentItem': '复诊',
          },
        ],
      }, appointmentBook: true).rows.single,
      year: 2026,
    );
    expect(row.appointmentDate, '2026-11-15');
    expect(row.recordNumber, '0042');
    final doc = _document([row])..appointmentEdits = {'photo#1': row};
    final restored = parseAiSession(jsonEncode(doc.toJson()));
    expect(restored?.rows.single.recordNumber, '0042');
    expect(restored?.appointmentEdits['photo#1']?.recordNumber, '0042');
  });
  for (final columns in [5, 11, 13]) {
    test('$columns 列表格牙位裁格定位正确，预约牙位是第四列', () {
      final image = img.Image(width: 800, height: 500)
        ..clear(img.ColorRgb8(255, 255, 255));
      for (var col = 0; col <= columns; col++) {
        final x = 10 + (780 * col / columns).round();
        for (var y = 20; y <= 480; y++) {
          image.setPixelRgb(x, y, 0, 0, 0);
        }
      }
      for (final y in [80, 180, 280, 380, 480]) {
        for (var x = 10; x <= 790; x++) {
          image.setPixelRgb(x, y, 0, 0, 0);
        }
      }
      final grid = detectPaperTableGrid(
        Uint8List.fromList(img.encodePng(image)),
        columnCount: columns == 5 ? 5 : null,
        toothColumnIndex: columns == 5 ? 3 : 5,
      );
      expect(grid, isNotNull);
      expect(grid!.verticalXs, hasLength(columns + 1));
      expect(grid.toothColumnIndex, columns == 5 ? 3 : 5);
    });
  }
  test('预约二次牙位识别复用十字逻辑，不要求有就诊项目', () {
    final row = _row().copyWith(clearTooth: true);
    final result = applyToothCellPass(
      rows: [row],
      teeth: {'photo#1': const ToothCross(bottomLeft: '6')},
      appointmentBook: true,
    );
    expect(result.single.tooth?.bottomLeft, '6');
    expect(result.single.recordNumber, '42');
  });
  test('病历号姓名一致才自动关联；冲突、无结果、同名多位均待选；无病历号姓名唯一可关联', () {
    expect(
      matchAppointmentPatient(
        _row(),
        byNumber: [_candidate],
        byName: [_candidate],
      ).kind,
      MatchKind.unique,
    );
    expect(
      matchAppointmentPatient(
        _row(name: '另一患者'),
        byNumber: [_candidate],
        byName: [],
      ).kind,
      MatchKind.many,
    );
    expect(
      matchAppointmentPatient(
        _row(number: '999'),
        byNumber: [],
        byName: [_candidate],
      ).kind,
      MatchKind.many,
    );
    expect(
      matchAppointmentPatient(
        _row(number: null),
        byNumber: [],
        byName: [_candidate],
      ).kind,
      MatchKind.unique,
    );
    expect(
      matchAppointmentPatient(
        _row(number: null),
        byNumber: [],
        byName: [_candidate, _candidate],
      ).kind,
      MatchKind.many,
    );
    expect(
      matchAppointmentPatient(
        _row(number: null, name: null),
        byNumber: [],
        byName: [],
      ).kind,
      MatchKind.many,
    );
  });
  test('一行一条预约，未关联不允许新建患者，缺日期项目或不确定牙位均阻断', () {
    final draft = _draft([_row(), _row(index: 2, date: '2027-01-01')]);
    expect(draft.items.map((i) => i.kind), [
      'patient',
      'appointment',
      'patient',
      'appointment',
    ]);
    expect(
      draft.items
          .where((i) => i.kind == 'patient')
          .every((i) => i.action == DraftAction.exists),
      isTrue,
    );
    final unknown = buildAppointmentBookDraft(
      rows: [_row(name: null, number: null)],
      matchOf: (_) => const PatientMatch(MatchKind.none, [], '请选择患者'),
    );
    expect(
      planSubmit(
        unknown,
        shownVersion: 1,
        displayed: true,
        partial: false,
      ).allowed,
      isFalse,
    );
    for (final row in [
      _row(date: 'bad'),
      _row(project: ''),
      _row().copyWith(tooth: const ToothCross(topLeft: '6', uncertain: true)),
    ]) {
      expect(
        planSubmit(
          _draft([row]),
          shownVersion: 1,
          displayed: true,
          partial: false,
        ).allowed,
        isFalse,
      );
    }
  });
  test('只新增预约；患者整行及全部历史牙位保持原值，重试不重复新增', () async {
    final session = await _session();
    final before = jsonEncode(await session.cache.query('patients'));
    final draft = _draft([_row()]);
    final results = await _submit(session, draft);
    expect(results.last.state, '主库已确认');
    expect(await session.cache.query('appointments'), hasLength(1));
    expect(jsonEncode(await session.cache.query('patients')), before);
    await _submit(session, draft);
    expect(await session.cache.query('appointments'), hasLength(1));
    expect(jsonEncode(await session.cache.query('patients')), before);
  });
  test('提交层拒绝注入患者创建／更新、牙位、财务和混合范围任务，零写入', () async {
    final session = await _session();
    final before = jsonEncode(await session.cache.query('patients'));
    for (final (kind, action) in [
      ('patient', DraftAction.create),
      ('patient', DraftAction.update),
      ('tooth', DraftAction.append),
      ('charge', DraftAction.create),
    ]) {
      final draft = _draft([_row()]);
      draft.items.add(
        DraftItem(
          id: 'bad',
          label: 'bad',
          kind: kind,
          action: action,
          source: '',
          fields: {},
        ),
      );
      final results = await _submit(session, draft);
      expect(results.single.state, '未提交');
    }
    expect(await session.cache.query('appointments'), isEmpty);
    expect(jsonEncode(await session.cache.query('patients')), before);
  });
  test('预约历史重复可忽略纸面没有的时间，项目错字和牙位数字顺序可相近，新增日期项目牙位不误判', () async {
    final session = await _session();
    final saved = _draft([_row(teeth: '67')]);
    await _submit(session, saved);
    await session.cache.update('appointments', {
      'appointment_time': '15:30:00',
    });
    final similar = _draft([_row(project: '根管冶疗', teeth: '76')]);
    await checkDraftDuplicates(session.cache, similar);
    expect(
      similar.items.where(hasUnconfirmedDuplicate).single.kind,
      'appointment',
    );
    for (final row in [
      _row(date: '2026-11-16', teeth: '67'),
      _row(project: '根管治疗并拔牙', teeth: '67'),
      _row(teeth: '7'),
    ]) {
      final changed = _draft([row]);
      await checkDraftDuplicates(session.cache, changed);
      expect(changed.items.any(hasUnconfirmedDuplicate), isFalse);
    }
  });
  test('本批相近预约提示来源行；放行绑定输入，编辑变化后须重新确认', () async {
    final session = await _session();
    final draft = _draft([_row(image: 'a'), _row(image: 'b', project: '根管冶疗')]);
    await checkDraftDuplicates(session.cache, draft);
    final appointments =
        draft.items.where((i) => i.kind == 'appointment').toList();
    expect(appointments.every(hasUnconfirmedDuplicate), isTrue);
    expect(
      '${appointments.first.fields['duplicateMatches']}',
      contains('b 第 1 行'),
    );
    approveDuplicate(appointments.first);
    expect(hasUnconfirmedDuplicate(appointments.first), isFalse);
    appointments.first.fields['item'] = '根管治療';
    await checkDraftDuplicates(session.cache, draft);
    // 内容签名变化，即便仍高度相近也不沿用原确认。
    expect(appointments.first.fields['duplicateApproval'], isNull);
  });
  test('控制器支持五项编辑、关联、更换患者前验证、失败回滚和只读患者详情，数据库无变动', () async {
    final session = await _session();
    final store = _Store();
    final doc = _document([_row(number: '999', name: '错误姓名')]);
    final controller = _controller(session, store, doc);
    final before = jsonEncode(await session.cache.query('patients'));
    await controller.choosePatient('appointment-photo#1', 1);
    expect(doc.draft!.items.first.fields['patientId'], 1);
    final edited = _row(project: '补牙', date: '2027-01-02', teeth: '7');
    expect(
      await controller.saveAppointmentRow('photo#1', edited, patientId: 1),
      isNull,
    );
    expect(doc.draft!.items.last.fields['item'], '补牙');
    expect(doc.draft!.items.last.fields['date'], '2027-01-02');
    final details = await controller.appointmentPatientDetails(1);
    expect(details['name'], _candidate.name);
    expect('${details['dentalCondition']}', contains('2025/11/6'));
    expect(
      await controller.saveAppointmentRow('photo#1', edited, patientId: 999),
      isNotNull,
    );
    store.fail = true;
    expect(
      await controller.saveAppointmentRow(
        'photo#1',
        _row(project: '不保存'),
        patientId: 1,
      ),
      isNotNull,
    );
    expect(doc.rows.single.appointmentItem, '补牙');
    expect(doc.appointmentEdits['photo#1']?.appointmentItem, '补牙');
    expect(jsonEncode(await session.cache.query('patients')), before);
    expect(await session.cache.query('appointments'), isEmpty);
  });
  test('控制器逐条录入完成回执后锁定预约；重试入口及编辑不能改写患者或重复新增', () async {
    final session = await _session();
    final store = _Store();
    final doc = _document([_row()]);
    final controller = _controller(session, store, doc);
    final before = jsonEncode(await session.cache.query('patients'));
    var refreshed = 0;
    await controller.submitRecord(
      'appointment-photo#1',
      refresh: () async {
        refreshed++;
      },
    );
    expect(await session.cache.query('appointments'), hasLength(1));
    expect(doc.submittedRecords, hasLength(1));
    expect(doc.entryCompleted, isTrue);
    expect(controller.lastSubmitOutcome?.failed, isEmpty);
    expect(refreshed, 1);
    await controller.confirm(refresh: () async {});
    expect(
      await controller.saveAppointmentRow(
        'photo#1',
        _row(project: '不能修改'),
        patientId: 1,
      ),
      isNotNull,
    );
    expect(await session.cache.query('appointments'), hasLength(1));
    expect(jsonEncode(await session.cache.query('patients')), before);
  });
  test('识别姓名与关联患者不同，实际新增预约按关联患者ID写入，患者姓名和旧史不变', () async {
    final session = await _session();
    final document = _document([_row(name: '纸面识别错误姓名', number: '999')]);
    final controller = _controller(session, _Store(), document);
    final before = await session.cache.query('patients');
    await controller.choosePatient('appointment-photo#1', 1);
    expect(document.rows.single.name, '纸面识别错误姓名');
    expect(document.draft!.items.first.fields['name'], _candidate.name);
    expect(document.draft!.items.last.fields['patientId'], 1);
    await _submit(session, document.draft!);
    final stored = (await session.cache.query('appointments')).single;
    expect(stored['patient_id'], 1);
    expect(stored.containsKey('patient_name'), isFalse);
    expect(await session.cache.query('patients'), before);
  });
  test('已发起但待核实的预约禁止编辑、换绑和跳过，模型修订也保留原操作与内容', () async {
    final session = await _session();
    final store = _Store();
    final doc = _document([_row(project: '原预约项目')]);
    final client = _Client();
    final controller = _controller(session, store, doc, client: client);
    final appointment = doc.draft!.items.last;
    appointment.operationId = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
    final originalRows = doc.rows;
    expect(
      await controller.saveAppointmentRow(
        'photo#1',
        _row(project: '不能修改'),
        patientId: 1,
      ),
      isNotNull,
    );
    await controller.choosePatient('appointment-photo#1', 1);
    await controller.toggleAppointmentSkip('appointment-photo#1');
    expect(doc.rows, originalRows);
    expect(doc.draft!.items.last.skipped, isFalse);
    controller.config = const AiProviderConfig(
      baseUrl: 'https://example.invalid',
      modelId: 'test',
      hint: null,
      statusLabel: 'test',
      apiKey: 'isolated-fake-key',
    );
    await session.cache.update('patients', {'name': '手动改名后的患者'});
    await controller.send('核对预约', refresh: () async {});
    expect(doc.rows.single.appointmentItem, '原预约项目');
    expect(doc.draft!.items.last.fields['item'], '原预约项目');
    expect(doc.draft!.items.last.operationId, appointment.operationId);
    expect(doc.draft!.items.first.fields['patientId'], 1);
  });
  test('预约关联和跳过可恢复，本地保存失败不留下半套选择', () async {
    final session = await _session();
    final store = _Store();
    final doc = _document([_row()]);
    final controller = _controller(session, store, doc);
    await controller.toggleAppointmentSkip('appointment-photo#1');
    expect(doc.draft!.items.every((item) => item.skipped), isTrue);
    await controller.toggleAppointmentSkip('appointment-photo#1');
    expect(doc.draft!.items.every((item) => !item.skipped), isTrue);
    store.fail = true;
    await controller.toggleAppointmentSkip('appointment-photo#1');
    expect(doc.draft!.items.every((item) => !item.skipped), isTrue);
    final original = {...doc.selectedPatients};
    await controller.choosePatient('appointment-photo#1', 1);
    expect(doc.selectedPatients, original);
    expect(controller.banner, contains('失败'));
  });
  test('预约与患者共用详细划线规则，牙位二次识别同样排除划掉牙号', () {
    expect(paperInstructions, contains(paperStrikeInstructions));
    expect(appointmentBookInstructions, contains(paperStrikeInstructions));
    expect(appointmentBookInstructions, contains('保留同格未划掉的项目或牙号'));
    expect(appointmentBookInstructions, contains('整格全部划掉且没有补写'));
    expect(toothCellPassInstructions, contains('被划掉的牙号不能抄回象限'));
    final schema = entryBookSchema(appointment: true);
    final fields =
        (((schema['properties'] as Map)['rows'] as Map)['items']
                as Map)['properties']
            as Map;
    expect(
      fields.keys,
      containsAll([
        'voided',
        'strikeUncertain',
        'strikeNote',
        'uncertainFields',
      ]),
    );
  });
  test('预约整行作废跳过，单项明确改写保留新值，必填字段被全部划掉留待编辑', () {
    final recognized = parseRecognition({
      'rows': [
        {...paperRowJson(_row(index: 1)), 'voided': true},
        {
          ...paperRowJson(_row(index: 2, project: '根管治疗', teeth: '7')),
          'rawText': '旧项目和牙号被划掉，已改写',
          'voided': false,
        },
        {
          ...paperRowJson(_row(index: 3)),
          'appointmentItem': null,
          'rawText': '预约项目全部划掉无补写',
          'voided': false,
        },
      ],
    }, appointmentBook: true);
    final scoped = applyVisitScope(
      rows: recognized.rows,
      scope: VisitScope(anchorDate: DateTime(2026, 10, 31), allDates: true),
      appointmentBook: true,
    );
    expect(scoped.voided.single.rowIndex, 1);
    final draft = _draft(scoped.included);
    expect(
      draft.items.where((item) => item.kind == 'appointment'),
      hasLength(2),
    );
    final corrected = draft.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    expect(corrected.fields['item'], '根管治疗');
    expect(corrected.fields['tooth'], containsPair('bottomLeft', '7'));
    final erased = draft.items.last;
    expect(pendingChecks(erased), contains('appointmentItem'));
    final partial = planSubmit(
      draft,
      shownVersion: draft.version,
      displayed: true,
      partial: true,
    );
    expect(
      partial.ready.where((item) => item.kind == 'appointment').single,
      same(corrected),
    );
  });
  test('预约整行划掉不写入，疑似划线必须保留或忽略后才可录入，历史患者不变', () async {
    final session = await _session();
    final store = _Store();
    final client = _Client(
      rows: [
        {...paperRowJson(_row(index: 1)), 'voided': true},
        paperRowJson(_row(index: 2, project: '补牙', teeth: '7')),
        {
          ...paperRowJson(_row(index: 3, project: '拔牙', date: '2026-11-16')),
          'strikeUncertain': true,
          'strikeNote': '项目格划线拿不准',
        },
      ],
    );
    final controller = _controller(
      session,
      store,
      _document([]),
      client: client,
    );
    final before = jsonEncode(await session.cache.query('patients'));
    await controller.createSession(AiSessionMode.patient, {
      AiScope.appointment,
    });
    final current = controller.document!;
    current.images = [
      const AiSessionImage(
        id: 'photo',
        sha256: 'fake',
        mimeType: 'image/png',
        relativePath: 'unused',
      ),
    ];
    controller.config = const AiProviderConfig(
      baseUrl: 'https://example.invalid',
      modelId: 'test',
      hint: null,
      statusLabel: 'test',
      apiKey: 'isolated-fake-key',
    );
    await controller.send('录入整页', refresh: () async {});
    expect(
      current.draft!.items
          .where((item) => item.kind == 'patient')
          .map((item) => item.fields['selectionKey']),
      ['photo#2', 'photo#3'],
    );
    expect(current.messages.last.text, contains('已忽略划掉的第1行'));
    await controller.submitRecord('appointment-photo#3', refresh: () async {});
    expect(await session.cache.query('appointments'), isEmpty);
    await controller.chooseStrike('photo#3', keep: true);
    expect(current.strikeChoices['photo#3'], 'keep');
    final kept = current.draft!.items.firstWhere(
      (item) => item.groupKey == 'appointment-photo#3',
    );
    expect(pendingChecks(kept), isEmpty);
    expect(kept.action, DraftAction.exists);
    await controller.chooseStrike('photo#3', keep: false);
    expect(
      current.draft!.items.any(
        (item) => item.groupKey == 'appointment-photo#3',
      ),
      isFalse,
    );
    final pendingTooth = current.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    expect(pendingChecks(pendingTooth), contains('appointmentTeeth'));
    expect(
      await controller.saveAppointmentRow(
        'photo#2',
        _row(index: 2, project: '补牙', teeth: '7'),
        patientId: 1,
      ),
      isNull,
    );
    await controller.submitRecord('appointment-photo#2', refresh: () async {});
    expect(
      (await session.cache.query('appointments')).single['treatment_type'],
      contains('补牙'),
    );
    expect(jsonEncode(await session.cache.query('patients')), before);
    final restored = parseAiSession(store.saved!);
    expect(restored?.rows.first.voided, isTrue);
    expect(restored?.strikeChoices['photo#3'], 'ignore');
  });
  test('预约已发起保存时不能通过划线忽略入口改变原任务', () async {
    final session = await _session();
    for (final uncertain in [true, false]) {
      final doc = _document([_row().copyWith(strikeUncertain: uncertain)]);
      final controller = _controller(session, _Store(), doc);
      doc.draft!.items.last.operationId = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
      await controller.chooseStrike('photo#1', keep: false);
      expect(doc.strikeChoices, isEmpty);
      expect(doc.draft!.items, hasLength(2));
      expect(controller.banner, contains('已发起保存'));
    }
  });
  test('预约划线不确定显示原图行号和保留／忽略待办，不能误标为牙位不确定或直接提交', () {
    final row = _row().copyWith(
      strikeUncertain: true,
      strikeNote: '预约项目格有划线，拿不准是否整行作废',
    );
    final draft = _draft([row]);
    final head = draft.items.first;
    expect(pendingChecks(head), contains('strikeRow:photo#1'));
    expect(checkMessage(head, 'strikeRow:photo#1'), contains('预约项目格有划线'));
    expect(
      pendingChecks(draft.items.last),
      isNot(contains('appointmentTeeth')),
    );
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
  test('预约可按用户明确指定的日期筛选，缺失日期不继承上一行', () {
    final rows = [
      _row(index: 1, date: '2026-10-31').copyWith(visitDate: '2020-01-01'),
      const PaperRow(
        imageId: 'photo',
        rowIndex: 2,
        recordNumber: '42',
        name: '缺失日期患者',
        appointmentItem: '复诊',
        visitDate: '2026-10-31',
      ),
      _row(index: 3, date: '2026-11-15').copyWith(visitDate: '2026-10-31'),
    ];
    final today = VisitScope(anchorDate: DateTime(2026, 10, 31));
    final scoped = applyVisitScope(
      rows: rows,
      scope: today,
      appointmentBook: true,
    );
    expect(scoped.included.map((row) => row.rowIndex), [1]);
    expect(scoped.missingDate.single.rowIndex, 2);
    expect(scoped.missingDate.single.appointmentDate, isNull);
    expect(scoped.outOfScope, 1);
    final entire = applyVisitScope(
      rows: rows,
      scope: VisitScope(anchorDate: today.anchorDate, allDates: true),
      appointmentBook: true,
    );
    expect(entire.included.map((row) => row.rowIndex), [1, 3]);
    final ranged = applyVisitScope(
      rows: rows,
      scope: VisitScope(
        anchorDate: today.anchorDate,
        explicitStart: DateTime(2026, 11, 1),
        explicitEnd: DateTime(2026, 11, 20),
      ),
      appointmentBook: true,
    );
    expect(ranged.included.map((row) => row.rowIndex), [3]);
    final from = applyVisitScope(
      rows: rows,
      scope: today,
      startName: '缺失日期患者',
      appointmentBook: true,
    );
    expect(from.included, isEmpty);
    expect(from.missingDate.single.rowIndex, 2);
  });
  test('整页识别保留未来预约，疑似重复留待确认，只提交剩余新预约不改历史', () async {
    final session = await _session();
    await _submit(session, _draft([_row()]));
    final oldAppointments = await session.cache.query('appointments');
    final before = jsonEncode(await session.cache.query('patients'));
    final client = _Client(
      rows: [
        paperRowJson(_row(index: 1)),
        paperRowJson(_row(index: 2, date: '2026-12-20', project: '补牙')),
      ],
    );
    final controller = _controller(
      session,
      _Store(),
      _document([]),
      client: client,
    );
    await controller.createSession(AiSessionMode.patient, {
      AiScope.appointment,
    });
    final current = controller.document!;
    current.images = [
      const AiSessionImage(
        id: 'photo',
        sha256: 'fake',
        mimeType: 'image/png',
        relativePath: 'unused',
      ),
    ];
    controller.config = const AiProviderConfig(
      baseUrl: 'https://example.invalid',
      modelId: 'test',
      hint: null,
      statusLabel: 'test',
      apiKey: 'isolated-fake-key',
    );
    await controller.send('请识别这些图片', refresh: () async {});
    expect(
      current.draft!.items.where((item) => item.kind == 'appointment'),
      hasLength(2),
    );
    final unreviewed = current.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    expect(pendingChecks(unreviewed), contains('appointmentTeeth'));
    // 单象限照片沿用原安全校验，用户核对牙位后再进行完整判重与录入。
    expect(
      await controller.saveAppointmentRow(
        'photo#1',
        _row(index: 1),
        patientId: 1,
      ),
      isNull,
    );
    expect(
      await controller.saveAppointmentRow(
        'photo#2',
        _row(index: 2, date: '2026-12-20', project: '补牙'),
        patientId: 1,
      ),
      isNull,
    );
    final duplicate = current.draft!.items.firstWhere(
      (item) =>
          item.kind == 'appointment' && item.groupKey == 'appointment-photo#1',
    );
    expect(hasUnconfirmedDuplicate(duplicate), isTrue);
    expect(await session.cache.query('appointments'), oldAppointments);
    await controller.confirm(refresh: () async {}, partial: true);
    final stored = await session.cache.query('appointments', orderBy: 'id');
    expect(stored, hasLength(2));
    expect(stored.first, oldAppointments.single);
    expect('${stored.last['appointment_date']}', startsWith('2026-12-20'));
    expect(
      current.draft!.items
          .firstWhere((item) => item.groupKey == 'appointment-photo#1')
          .skipped,
      isFalse,
    );
    expect(hasUnconfirmedDuplicate(duplicate), isTrue);
    expect(jsonEncode(await session.cache.query('patients')), before);
    await controller.chooseDuplicate(duplicate.label, keep: false);
    expect(
      current.draft!.items
          .where((item) => item.groupKey == 'appointment-photo#1')
          .every((item) => item.skipped),
      isTrue,
    );
    expect(await session.cache.query('appointments'), hasLength(2));
  });
  test('预约默认识别整页所有日期，明确指定日期才筛选，普通修订保持范围', () async {
    final session = await _session();
    final rows = [
      _row(index: 1, date: '2026-10-30'),
      _row(index: 2, date: '2026-10-31'),
      _row(index: 3, date: '2026-11-15'),
    ];
    final client = _Client(rows: [for (final row in rows) paperRowJson(row)]);
    final controller = _controller(
      session,
      _Store(),
      _document([]),
      client: client,
    );
    await controller.createSession(AiSessionMode.patient, {
      AiScope.appointment,
    });
    final current = controller.document!;
    expect(current.allDates, isTrue);
    expect(current.messages.single.text, contains('默认识别整页'));
    current.images = [
      const AiSessionImage(
        id: 'photo',
        sha256: 'fake',
        mimeType: 'image/png',
        relativePath: 'unused',
      ),
    ];
    controller.config = const AiProviderConfig(
      baseUrl: 'https://example.invalid',
      modelId: 'test',
      hint: null,
      statusLabel: 'test',
      apiKey: 'isolated-fake-key',
    );
    Future<void> recognize(
      String text,
      List<String> dates,
      String label,
    ) async {
      await controller.send(text, refresh: () async {});
      expect(current.draft, isNotNull, reason: current.messages.last.text);
      expect(
        current.draft!.items
            .where((item) => item.kind == 'appointment')
            .map((item) => item.fields['date']),
        dates,
      );
      expect(current.draft!.rangeLabel, label);
    }

    await recognize('请识别这些图片', [
      '2026-10-30',
      '2026-10-31',
      '2026-11-15',
    ], '全部日期');
    expect(current.messages.last.text, isNot(contains('非今天记录')));
    await recognize('录入整页', ['2026-10-30', '2026-10-31', '2026-11-15'], '全部日期');
    expect(current.allDates, isTrue);
    await recognize('只录入2026-11-15', ['2026-11-15'], '2026-11-15');
    expect(current.allDates, isFalse);
    await recognize('核对项目文字', ['2026-11-15'], '2026-11-15');
    await recognize('只录入今天', ['2026-10-31'], '2026-10-31');
    await recognize('从第二行往下录入', ['2026-10-31', '2026-11-15'], '全部日期');
    expect(current.startRowIndex, 2);
    await recognize('核对项目文字', ['2026-10-31', '2026-11-15'], '全部日期');
    await recognize('从第三行的预约测试患者往下录入', ['2026-11-15'], '全部日期');
    expect(current.startName, '预约测试患者');
    expect(current.startRowIndex, 3);
    await controller.send('从第二行的错误姓名往下录入', refresh: () async {});
    expect(current.draft, isNull);
    expect(current.messages.last.text, contains('未同时匹配'));
    final before = jsonEncode(await session.cache.query('patients'));
    final chosen = current.rows.firstWhere((row) => row.rowIndex == 2);
    expect(entryStartReview(current), isNotNull);
    await controller.chooseStart(chosen);
    expect(entryStartReview(current), isNull);
    expect(current.draft, isNotNull);
    expect(current.startImageId, 'photo');
    expect(current.startConfirmedSignature, entryStartSignature(chosen));
    expect(
      current.draft!.items
          .where((item) => item.kind == 'appointment')
          .map((item) => item.fields['date']),
      ['2026-10-31', '2026-11-15'],
    );
    expect(jsonEncode(await session.cache.query('patients')), before);
    expect(await session.cache.query('appointments'), isEmpty);
    await controller.chooseStart(chosen.copyWith(name: '过期候选'));
    expect(controller.banner, contains('识别内容已变化'));
    await controller.send('从不存在往下录入', refresh: () async {});
    expect(current.draft, isNull);
    expect(current.messages.last.text, contains('未找到起始患者'));
    await recognize('录入整页', ['2026-10-30', '2026-10-31', '2026-11-15'], '全部日期');
    expect(current.startName, isNull);
    expect(current.startRowIndex, isNull);
    expect(await session.cache.query('appointments'), isEmpty);
  });
  test('患者财务起点确认保存失败可重试，未确认不能提交旧草稿', () async {
    final session = await _session();
    final doc = _document([_row(index: 1), _row(index: 2)]);
    doc.scopes
      ..clear()
      ..addAll({AiScope.patient, AiScope.finance});
    doc.startName = '错误姓名';
    doc.startRowIndex = 1;
    final store = _Store();
    final controller = _controller(session, store, doc);
    final before = jsonEncode(await session.cache.query('patients'));
    await controller.confirm(refresh: () async {});
    expect(controller.banner, contains('请先对照原图'));
    store.fail = true;
    await controller.chooseStart(doc.rows.first);
    expect(doc.draft, isNull);
    expect(doc.startName, '错误姓名');
    expect(doc.startConfirmedSignature, isNull);
    expect(controller.busy, isFalse);
    expect(controller.banner, contains('起点确认未完成'));
    store.fail = false;
    await controller.chooseStart(doc.rows.first);
    expect(doc.draft, isNotNull);
    expect(doc.startConfirmedSignature, isNotNull);
    expect(controller.banner, isNull);
    expect(jsonEncode(await session.cache.query('patients')), before);
    expect(await session.cache.query('appointments'), isEmpty);
    expect(await session.cache.query('financial_records'), isEmpty);
  });
  test('新建会话拒绝混选，预约默认整页；控制器修订保留人工编辑', () async {
    final session = await _session();
    final store = _Store();
    final client = _Client();
    final doc = _document([_row()]);
    final controller = _controller(session, store, doc, client: client);
    await controller.createSession(
      AiSessionMode.patient,
      AiScope.values.toSet(),
    );
    expect(controller.document, same(doc));
    expect(controller.banner, contains('单独选择'));
    await controller.createSession(AiSessionMode.patient, {
      AiScope.appointment,
    });
    final current = controller.document!;
    expect(current.allDates, isTrue);
    expect(current.messages.single.text, contains('默认识别整页'));
    // 以已有识别行触发文本修订，使用隔离模型客户端。
    current.rows = [_row()];
    current.draft = _draft(current.rows);
    controller.config = const AiProviderConfig(
      baseUrl: 'https://example.invalid',
      modelId: 'test',
      hint: null,
      statusLabel: 'test',
      apiKey: 'isolated-fake-key',
      reasoningEffort: 'high',
    );
    await controller.saveAppointmentRow(
      'photo#1',
      _row(project: '人工确认项目'),
      patientId: 1,
    );
    await controller.send('核对预约', refresh: () async {});
    expect(client.bodies, isNotEmpty);
    expect(client.efforts, everyElement('high'));
    expect(
      ((client.bodies.first['input'] as List).first as Map)['content'],
      appointmentBookInstructions,
    );
    expect(controller.document!.rows.single.appointmentItem, '人工确认项目');
    expect(controller.document!.messages.last.text, contains('已整理'));
    expect(controller.document!.messages.last.text, isNot(contains('格式不对')));
    expect(
      controller.document!.draft!.items.every(
        (i) => i.kind == 'patient' || i.kind == 'appointment',
      ),
      isTrue,
    );
  });
  test('预约可独立确认和调整牙位，保留其它待确认字段、关联及患者旧史', () async {
    final session = await _session();
    final row = _row().copyWith(
      tooth: const ToothCross(
        bottomLeft: '6',
        uncertain: true,
        checkReason: '请核对象限',
      ),
      uncertainFields: ['tooth', 'appointmentItem', 'appointmentDate'],
      strikeUncertain: true,
      strikeNote: '项目格划线待核对',
    );
    final document = _document([row, _row(index: 2, teeth: '5')]);
    final store = _Store();
    final controller = _controller(session, store, document);
    final before = await session.cache.query('patients');
    final appointment = document.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    expect(controller.toothRowsOf(appointment), hasLength(1));
    expect(await controller.confirmTooth(appointment), isTrue);
    var next = document.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    expect(next.fields['appointmentToothUncertain'], isFalse);
    expect(next.fields['appointmentToothReviewed'], isTrue);
    expect(next.fields['appointmentItemUncertain'], isTrue);
    expect(next.fields['dateNeedsConfirm'], isTrue);
    expect(next.fields['patientId'], 1);
    expect(document.rows.first.strikeUncertain, isTrue);
    expect(document.appointmentEdits['photo#1']?.tooth?.bottomLeft, '6');
    final reopened = parseAiSession(store.saved!);
    expect(
      reopened?.draft?.items
          .firstWhere((item) => item.kind == 'appointment')
          .fields['appointmentToothReviewed'],
      isTrue,
    );
    expect(
      await controller.saveAppointmentRow(
        'photo#1',
        document.rows.first,
        patientId: 1,
      ),
      isNull,
    );
    next = document.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    expect(next.fields['appointmentToothReviewed'], isTrue);
    expect(
      await controller.saveToothEdits(next, {
        'photo#1': {'bottomLeft': '7'},
        'photo#2': {'bottomLeft': '8'},
      }),
      isTrue,
    );
    expect(document.rows.first.tooth?.bottomLeft, '7');
    expect(document.rows.last.tooth?.bottomLeft, '5');
    expect(document.patientEdits, isEmpty);
    expect(await session.cache.query('patients'), before);
    expect(await session.cache.query('appointments'), isEmpty);
    next = document.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    store.fail = true;
    expect(
      await controller.saveToothEdits(next, {
        'photo#1': {'bottomLeft': '8'},
      }),
      isFalse,
    );
    expect(document.rows.first.tooth?.bottomLeft, '7');
    expect(document.appointmentEdits['photo#1']?.tooth?.bottomLeft, '7');
    store.fail = false;
    next = document.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    next.operationId = 'cccccccccccccccccccccccccccccccc';
    expect(await controller.confirmTooth(next), isFalse);
    expect(
      await controller.saveToothEdits(next, {
        'photo#1': {'bottomLeft': '8'},
      }),
      isFalse,
    );
    expect(document.rows.first.tooth?.bottomLeft, '7');
  });
  test('实际拍照识别接入独立 schema，就诊本忽略预约、预约本保留未来预约并自动关联', () async {
    final session = await _session();
    for (final scopes in [
      {AiScope.patient, AiScope.finance},
      {AiScope.appointment},
    ]) {
      final store = _Store();
      final client = _Client();
      final controller = _controller(
        session,
        store,
        _document([]),
        client: client,
      );
      await controller.createSession(AiSessionMode.patient, scopes);
      final current = controller.document!;
      current.images = [
        const AiSessionImage(
          id: 'photo',
          sha256: 'fake',
          mimeType: 'image/png',
          relativePath: 'unused',
        ),
      ];
      controller.config = const AiProviderConfig(
        baseUrl: 'https://example.invalid',
        modelId: 'test',
        hint: null,
        statusLabel: 'test',
        apiKey: 'isolated-fake-key',
      );
      await controller.send('请识别这些图片，全部日期', refresh: () async {});
      expect(current.draft, isNotNull, reason: current.messages.last.text);
      expect(current.messages.last.text, isNot(contains('没有写入')));
      final appointmentBook = isAppointmentBook(scopes);
      expect(
        current.draft!.items.where((item) => item.kind == 'appointment').length,
        appointmentBook ? 1 : 0,
      );
      expect(
        current.rows.single.appointmentDate,
        appointmentBook ? '2026-11-15' : null,
      );
      if (appointmentBook) {
        expect(current.draft!.items.first.action, DraftAction.exists);
        expect(current.draft!.items.first.fields['patientId'], 1);
        expect(
          current.draft!.items.last.fields['tooth'],
          containsPair('bottomLeft', '6'),
        );
      }
      final format =
          ((client.bodies.first['text'] as Map)['format'] as Map)['schema']
              as Map;
      final fields =
          (((format['properties'] as Map)['rows'] as Map)['items']
                  as Map)['properties']
              as Map;
      expect(fields.containsKey('appointmentDate'), appointmentBook);
    }
  });
  testWidgets('预约完成后回执及原图可回看，历史重开保留关联对象和只读内容且不重复提交', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final store = _HistoryStore();
    late _HistoryController controller;
    late PatientSyncSession session;
    await tester.runAsync(() async {
      session = await _session();
      final doc = _document([_row(name: '纸面姓名待核对')]);
      doc.images = const [
        AiSessionImage(
          id: 'photo',
          sha256: 'test-photo',
          relativePath: 'photo.png',
          mimeType: 'image/png',
        ),
      ];
      doc.messages = [
        const AiChatLine('user', '请录入本页预约'),
        imagesMessage(doc.images),
        const AiChatLine('assistant', '预约已整理，请核对'),
      ];
      controller =
          _HistoryController(store)
            ..boundSession = session
            ..actor = _actor
            ..document = doc
            ..showSetup = false;
      addTearDown(controller.dispose);
      await controller.submitRecord(
        'appointment-photo#1',
        refresh: () async {},
      );
      expect(doc.entryCompleted, isTrue);
      expect(parseAiSession(store.saved!)!.submittedRecords, hasLength(1));
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('请录入本页预约'), findsNWidgets(2));
    await tester.scrollUntilVisible(
      find.text('预约日期：2026-11-15').hitTestable(),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('识别姓名：纸面姓名待核对'), findsOneWidget);
    expect(find.textContaining('以关联患者为准'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('appointment-action-edit-appointment-photo#1')),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      find.text('录入回执').hitTestable(),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('新增预约 2026-11-15'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('查看录入结果').hitTestable(),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('查看录入结果'));
    await tester.pumpAndSettle();
    expect(find.text('已保存预约'), findsOneWidget);
    expect(find.text('已处理患者'), findsNothing);
    expect(find.text('新增收费明细'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('返回本次对话').hitTestable(),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('返回本次对话'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('请录入本页预约').last.hitTestable(),
      -180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('请录入本页预约'), findsNWidgets(2));
    await tester.tap(find.byTooltip('历史会话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('预约录入 · 1 条预约'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('请录入本页预约'));
      await controller.resuming;
    });
    await tester.pumpAndSettle();
    expect(find.text('请录入本页预约'), findsNWidgets(2));
    expect(find.text('最终确认内容（只读）'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('对照原图').hitTestable(),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('对照原图'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('向右旋转 90°'), findsOneWidget);
    Navigator.of(tester.element(find.byTooltip('向右旋转 90°'))).pop();
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await controller.confirm(refresh: () async {});
      expect(await session.cache.query('appointments'), hasLength(1));
    });
    expect(tester.takeException(), isNull);
  });
  testWidgets('预约部分录入在已处理卡片展示回执并保留未录入行', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final controller = _UiController();
    addTearDown(controller.dispose);
    final doc = _document([_row(), _row(index: 2, project: '尚未录入项目')]);
    controller.document = doc;
    final head = doc.draft!.items.first;
    final lines = ['${head.label}：已关联。病历号 42', '预约 1：本地已保存／待同步。预约编号 -1'];
    doc.results = lines;
    final key = recordKeyOf(head);
    doc.submittedRecords = {
      key: SubmittedRecord(
        key: key,
        name: _candidate.name,
        refs: ['photo#1'],
        lines: lines,
        at: DateTime(2026, 11, 1),
        appointments: 1,
      ),
    };
    lockSubmittedRecords(doc.draft!, doc.submittedRecords);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('已跳过或已录入 · 1 条').hitTestable(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('已跳过或已录入 · 1 条'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('录入回执').hitTestable(),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('已保存在本机，待回传主库'), findsOneWidget);
    expect(find.textContaining('新增预约 2026-11-15'), findsOneWidget);
    expect(doc.entryCompleted, isFalse);
    expect(doc.draft!.items.last.skipped, isFalse);
    expect(tester.takeException(), isNull);
  });
  for (final state in ['本地已保存／待同步', '结果待核实', '写入失败']) {
    testWidgets('预约结果如实显示$state，不当成主库已确认', (tester) async {
      SharedPreferences.setMockInitialValues({});
      AnimatedAssistantAvatar.debugDisableIdle = true;
      final controller = _UiController();
      addTearDown(controller.dispose);
      final doc = controller.document!;
      final appointment = doc.draft!.items.last;
      if (state == '结果待核实') appointment.operationId = 'appointment-pending';
      doc.results = [
        '${doc.draft!.items.first.label}：已关联。病历号 42',
        '${appointment.label}：$state。${state == '写入失败' ? '预约保存失败，请重试' : '预约编号 1'}',
      ];
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => UserProvider(),
          child: MaterialApp(home: AssistantScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看录入结果'));
      await tester.pumpAndSettle();
      expect(find.text('已保存预约'), findsOneWidget);
      expect(find.text('本次录入已完成'), findsNothing);
      final title =
          state == '本地已保存／待同步'
              ? '本次已保存，待同步'
              : state == '结果待核实'
              ? '有录入结果待核实'
              : '本次录入尚未全部完成';
      expect(find.text(title), findsOneWidget);
      final receipt =
          state == '本地已保存／待同步'
              ? '已保存在本机，待回传主库'
              : state == '结果待核实'
              ? '结果待核实'
              : '写入失败：预约保存失败，请重试';
      final receiptFinder =
          state == '结果待核实' ? find.text(receipt) : find.textContaining(receipt);
      await tester.scrollUntilVisible(
        receiptFinder.hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(receiptFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('疑似重复单独列出，剩余预约清单不混入未确认的重复卡片', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final controller = _UiController();
    addTearDown(controller.dispose);
    controller.document = _document([
      _row(index: 1, project: '重复项目'),
      _row(index: 2, project: '新项目'),
    ]);
    final duplicate = controller.document!.draft!.items.firstWhere(
      (item) => item.kind == 'appointment',
    );
    duplicate.fields['duplicateMatches'] = ['已有预约：2026-11-15，重复项目'];
    duplicate.fields['duplicateSignature'] = 'test-duplicate';
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('疑似重复预约 · 1 条'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('预约本清单'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('待核对 1 条，疑似重复 1 条'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('预约项目：新项目'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('预约项目：重复项目'), findsNothing);
    expect(find.text('预约项目：新项目'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final appointment in [false, true]) {
    testWidgets('${appointment ? '预约' : '患者财务'}真实助手入口显示候选确认而非旧草稿', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      AnimatedAssistantAvatar.debugDisableIdle = true;
      final controller = _UiController();
      addTearDown(controller.dispose);
      final doc = controller.document!;
      doc.scopes
        ..clear()
        ..addAll(
          appointment
              ? {AiScope.appointment}
              : {AiScope.patient, AiScope.finance},
        );
      doc.startName = '识别偏差姓名';
      doc.startRowIndex = 1;
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => UserProvider(),
          child: MaterialApp(home: AssistantScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('确认录入起点'), findsOneWidget);
      expect(find.text('确认从选中行往下'), findsOneWidget);
      expect(find.text('录入预约'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('预约划线卡显示原因和保留／忽略按钮，并阻止直接录入', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final controller = _StrikeUiController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('项目格有划线'), findsWidgets);
    final submit = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '录入预约'),
    );
    expect(submit.onPressed, isNull);
    await tester.ensureVisible(find.text('保留'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保留'));
    await tester.pumpAndSettle();
    expect(controller.choice, 'photo#1/true');
    await tester.ensureVisible(find.text('忽略'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('忽略'));
    await tester.pumpAndSettle();
    expect(controller.choice, 'photo#1/false');
    expect(tester.takeException(), isNull);
  });
  testWidgets('预约清单窄屏显示来源与五项信息，能打开患者基本资料和历史牙位，再打开独立编辑页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _UiController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('预约本清单'), findsOneWidget);
    expect(find.text('预约日期：2026-11-15'), findsOneWidget);
    expect(find.text('预约项目：根管治疗'), findsOneWidget);
    expect(find.text('第1行'), findsOneWidget);
    expect(find.text('已关联患者 · 点击更换'), findsOneWidget);
    expect(find.text('识别姓名：预约测试患者'), findsOneWidget);
    expect(find.text('识别病历号：42'), findsOneWidget);
    expect(find.byType(CompactToothCross), findsWidgets);
    expect(find.text('对照原图'), findsOneWidget);
    await tester.ensureVisible(find.text('查看患者／历史牙位'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看患者／历史牙位'));
    await tester.pumpAndSettle();
    expect(find.text('历史牙位／治疗（只读）'), findsOneWidget);
    expect(find.text('电话：13800000000'), findsOneWidget);
    Navigator.of(tester.element(find.text('电话：13800000000'))).pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('编辑预约'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑预约'));
    await tester.pumpAndSettle();
    expect(find.byType(AppointmentBookEditor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('预约编辑完整五字段并要求已关联患者，保存可回传修改后的预约', (tester) async {
    PaperRow? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppointmentBookEditor(
            row: _row(),
            patientId: 1,
            patientName: _candidate.name,
            onSearch: (_) async => [],
            onSave: (row, id) async {
              saved = row;
              expect(id, 1);
              return '留在测试页';
            },
          ),
        ),
      ),
    );
    expect(find.text('病历号'), findsOneWidget);
    expect(find.text('姓名'), findsOneWidget);
    expect(find.text('预约日期（年-月-日）'), findsOneWidget);
    expect(find.text('预约项目'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '预约项目'), '复诊');
    await tester.ensureVisible(find.text('保存预约草稿'));
    await tester.tap(find.text('保存预约草稿'));
    await tester.pumpAndSettle();
    expect(saved?.appointmentItem, '复诊');
    expect(saved?.tooth?.bottomLeft, '6');
  });
  testWidgets('清晰预约牙位也有确认入口，底部动作同尺寸且不继承绿色按钮背景，电话按号码显示', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller =
        _UiController()..patientPhone = '["13800000000","13900000000"]';
    addTearDown(controller.dispose);
    (controller.document!.draft!.items.first.fields['db'] as Map)['phone'] =
        controller.patientPhone;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(
          theme: ThemeData(
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(backgroundColor: Colors.teal),
            ),
          ),
          home: AssistantScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('电话 13800000000、13900000000'), findsOneWidget);
    expect(find.textContaining('["13800000000"'), findsNothing);
    expect(
      find.byKey(const ValueKey('tooth-confirm-appointment-1')),
      findsOneWidget,
    );
    final actions = [
      for (final kind in ['edit', 'skip', 'submit'])
        find.byKey(ValueKey('appointment-action-$kind-appointment-photo#1')),
    ];
    await tester.ensureVisible(actions.last);
    await tester.pumpAndSettle();
    final sizes = [for (final action in actions) tester.getSize(action)];
    expect(sizes[0], sizes[1]);
    expect(sizes[1], sizes[2]);
    expect(
      tester
          .widget<TextButton>(actions.first)
          .style
          ?.backgroundColor
          ?.resolve({}),
      Colors.transparent,
    );
    await tester.ensureVisible(find.text('查看患者／历史牙位'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看患者／历史牙位'));
    await tester.pumpAndSettle();
    expect(find.text('电话：13800000000、13900000000'), findsOneWidget);
    expect(find.textContaining('["13800000000"'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('预约卡片提供独立牙位确认按钮并打开共用调整页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final controller = _ReviewUiController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('tooth-confirm-appointment-1'));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(controller.confirmed, 'appointment-1');
    final appointment = controller.document!.draft!.items.last;
    expect(appointment.fields['appointmentToothUncertain'], isTrue);
    expect(appointment.fields['appointmentItemUncertain'], isTrue);
    final adjust = find.byKey(const ValueKey('tooth-adjust-appointment-1'));
    await tester.ensureVisible(adjust);
    await tester.pumpAndSettle();
    await tester.tap(adjust);
    await tester.pumpAndSettle();
    expect(find.text('调整牙位'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tooth-adjust-close')));
    await tester.pumpAndSettle();
    expect(controller.document!.rows.single.tooth?.bottomLeft, '6');
    controller.document!.draft!.items.last.operationId =
        'cccccccccccccccccccccccccccccccc';
    controller.notifyListeners();
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(adjust, findsNothing);
    expect(find.text('已关联患者（只读）'), findsOneWidget);
  });
  test('牙位确认仅对当前内容生效，模型或其它内容变化分别处理', () {
    final row = _row();
    final reviewed = {'photo#1': appointmentToothReviewSignature(row)};
    EntryDraft build(PaperRow next) => buildAppointmentBookDraft(
      rows: [next],
      toothReviews: reviewed,
      matchOf:
          (_) => const PatientMatch(MatchKind.unique, [_candidate], '测试关联'),
    );
    expect(build(row).items.last.fields['appointmentToothReviewed'], isTrue);
    expect(
      build(_row(teeth: '7')).items.last.fields['appointmentToothReviewed'],
      isFalse,
    );
    expect(
      build(_row(project: '复诊')).items.last.fields['appointmentToothReviewed'],
      isTrue,
    );
    expect(
      build(
        row.copyWith(tooth: const ToothCross(bottomLeft: '6', uncertain: true)),
      ).items.last.fields['appointmentToothReviewed'],
      isFalse,
    );
  });
  test('预约空十字模板行过滤，保留真实内容及原物理行号，草稿再次防空', () {
    const blank = PaperRow(
      imageId: 'photo',
      rowIndex: 2,
      tooth: ToothCross(note: '预印十字模板'),
      rawText: '预印十字',
      uncertainFields: ['tooth'],
    );
    const line = PaperRow(
      imageId: 'photo',
      rowIndex: 3,
      tooth: ToothCross(topLeft: '+', bottomRight: '十'),
    );
    final actual = _row(index: 4);
    final result = parseRecognition({
      'rows': [
        paperRowJson(_row()),
        paperRowJson(blank),
        paperRowJson(line),
        paperRowJson(actual),
      ],
    }, appointmentBook: true);
    expect(result.rows.map((row) => row.rowIndex), [1, 4]);
    expect(_draft([blank, line]).items, isEmpty);
    expect(
      _draft(result.rows).items.where((item) => item.kind == 'appointment'),
      hasLength(2),
    );
    for (final row in [
      const PaperRow(
        imageId: 'photo',
        rowIndex: 5,
        tooth: ToothCross(topRight: '123'),
      ),
      const PaperRow(
        imageId: 'photo',
        rowIndex: 6,
        appointmentDate: '2026-11-05',
      ),
      const PaperRow(imageId: 'photo', rowIndex: 7, appointmentItem: '补牙'),
      const PaperRow(imageId: 'photo', rowIndex: 8, name: '待关联'),
      const PaperRow(
        imageId: 'photo',
        rowIndex: 9,
        tooth: ToothCross(note: '手写牙龈备注'),
      ),
    ]) {
      expect(_draft([row]).items, hasLength(2));
    }
    expect(appointmentBookInstructions, contains('预印的空牙位十字只是模板'));
  });
  testWidgets('预约点击确认无误立即显示已确认，不再保留重复确认按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final controller = _AcceptToothUiController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('tooth-confirm-appointment-1'));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(
      find.byKey(const ValueKey('tooth-reviewed-appointment-1')),
      findsOneWidget,
    );
    expect(find.textContaining('已确认本次预约牙位'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('tooth-adjust-appointment-1')),
      findsNothing,
    );
    expect(
      tester
          .widget<GestureDetector>(
            find.byKey(const ValueKey('tooth-check-cross-photo#1')),
          )
          .onTap,
      isNull,
    );
  });
  testWidgets('姓名不一致时明确显示实际录入的关联患者与ID，并保留更换入口', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AnimatedAssistantAvatar.debugDisableIdle = true;
    final controller = _UiController();
    addTearDown(controller.dispose);
    controller.document = _document([_row(name: '纸面错误姓名')]);
    controller.document!.selectedPatients = {'photo#1': 1};
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('识别姓名“纸面错误姓名”与关联患者“预约测试患者”不一致'), findsOneWidget);
    expect(find.textContaining('本次预约将按已关联患者“预约测试患者”'), findsOneWidget);
    expect(find.textContaining('病历号 42，患者 ID 1'), findsOneWidget);
    expect(find.textContaining('以关联患者为准'), findsOneWidget);
    expect(find.text('已关联患者 · 点击更换'), findsOneWidget);
    expect(controller.document!.draft!.items.last.fields['patientId'], 1);
  });
  testWidgets('预约编辑窄屏键盘下固定保存区，修改身份须重新关联，选人说明不含更新患者', (tester) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int? linked;
    PaperRow? saved;
    await tester.pumpWidget(
      MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                viewInsets: const EdgeInsets.only(bottom: 220),
                textScaler: const TextScaler.linear(2),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
        home: Scaffold(
          body: AppointmentBookEditor(
            row: _row(),
            patientId: 1,
            patientName: _candidate.name,
            onSearch:
                (_) async => [
                  Patient(
                    id: 2,
                    name: '另一位患者',
                    gender: '女',
                    age: 40,
                    phone: '13800000001',
                    medicalRecordNumber: 43,
                  ),
                ],
            onSave: (row, id) async {
              saved = row;
              linked = id;
              return '留在测试页';
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '姓名'), '另一位患者');
    await tester.pumpAndSettle();
    expect(find.text('保存预约草稿').hitTestable(), findsOneWidget);
    await tester.tap(find.text('保存预约草稿'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.textContaining('并选择关联患者'), findsOneWidget);
    await tester.ensureVisible(find.text('待关联患者 · 点击选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('待关联患者 · 点击选择'));
    await tester.pumpAndSettle();
    expect(find.byType(DraftPatientSearchSheet), findsOneWidget);
    expect(find.text('选择后仅关联本次新增预约，不修改患者基本资料和历史牙位。'), findsOneWidget);
    expect(find.textContaining('搜不到则保持新增'), findsNothing);
    await tester.tap(find.textContaining('另一位患者  女'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存预约草稿'));
    await tester.pumpAndSettle();
    expect(linked, 2);
    expect(saved?.name, '另一位患者');
    expect(saved?.recordNumber, '43');
    expect(saved?.appointmentDate, '2026-11-15');
    expect(tester.takeException(), isNull);
  });
}
