import 'dart:convert';
import 'dart:io';

import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/widgets/submit_receipt.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:dentist_app/features/users/services/password_service.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _actor = ClinicActor(userId: 1, role: 'admin', doctor: '王医生');

class _MemoryStore extends AiSessionStore {
  String snapshot = '';
  bool fail = false;
  @override
  Future<void> save(AiSessionDocument document) async {
    if (fail) throw StateError('测试保存失败');
    snapshot = jsonEncode(document.toJson());
  }

  @override
  Future<AiSessionDocument?> load(
    int accountUserId,
    String databaseUuid,
    String sessionId,
  ) async => parseAiSession(snapshot);
}

Future<(PatientSyncSession, Directory)> _open() async {
  final root = await Directory.systemTemp.createTemp('ai-purchase-');
  const uuid = 'abababababababababababababababab';
  const device = 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd';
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
  session.markOffline('ai-purchase-test');
  return (session, root);
}

Future<List<MaterialCandidate>> _catalog(PatientSyncSession session) async => [
  for (final row in await session.cache.query('materials'))
    MaterialCandidate(
      id: row['id'] as int,
      name: '${row['material_name']}',
      type: '${row['material_type']}',
      unit: '${row['unit']}',
    ),
];

AiSessionDocument _doc(EntryDraft draft) => AiSessionDocument(
  sessionId: 's-purchase',
  accountUserId: 1,
  databaseUuid: 'db',
  mode: AiSessionMode.purchase,
  scopes: const {},
  anchorDate: DateTime(2026, 10, 20),
)..draft = draft;

Future<(List<String>, List<SubmittedRecord>)> _run(
  PatientSyncSession session,
  AiSessionDocument doc, {
  String? crashBefore,
  void Function(String json)? saved,
}) async {
  final draft = doc.draft!;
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
    lookupPatients: (_) async => const [],
  );
  final lines = [for (final r in results) '${r.label}：${r.state}。${r.detail}'];
  return (
    lines,
    recordsFromResults(
      draft: draft,
      submittedItems: plan.ready,
      results: lines,
      at: DateTime(2026, 10, 20),
    ),
  );
}

Future<int> _count(PatientSyncSession s, String table) async =>
    (await s.cache.query(table)).length;

