import 'dart:io';
import 'dart:convert';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_submitter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app/services/data_sync/primary_store.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';

class _DraftStore extends AiSessionStore {
  @override
  Future<void> save(AiSessionDocument document) async {}
}

class FaultStore extends MemoryPrimaryStore {
  FaultStore() : super(databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
  bool disconnected = false;
  bool loseResponse = false;
  @override
  Future<T> readCommitted<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) async {
    if (disconnected) throw const SocketException('test disconnected');
    final before = receipts.length;
    final result = await super.readCommitted(action);
    if (loseResponse && receipts.length > before) {
      disconnected = true;
      throw const SocketException('test response lost after commit');
    }
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FaultStore primary;
  late PatientSyncSession session;
  const stamp = '2026-11-04 09:00:00';
  Map<String, Object?> patient(String name) => {
    'name': name,
    'gender': '男',
    'age': 30,
    'first_visit_date': '2026-11-04',
    'created_at': stamp,
    'updated_at': stamp,
  };
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    await SyncRuntime.instance.releaseSession();
    SyncRuntime.instance.configurationRequiresRestart = false;
    root = await Directory.systemTemp.createTemp('strict-online-');
    primary = FaultStore();
    primary.putRow('users', 1, {
      for (final column in SyncTableRegistry.instance.require('users').columns)
        column.name: null,
      'username': 'test',
      'email': 'test@example.com',
      'password': 'test',
      'role': 'admin',
      'doctor': '测试医生',
      'created_at': stamp,
      'updated_at': stamp,
    });
    final cache = await ReplicaDatabaseFactory(
      SyncTableRegistry.instance,
    ).createEmpty('${root.path}/cache.sqlite');
    session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: primary.databaseUuid,
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      registry: SyncTableRegistry.instance,
      reconnectSeconds: 30,
    );
    SyncRuntime.instance.bindSession(session);
    await session.publishInitialSnapshot();
    await session.recoverAfterAuthentication(1);
  });
  tearDown(() async {
    await SyncRuntime.instance.releaseSession();
    await root.delete(recursive: true);
  });
  test('断线时普通新增不得先落副本或生成待回传业务', () async {
    primary.disconnected = true;
    session.markOffline('test');
    await expectLater(
      session.createPatient(patient('不应落本地')),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await session.cache.query('patients'), isEmpty);
    expect(await session.cache.query('app_local_outbox'), isEmpty);
  });
  test('断线时通用保存不得先落副本', () async {
    primary.disconnected = true;
    session.markOffline('test');
    await expectLater(
      session.saveAggregate(
        type: CommandType.patientSave,
        fields: patient('不应落本地'),
      ),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await session.cache.query('patients'), isEmpty);
  });
  test('主库提交响应丢失：启动恢复不先落本地，原号核实且只执行一次', () async {
    primary.loseResponse = true;
    await expectLater(
      session.saveAggregate(
        type: CommandType.patientSave,
        fields: patient('结果未知'),
      ),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(primary.rows['patients']?.length, 1);
    expect(await session.cache.query('patients'), isEmpty);
    await session.restoreLocalState();
    expect(await session.cache.query('patients'), isEmpty);
    primary
      ..disconnected = false
      ..loseResponse = false;
    await session.synchronize();
    expect(primary.rows['patients']?.length, 1);
    expect(await session.cache.query('patients'), hasLength(1));
    expect(
      (await session.cache.query('app_local_outbox')).single['status'],
      'acknowledged',
    );
  });
  test('无关旧冲突不能使在线新增变为本地待回传', () async {
    final first = await session.createPatient(patient('旧记录'));
    await session.cache.insert('app_local_outbox', {
      'operation_id': 'cccccccccccccccccccccccccccccccc',
      'database_uuid': session.databaseUuid,
      'device_id': session.deviceId,
      'actor_user_id': 1,
      'protocol_version': 1,
      'command_type': 'patient.save',
      'payload_json': jsonEncode({
        'command_type': 'patient.save',
        'payload': {
          'root_ref': 'server:patients:$first',
          'fields': {'name': '旧输入'},
          'children': {},
          'expected_members': [],
          'dependencies': [],
        },
      }),
      'payload_hash': 'test',
      'edit_context_id': 'old',
      'status': 'blocked',
      'local_applied': 0,
      'created_at': stamp,
      'updated_at': stamp,
    });
    final id = await session.saveAggregate(
      type: CommandType.patientSave,
      fields: patient('无关新增'),
    );
    expect(id, greaterThan(0));
    expect(primary.rows['patients']?.length, 2);
    expect(
      (await session.cache.query(
        'app_local_outbox',
        where: "status = 'pending'",
      )),
      isEmpty,
    );
  });
  test('应急离线必须明确开启，数量正确且在线恢复后自动退出', () async {
    primary.disconnected = true;
    session.markOffline('test');
    await session.checkEmergencyAvailable();
    expect(session.emergencyOfflineEnabled, isFalse);
    await session.enableEmergencyOffline();
    expect(session.emergencyOfflineEnabled, isTrue);
    final id = await session.createPatient(patient('明确离线'));
    expect(id, lessThan(0));
    expect(session.emergencyPendingCount, 1);
    expect(primary.rows['patients'], isNull);
    primary.disconnected = false;
    final result = await session.synchronize();
    expect(result.ok, isTrue);
    expect(session.emergencyOfflineEnabled, isFalse);
    expect(session.emergencyPendingCount, 0);
    expect(primary.rows['patients']?.length, 1);
  });
  test('在线时不能开启应急，确认期间恢复联网也不能开启', () async {
    await expectLater(
      session.enableEmergencyOffline(),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(session.emergencyOfflineEnabled, isFalse);
    expect(session.offline, isFalse);
    primary.disconnected = true;
    await session.checkEmergencyAvailable();
    primary.disconnected = false;
    await expectLater(
      session.enableEmergencyOffline(),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(session.emergencyOfflineEnabled, isFalse);
  });
  test('应急授权不能用于强制在线调用，重新登录后授权失效', () async {
    primary.disconnected = true;
    await session.enableEmergencyOffline();
    await expectLater(
      session.saveAggregate(
        type: CommandType.patientSave,
        requireOnline: true,
        fields: patient('AI不得离线'),
      ),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await session.cache.query('patients'), isEmpty);
    await session.recoverAfterAuthentication(1);
    expect(session.emergencyOfflineEnabled, isFalse);
    await expectLater(
      session.createPatient(patient('无授权')),
      throwsA(isA<SyncProtocolException>()),
    );
  });
  test('有同记录未决任务时阻止在线覆盖，不转成本地保存', () async {
    final id = await session.createPatient(patient('原患者'));
    primary.disconnected = true;
    await session.enableEmergencyOffline();
    await session.updatePatient(id, {'name': '离线修改'});
    final pending = (await session.pendingTasks()).single;
    await session.cache.update(
      'app_local_outbox',
      {'status': 'blocked'},
      where: 'operation_id = ?',
      whereArgs: [pending['operation_id']],
    );
    primary.disconnected = false;
    session.disableEmergencyOffline();
    await expectLater(
      session.updatePatient(id, {'name': '不应覆盖'}),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(primary.rows['patients']?[id]?['name'], '原患者');
    expect((await session.cache.query('patients')).single['name'], '离线修改');
  });
  test('升级前来源未知的任务不会自动回传', () async {
    primary.disconnected = true;
    await session.enableEmergencyOffline();
    await session.createPatient(patient('旧任务'));
    final pending = (await session.pendingTasks()).single;
    final raw = jsonDecode(pending['payload_json'] as String) as Map;
    raw.remove('write_policy');
    await session.cache.update(
      'app_local_outbox',
      {'payload_json': jsonEncode(raw)},
      where: 'operation_id = ?',
      whereArgs: [pending['operation_id']],
    );
    primary.disconnected = false;
    await session.synchronize();
    expect(primary.rows['patients'], isNull);
    expect(
      (await session.cache.query('app_local_outbox')).single['status'],
      'blocked',
    );
    expect(await session.cache.query('patients'), hasLength(1));
  });
  test('明确未发送的在线请求不会启动时落副本或自动回传', () async {
    primary.loseResponse = true;
    await expectLater(
      session.createPatient(patient('测试原号')),
      throwsA(isA<SyncProtocolException>()),
    );
    final task = (await session.pendingTasks()).single;
    // 单独构造已持久化、尚未派发的操作日志，不能自动当成离线输入。
    await session.cache.update(
      'app_local_outbox',
      {'status': 'prepared'},
      where: 'operation_id = ?',
      whereArgs: [task['operation_id']],
    );
    await session.restoreLocalState();
    expect(await session.cache.query('patients'), isEmpty);
    expect(
      (await session.cache.query('app_local_outbox')).single['status'],
      'rejected',
    );
  });
  test('多次普通顺序保存与新增财务不制造版本冲突', () async {
    final id = await session.saveAggregate(
      type: CommandType.patientSave,
      fields: patient('连续患者'),
    );
    for (var i = 0; i < 4; i++) {
      await session.saveAggregate(
        type: CommandType.patientSave,
        id: id,
        fields: {'phone': '1380000000$i'},
      );
      await session.saveAggregate(
        type: CommandType.financialSave,
        fields: {'patient_id': id, 'created_at': stamp, 'updated_at': stamp},
        children: [
          AggregateChildInput(
            table: 'financial_items',
            fields: {
              'item_name': '补牙$i',
              'quantity': 1,
              'item_price': '10.00',
              'total_price': '10.00',
              'charge_date': stamp,
              'processing_fee': '0.00',
              'created_at': stamp,
              'updated_at': stamp,
            },
          ),
        ],
      );
    }
    expect(await session.openConflictCount(), 0);
    expect(await session.pendingTasks(), isEmpty);
    expect(primary.rows['financial_items']?.length, 4);
  });

  test('主库已提交但副本应用失败：保留成功回执，恢复仅更新副本', () async {
    await session.cache.execute(
      "CREATE TRIGGER fail_replica_insert BEFORE INSERT ON patients BEGIN SELECT RAISE(ABORT, 'test replica failure'); END",
    );
    final id = await session.saveAggregate(
      type: CommandType.patientSave,
      fields: patient('副本失败'),
    );
    expect(id, greaterThan(0));
    expect(primary.rows['patients']?.length, 1);
    expect(await session.cache.query('patients'), isEmpty);
    expect(session.replicaRefreshPending, isTrue);
    await expectLater(
      AggregateEditSnapshot.capture(session),
      throwsA(isA<SyncProtocolException>()),
    );
    final receipt = (await session.cache.query('app_local_outbox')).single;
    expect(
      (jsonDecode(receipt['receipt_json'] as String) as Map)['outcome'],
      'committed',
    );
    expect(receipt['local_applied'], 0);
    await session.cache.execute('DROP TRIGGER fail_replica_insert');
    await session.synchronize();
    expect(primary.rows['patients']?.length, 1);
    expect(await session.cache.query('patients'), hasLength(1));
    expect(session.replicaRefreshPending, isFalse);
  });
  test('编辑地址和连续保存不改变历史牙位日期或创建医生', () async {
    const history =
        '{"date-1":"2024/3/5","chart1-topLeft-1":"6","chart1-note-1":"旧治疗"}';
    final id = await session.saveAggregate(
      type: CommandType.patientSave,
      fields: {...patient('历史保护'), 'dental_condition': history},
    );
    for (var i = 0; i < 3; i++) {
      await session.saveAggregate(
        type: CommandType.patientSave,
        id: id,
        fields: {'address': '地址$i'},
      );
    }
    expect(primary.rows['patients']?[id]?['dental_condition'], history);
    expect(primary.rows['patients']?[id]?['created_at'], stamp);
  });

  test('AI 患者财务、预约、采购入口断线时均拦截，历史草稿保留', () async {
    final controller =
        AiAssistantController(
            cipher: AiKeyCipher(MemoryDeviceKeyStore()),
            store: _DraftStore(),
          )
          ..actor = const ClinicActor(userId: 1, role: 'admin', doctor: '测试医生')
          ..boundSession = session;
    try {
      await controller.createSession(AiSessionMode.patient, {
        AiScope.patient,
        AiScope.finance,
      });
      final draft = controller.document;
      expect(draft, isNotNull);
      primary.disconnected = true;
      for (final scopes in [
        {AiScope.patient, AiScope.finance},
        {AiScope.appointment},
      ]) {
        await controller.createSession(AiSessionMode.patient, scopes);
        expect(identical(controller.document, draft), isTrue);
        expect(controller.banner, contains('无法连接 MySQL'));
      }
      await controller.createSession(AiSessionMode.purchase, {});
      expect(identical(controller.document, draft), isTrue);
      await controller.send('识别整页', refresh: () async {});
      expect(controller.busy, isFalse);
      expect(identical(controller.document, draft), isTrue);
      expect(await session.cache.query('app_local_outbox'), isEmpty);
    } finally {
      controller.dispose();
    }
  });
  test('AI 实际新增患者、追加牙位及收费全程主库确认，无待回传', () async {
    final items = [
      DraftItem(
        id: 'p',
        label: '患者 1',
        kind: 'patient',
        action: DraftAction.create,
        source: 'img 第 1 行',
        groupKey: 'g',
        fields: {
          'name': 'AI 连续测试',
          'gender': '男',
          'age': '30',
          'visitDate': '2026-11-04',
          'candidates': [],
        },
      ),
      DraftItem(
        id: 't',
        label: '牙位 1',
        kind: 'tooth',
        action: DraftAction.update,
        source: 'img 第 1 行',
        groupKey: 'g',
        fields: {
          'dentalJson': '{"date-1":"2026-11-04","chart1-topLeft-1":"6"}',
        },
      ),
      DraftItem(
        id: 'c',
        label: '收费 1',
        kind: 'charge',
        action: DraftAction.create,
        source: 'img 第 1 行',
        groupKey: 'g',
        fields: {
          'itemName': '补牙',
          'itemPrice': 20.0,
          'totalPrice': 20.0,
          'chargeDate': '2026-11-04',
          'paymentMethod': '现金',
        },
      ),
    ];
    final draft = EntryDraft(
      version: 1,
      mode: AiSessionMode.patient,
      scopes: {AiScope.patient, AiScope.finance},
      items: items,
    );
    final plan = planSubmit(
      draft,
      shownVersion: 1,
      displayed: true,
      partial: true,
    );
    expect(plan.allowed, isTrue);
    final results = await submitEntryDraft(
      session: session,
      actor: const ClinicActor(userId: 1, role: 'admin', doctor: '测试医生'),
      draft: draft,
      plan: plan,
      persist: () async {},
      lookupPatients: (_) async => [],
    );
    expect(
      results.map((r) => r.state),
      everyElement('主库已确认'),
      reason: results.map((r) => r.detail).join(';'),
    );
    expect(primary.rows['patients']?.length, 1);
    expect(primary.rows['financial_items']?.length, 1);
    expect(await session.pendingTasks(), isEmpty);
    expect(await session.openConflictCount(), 0);
  });
  test('成功回执不会被当前离线状态降为待回传', () {
    expect(
      describeSyncResult(
        status: 'acknowledged',
        offline: true,
        receiptOutcome: 'committed',
        localApplied: 1,
      ),
      '主库已确认',
    );
    expect(
      describeSyncResult(
        status: 'sending',
        offline: true,
        receiptOutcome: 'committed',
        localApplied: 0,
      ),
      '主库已确认',
    );
    expect(
      describeSyncResult(
        status: 'sending',
        offline: true,
        receiptOutcome: null,
        localApplied: 0,
      ),
      '结果待核实',
    );
  });
  test('旧任务已有可信主库回执时只补副本，不误报冲突或重复执行', () async {
    primary.loseResponse = true;
    await expectLater(
      session.createPatient(patient('旧回执已提交')),
      throwsA(isA<SyncProtocolException>()),
    );
    final task = (await session.pendingTasks()).single;
    final raw = jsonDecode(task['payload_json'] as String) as Map;
    raw.remove('write_policy');
    await session.cache.update(
      'app_local_outbox',
      {'payload_json': jsonEncode(raw)},
      where: 'operation_id = ?',
      whereArgs: [task['operation_id']],
    );
    final revision = primary.currentRevision;
    primary
      ..disconnected = false
      ..loseResponse = false;
    expect((await session.synchronize()).ok, isTrue);
    expect(primary.currentRevision, revision);
    expect(await session.openConflictCount(), 0);
    expect(await session.cache.query('patients'), hasLength(1));
  });

  test('应急授权不能覆盖同记录已搁置的任务', () async {
    final id = await session.createPatient(patient('原始记录'));
    primary.disconnected = true;
    await session.enableEmergencyOffline();
    await session.updatePatient(id, {'name': '第一笔离线输入'});
    final task = (await session.pendingTasks()).single;
    await session.cache.update(
      'app_local_outbox',
      {'status': 'blocked'},
      where: 'operation_id = ?',
      whereArgs: [task['operation_id']],
    );
    await expectLater(
      session.updatePatient(id, {'name': '不应落库'}),
      throwsA(isA<SyncProtocolException>()),
    );
    expect((await session.cache.query('patients')).single['name'], '第一笔离线输入');
  });

  test('旧编辑基准不能在同步恢复后重新污染后续顺序保存', () async {
    final id = await session.createPatient(patient('原姓名'));
    await session.captureEditBaseline(id);
    await session.updatePatient(id, {'name': '第一次'});
    await session.synchronize();
    await session.updatePatient(id, {'name': '第二次'});
    expect(primary.rows['patients']?[id]?['name'], '第二次');
    expect(await session.openConflictCount(), 0);
  });
  Future<void> restartOfflineSession() async {
    await SyncRuntime.instance.releaseSession();
    final cache = await databaseFactory.openDatabase(
      '${root.path}/cache.sqlite',
    );
    primary.disconnected = true;
    session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: primary.databaseUuid,
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      registry: SyncTableRegistry.instance,
      reconnectSeconds: 30,
      offline: true,
    );
    SyncRuntime.instance.bindSession(session);
    await session.restoreLocalState();
    await session.recoverAfterAuthentication(1);
  }

  test('已获主库成功回执的应急任务不应计为待回传', () async {
    primary.disconnected = true;
    await session.enableEmergencyOffline();
    await session.createPatient(patient('应急回传'));
    await session.cache.execute(
      "CREATE TRIGGER audit_fail_ack BEFORE UPDATE ON app_local_outbox WHEN NEW.status = 'acknowledged' BEGIN SELECT RAISE(ABORT, 'audit replica failure'); END",
    );
    primary.disconnected = false;
    await session.synchronize();
    final row = (await session.pendingTasks()).single;
    expect(
      (jsonDecode(row['receipt_json'] as String) as Map)['outcome'],
      'committed',
    );
    expect(primary.rows['patients']?.length, 1);
    await session.restoreLocalState();
    expect(session.emergencyPendingCount, 0);
    expect(syncTaskResultLabel(row), '主库已保存，本地副本待更新');
    await restartOfflineSession();
    expect(session.replicaRefreshPending, isTrue);
    expect(session.emergencyPendingCount, 0);
    await expectLater(
      session.enableEmergencyOffline(),
      throwsA(isA<SyncProtocolException>()),
    );
    await session.cache.execute('DROP TRIGGER audit_fail_ack');
    primary.disconnected = false;
    await session.synchronize();
    expect(session.replicaRefreshPending, isFalse);
    expect(await session.pendingTasks(), isEmpty);
    expect(primary.rows['patients']?.length, 1);
  });

  test('副本待更新重启离线后应恢复保护状态', () async {
    await session.cache.execute(
      "CREATE TRIGGER audit_fail_insert BEFORE INSERT ON patients BEGIN SELECT RAISE(ABORT, 'audit replica failure'); END",
    );
    await session.saveAggregate(
      type: CommandType.patientSave,
      fields: patient('待更新'),
    );
    expect(session.replicaRefreshPending, isTrue);
    await restartOfflineSession();
    await expectLater(
      AggregateEditSnapshot.capture(session),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(session.replicaRefreshPending, isTrue);
    await expectLater(
      session.captureEditBaseline(1),
      throwsA(isA<SyncProtocolException>()),
    );
    await expectLater(
      session.enableEmergencyOffline(),
      throwsA(isA<SyncProtocolException>()),
    );
    await session.cache.execute('DROP TRIGGER audit_fail_insert');
    primary.disconnected = false;
    await session.synchronize();
    expect(session.replicaRefreshPending, isFalse);
    expect(primary.rows['patients']?.length, 1);
    expect(await session.cache.query('patients'), hasLength(1));
  });

  for (final mutation in MutationKind.values) {
    test('版本拉取失败后 ${mutation.name} 重启保护及顺序编辑恢复', () async {
      final existing =
          mutation == MutationKind.create
              ? null
              : await session.createPatient(patient('原姓名'));
      await session.cache.execute(
        "CREATE TRIGGER fail_version_pull BEFORE INSERT ON app_local_row_state BEGIN SELECT RAISE(ABORT, 'test version pull failure'); END",
      );
      final id = await session.saveAggregate(
        type:
            mutation == MutationKind.delete
                ? CommandType.patientDelete
                : CommandType.patientSave,
        id: existing,
        mutation: mutation,
        fields:
            mutation == MutationKind.create
                ? patient('新姓名')
                : mutation == MutationKind.update
                ? {'name': '新姓名'}
                : {},
      );
      expect(session.replicaRefreshPending, isTrue);
      expect(await session.pendingTasks(), isEmpty);
      final revision = primary.currentRevision;
      await restartOfflineSession();
      expect(session.replicaRefreshPending, isTrue);
      expect(session.emergencyPendingCount, 0);
      await expectLater(
        AggregateEditSnapshot.capture(session),
        throwsA(isA<SyncProtocolException>()),
      );
      await expectLater(
        session.captureEditBaseline(id),
        throwsA(isA<SyncProtocolException>()),
      );
      await expectLater(
        session.enableEmergencyOffline(),
        throwsA(isA<SyncProtocolException>()),
      );
      await session.cache.execute('DROP TRIGGER fail_version_pull');
      primary.disconnected = false;
      expect((await session.synchronize()).ok, isTrue);
      expect(primary.currentRevision, revision);
      expect(session.replicaRefreshPending, isFalse);
      if (mutation != MutationKind.delete) {
        final shown =
            (await session.cache.query(
              'patients',
              where: 'id = ?',
              whereArgs: [id],
            )).single;
        final edit = await AggregateEditSnapshot.capture(
          session,
          displayedRows: {'patients:$id': shown},
        );
        await edit.run(
          () => session.saveAggregate(
            type: CommandType.patientSave,
            id: id,
            fields: {'address': '后续编辑'},
          ),
        );
        expect(primary.rows['patients']?[id]?['address'], '后续编辑');
      } else {
        expect(await session.cache.query('patients'), isEmpty);
      }
      expect(await session.openConflictCount(), 0);
      await restartOfflineSession();
      expect(session.replicaRefreshPending, isFalse);
      await session.enableEmergencyOffline();
      expect(session.emergencyOfflineEnabled, isTrue);
    });
  }

  test('同步任务按主库回执和来源区分展示，不将在线未知结果称为待回传', () {
    final task = <String, Object?>{'status': 'sending', 'local_applied': 0};
    expect(syncTaskResultLabel(task), '结果待核实');
    task['status'] = 'prepared';
    expect(syncTaskResultLabel(task), '尚未提交');
    task['status'] = 'pending';
    expect(syncTaskResultLabel(task), '原操作待核对');
    task['payload_json'] = jsonEncode({'write_policy': 'emergency_offline'});
    expect(syncTaskResultLabel(task), '应急离线待回传');
    task['receipt_json'] = jsonEncode({'outcome': 'committed'});
    expect(syncTaskSummary(task), contains('主库已保存，本地副本待更新'));
    expect(syncTaskSummary(task), isNot(contains('待回传')));
    task['status'] = 'acknowledged';
    expect(syncTaskResultLabel(task), '主库已保存');
  });
}