Future<(AiAssistantController, _MemoryStore, PatientSyncSession)>
_skipController() async {
  final (session, root) = await _open();
  final store = _MemoryStore();
  const rows = [
    PaperRow(
      imageId: 'skip',
      rowIndex: 1,
      materialName: '跳过专用材料',
      quantityText: '2',
      unit: '盒',
      unitPriceText: '10',
    ),
    PaperRow(
      imageId: 'skip',
      rowIndex: 2,
      materialName: '保留材料',
      quantityText: '3',
      unit: '盒',
      unitPriceText: '5',
    ),
    PaperRow(
      imageId: 'skip',
      rowIndex: 3,
      materialName: '保留材料',
      quantityText: '4',
      unit: '盒',
      unitPriceText: '5',
    ),
  ];
  const sheets = [
    PurchaseSheet(
      imageId: 'skip',
      purchaseDate: '2026-10-20',
      supplier: '测试供应商',
    ),
  ];
  final controller =
      AiAssistantController(store: store)
        ..actor = _actor
        ..boundSession = session
        ..document = AiSessionDocument(
          sessionId: 'skip-test',
          accountUserId: 1,
          databaseUuid: session.databaseUuid,
          mode: AiSessionMode.purchase,
          scopes: {},
          anchorDate: DateTime(2026, 10, 20),
          rows: rows,
          purchaseSheets: sheets,
          draft: buildPurchaseDraft(
            rows: rows,
            imageIds: ['skip'],
            sheets: sheets,
            materials: [],
          ),
        );
  addTearDown(() async {
    controller.dispose();
    await SyncRuntime.instance.releaseSession();
    await root.delete(recursive: true);
  });
  return (controller, store, session);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(() async => SyncRuntime.instance.releaseSession());

  test('逐行跳过保存、重开、撤销及失败回滚；实际仅录入剩余明细与材料', () async {
    final (controller, store, session) = await _skipController();
    expect(await controller.togglePurchaseLineSkip('purchase-1'), isNull);
    await controller.resume('skip-test');
    expect(
      controller.document!.draft!.items
          .singleWhere((item) => item.id == 'purchase-1')
          .skipped,
      isTrue,
    );
    expect(await controller.togglePurchaseLineSkip('purchase-3'), isNull);
    final before = controller.document!.draft;
    final choices = Map.of(controller.document!.purchaseChoices);
    store.fail = true;
    expect(
      await controller.togglePurchaseLineSkip('purchase-1'),
      contains('失败'),
    );
    expect(controller.document!.draft, same(before));
    expect(controller.document!.purchaseChoices, choices);
    store.fail = false;
    expect(await controller.togglePurchaseLineSkip('purchase-3'), isNull);
    expect(
      controller.document!.draft!.items
          .singleWhere((item) => item.id == 'purchase-3')
          .skipped,
      isFalse,
    );
    await controller.confirm(refresh: () async {});
    expect(controller.lastSubmitOutcome?.failed, isEmpty);
    expect(await _count(session, 'purchase_records'), 1);
    final items = await session.cache.query('purchase_items');
    expect(items, hasLength(2));
    expect(items.every((item) => item['material_name'] == '保留材料'), isTrue);
    expect(items.map((item) => item['quantity']), unorderedEquals([3, 4]));
    expect(
      (await session.cache.query(
        'materials',
      )).map((item) => item['material_name']),
      ['保留材料'],
    );
    final skipped = controller.document!.draft!.items.singleWhere(
      (item) => item.id == 'purchase-1',
    );
    expect(skipped.blockReason, purchaseLineSkippedReason);
    expect(isSubmittedItem(skipped), isFalse);
    expect(await controller.togglePurchaseLineSkip('purchase-1'), isNotNull);
    await controller.confirm(refresh: () async {});
    expect(await _count(session, 'purchase_records'), 1);
  });
  test('全部明细跳过不写空单，撤销可恢复，任一材料已发起后禁止更改跳过选择', () async {
    final (controller, _, session) = await _skipController();
    for (var i = 1; i <= 3; i++) {
      expect(await controller.togglePurchaseLineSkip('purchase-$i'), isNull);
    }
    expect(
      controller.document!.draft!.items
          .singleWhere((item) => item.kind == 'purchaseSheet')
          .skipped,
      isTrue,
    );
    await controller.confirm(refresh: () async {});
    expect(await _count(session, 'materials'), 0);
    expect(await _count(session, 'purchase_records'), 0);
    expect(await controller.togglePurchaseLineSkip('purchase-1'), isNull);
    final draft = controller.document!.draft!;
    expect(
      draft.items.singleWhere((item) => item.kind == 'purchaseSheet').skipped,
      isFalse,
    );
    expect(
      draft.items.singleWhere((item) => item.id == 'purchase-1').skipped,
      isFalse,
    );
    final material = draft.items.firstWhere(
      (item) => item.kind == 'material' && !item.skipped,
    );
    material.operationId = 'pending-original';
    final choices = Map.of(controller.document!.purchaseChoices);
    expect(
      await controller.togglePurchaseLineSkip('purchase-2'),
      contains('已发起'),
    );
    expect(controller.document!.purchaseChoices, choices);
    expect(await _count(session, 'purchase_items'), 0);
  });

  test('控制器跨会话采购查重：先拦截，确认后只新增一次，恢复后回执反映已同步', () async {
    final (session, root) = await _open();
    final store = _MemoryStore();
    final controller = AiAssistantController(
      store: store,
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
    );
    try {
      final rows = [
        const PaperRow(
          imageId: 'new-paper',
          rowIndex: 1,
          materialName: '阿替卡因',
          quantityText: '2',
          unit: '盒',
          unitPriceText: '10',
        ),
      ];
      Future<EntryDraft> build() async => buildPurchaseDraft(
        rows: rows,
        imageIds: ['new-paper'],
        sheets: [
          const PurchaseSheet(
            imageId: 'new-paper',
            purchaseDate: '2026-10-20',
            supplier: '测试供应商',
          ),
        ],
        materials: await _catalog(session),
      );
      final (first, _) = await _run(session, _doc(await build()));
      expect(first.join(), contains('主库已确认'));
      expect(await session.pendingTasks(), isEmpty);
      final doc = AiSessionDocument(
        sessionId: '1' * 32,
        accountUserId: 1,
        databaseUuid: session.databaseUuid,
        mode: AiSessionMode.purchase,
        scopes: {},
        anchorDate: DateTime(2026, 10, 20),
        draft: await build(),
      );
      controller
        ..document = doc
        ..boundSession = session
        ..actor = _actor;
      await controller.confirm(refresh: () async {});
      expect(await _count(session, 'purchase_records'), 1);
      expect(controller.banner, contains('疑似重复'));
      await controller.chooseDuplicate('采购单 1', keep: true);
      expect(
        parseAiSession(
          store.snapshot,
        )!.draft!.byLabel('采购单 1')!.fields['duplicateApproval'],
        isNotNull,
      );
      await controller.confirm(refresh: () async {});
      expect(await _count(session, 'purchase_records'), 2);
      expect(ReceiptSummary(doc.draft, doc.results).purchases, 1);
      expect(doc.entryCompleted, isTrue);
      await controller.confirm(refresh: () async {});
      expect(await _count(session, 'purchase_records'), 2);
      final synced = await session.synchronize();
      expect(synced.ok, isTrue, reason: synced.message);
      await controller.resume(doc.sessionId);
      expect(
        ReceiptSummary(
          controller.document!.draft,
          controller.document!.results,
        ).local,
        0,
      );
    } finally {
      controller.dispose();
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });

  test('采购单录入：关联已有、新增材料（名称+单位+分类，数量 1），单头备注医生，回查通过；中断后重试不重复', () async {
    final (session, root) = await _open();
    try {
      await session.saveAggregate(
        type: CommandType.materialSave,
        fields: replicaFields(
          session,
          'materials',
          DentalMaterial(
            materialName: '光固化树脂',
            materialCode: 'M0001',
            materialType: '牙科材料',
            unit: '支',
          ).toMap(),
        ),
      );
      final existingId = (await session.cache.query('materials')).single['id'];
      final rows = [
        const PaperRow(
          imageId: 'img-1',
          rowIndex: 1,
          materialName: '光固化树脂',
          quantityText: '2',
          unit: '支',
          unitPriceText: '35',
        ),
        const PaperRow(
          imageId: 'img-1',
          rowIndex: 2,
          materialName: '阿替卡因',
          quantityText: '3',
          unit: '盒',
        ),
        const PaperRow(
          imageId: 'img-1',
          rowIndex: 3,
          materialName: '划掉的',
          quantityText: '9',
          unit: '个',
          voided: true,
        ),
      ];
      final (kept, _) = dropVoidedRows(rows, const {});
      final draft = buildPurchaseDraft(
        rows: kept,
        imageIds: const ['img-1'],
        sheets: const [
          PurchaseSheet(
            imageId: 'img-1',
            purchaseDate: '2026-10-20',
            supplier: '华美牙科',
          ),
        ],
        materials: await _catalog(session),
      );
      final doc = _doc(draft);
      var stored = '';
      final (lines1, done1) = await _run(
        session,
        doc,
        crashBefore: '采购单 1',
        saved: (json) => stored = json,
      );
      expect(done1, isEmpty, reason: lines1.join('\n'));
      expect(await _count(session, 'materials'), 2);
      expect(await _count(session, 'purchase_records'), 0);

      final reloaded = parseAiSession(stored)!;
      final (lines2, done2) = await _run(session, reloaded);
      expect(done2, hasLength(1), reason: lines2.join('\n'));
      expect(done2.single.key, 'purchase|img-1');
      expect(await _count(session, 'materials'), 2, reason: '新增材料不能重复');
      final created =
          (await session.cache.query(
            'materials',
            where: 'material_name = ?',
            whereArgs: ['阿替卡因'],
          )).single;
      expect(created['unit'], '盒');
      expect(created['material_type'], '局部麻醉药');
      expect(created['stock_quantity'], 1);
      final record = (await session.cache.query('purchase_records')).single;
      expect(record['supplier'], '华美牙科');
      expect(record['notes'], '20261020采购单');
      expect(record['doctor'], '王医生');
      expect('${record['purchase_date']}', startsWith('2026-10-20'));
      final items = await session.cache.query('purchase_items');
      expect(items, hasLength(2));
      final resin = items.singleWhere((i) => i['material_name'] == '光固化树脂');
      final anesthetic = items.singleWhere((i) => i['material_name'] == '阿替卡因');
      expect(resin['material_id'], existingId);
      expect(resin['quantity'], 2);
      expect(double.parse('${resin['unit_price']}'), 35);
      expect(anesthetic['material_id'], created['id']);
      expect(double.parse('${anesthetic['unit_price']}'), 0);
      expect(anesthetic['unit'], '盒');

      // 已录入后再提交：整张单被锁，不会写第二次。
      lockSubmittedRecords(reloaded.draft!, {for (final r in done2) r.key: r});
      final again = planSubmit(
        reloaded.draft!,
        shownVersion: reloaded.draft!.version,
        displayed: true,
        partial: true,
      );
      expect(again.allowed, isFalse);
      expect(await _count(session, 'purchase_records'), 1);
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });
}
