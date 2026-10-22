import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_screen.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_query_executor.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_client.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _uuid = 'cccccccccccccccccccccccccccccccc';
const _device = 'dddddddddddddddddddddddddddddddd';
const _config = AiProviderConfig(
  // 显式 /responses：自定义服务默认走 Chat Completions，这里专测 Responses 路径。
  baseUrl: 'https://example.invalid/responses',
  modelId: 'test',
  hint: null,
  statusLabel: '测试',
  apiKey: 'test-only-key',
);

class _Store extends AiSessionStore {
  AiSessionDocument? saved;
  @override
  Future<void> save(AiSessionDocument document) async {
    saved = document;
  }

  @override
  Future<AiSessionDocument?> loadLast(
    int accountUserId,
    String databaseUuid,
  ) async => saved;
}

AiSessionDocument _document() => AiSessionDocument(
  sessionId: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  accountUserId: 1,
  databaseUuid: _uuid,
  mode: AiSessionMode.query,
  scopes: {},
  anchorDate: DateTime(2026, 10, 18),
  messages: const [AiChatLine('user', '先查患者')],
);

void main() {
  // 头像待机动画无限循环，测试里关掉以便 pumpAndSettle。
  AnimatedAssistantAvatar.debugDisableIdle = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('否定、引用或混合修改不能作为提交授权，明确确认才提交', () {
    final draft = EntryDraft(
      version: 1,
      mode: AiSessionMode.patient,
      scopes: {AiScope.patient},
      items: [],
    );
    for (final text in [
      '不要确认提交',
      '暂不提交到系统',
      '请解释“确认提交”',
      '第 2 条地址改成北京然后确认提交',
      '不要只提交可录入项',
    ]) {
      expect(applyDraftCommand(draft, text).asksSubmit, isFalse, reason: text);
    }
    expect(applyDraftCommand(draft, '确认提交。').asksSubmit, isTrue);
    expect(applyDraftCommand(draft, '只提交可录入项').partialOnly, isTrue);
  });

  test('拒绝非法排序、越界分页、无效日期与忽略不了的条件', () {
    final valid = <String, Object?>{
      'kind': 'query',
      'subject': 'patient',
      'orderBy': 'created_at',
      'direction': 'desc',
      'limit': 1,
      'offset': 0,
    };
    expect(querySpecFromModel(valid)?.limit, 1);
    for (final patch in [
      {'orderBy': 'name; DROP TABLE patients'},
      {'limit': 0},
      {'limit': 51},
      {'offset': -1},
      {'direction': 'random'},
      {'start': 'not-a-date'},
      {'start': '2026-02-31'},
      {'start': '2026-10-20', 'end': '2026-10-19'},
      {'amount': 100},
      {'sql': 'SELECT 1'},
    ]) {
      expect(
        querySpecFromModel({...valid, ...patch}),
        isNull,
        reason: '$patch',
      );
    }
  });

  test('最新患者先发给模型，带当前日期与历史，显示阶段并执行排序分页', () async {
    final root = await Directory.systemTemp.createTemp('ai-query-audit-');
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: _uuid,
    );
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: _uuid,
      deviceId: _device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    await session.publishInitialSnapshot();
    final response = Completer<AiHttpResponse>();
    Map<String, Object?>? request;
    final store = _Store();
    final controller =
        AiAssistantController(
            store: store,
            cipher: AiKeyCipher(MemoryDeviceKeyStore()),
            clock: () => DateTime(2026, 10, 19),
            client: AiClient(
              post: (_, __, body) async {
                request = jsonDecode(body) as Map<String, Object?>;
                return response.future;
              },
            ),
          )
          ..boundSession = session
          ..actor = const ClinicActor(userId: 1, role: 'admin')
          ..document = _document()
          ..config = _config;
    try {
      for (var i = 1; i <= 3; i++) {
        await cache.insert('patients', {
          'id': i,
          'name': ['甲', '乙', '丙'][i - 1],
          'age': 30,
          'gender': '男',
          'first_visit_date': '2026-10-17 09:00:00',
          'created_at': '2026-10-${16 + i} 09:00:00',
          'updated_at': '2026-10-19 09:00:00',
        });
      }
      final stages = <String?>[];
      controller.addListener(() => stages.add(controller.activity));
      final sending = controller.send('最新的一条患者记录是谁', refresh: () async {});
      await Future<void>.delayed(Duration.zero);
      expect(controller.busy, isTrue);
      expect(controller.activity, contains('理解'));
      final input = request?['input'] as List;
      final content = (input[1] as Map)['content'] as List;
      final context =
          jsonDecode((content.last as Map)['text'] as String) as Map;
      expect(context['today'], '2026-10-19');
      expect(context['history'], isNotEmpty);
      expect(jsonEncode(request), isNot(contains('test-only-key')));
      response.complete(
        AiHttpResponse(
          200,
          jsonEncode({
            'output_text': jsonEncode({
              'kind': 'query',
              'subject': 'patient',
              'orderBy': 'created_at',
              'direction': 'desc',
              'limit': 1,
              'offset': 0,
            }),
          }),
        ),
      );
      await sending;
      final reply = controller.document!.messages.last.text;
      expect(reply, contains('丙'));
      expect(reply, isNot(contains('确无结果')));
      expect(stages, contains('正在查询数据库…'));
      expect(controller.busy, isFalse);
      expect(controller.activity, isNull);
      expect(await primary.database.query('patients'), isEmpty);
      final next = await executeQuery(
        database: cache,
        spec: const QuerySpec(
          kind: QueryKind.query,
          subject: 'patient',
          orderBy: 'created_at',
          limit: 1,
          offset: 1,
        ),
        actor: const ClinicActor(userId: 1, role: 'admin'),
        offline: false,
      );
      expect(next.lines.single, contains('乙'));
      expect(next.replicaNote, contains('本地副本'));
    } finally {
      controller.dispose();
      await session.close();
      await root.delete(recursive: true);
    }
  });

  test('恢复中断提交只核对原操作，不重建任务或继续锁住会话', () async {
    final root = await Directory.systemTemp.createTemp('ai-submit-recovery-');
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: _uuid,
    );
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: _uuid,
      deviceId: _device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    await session.publishInitialSnapshot();
    final store = _Store()..saved = _document();
    final item = DraftItem(
      id: '1',
      label: '患者 1',
      kind: 'patient',
      action: DraftAction.create,
      source: '图 1',
      fields: {'name': '待核实'},
      operationId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    );
    store.saved!.submitting = true;
    store.saved!.draft = EntryDraft(
      version: 1,
      mode: AiSessionMode.patient,
      scopes: {AiScope.patient},
      items: [item],
    );
    final controller = AiAssistantController(
      store: store,
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
    );
    try {
      await controller.attach(
        const ClinicActor(userId: 1, role: 'admin'),
        session,
      );
      expect(controller.document!.submitting, isFalse);
      expect(item.blocksSubmit, isTrue);
      expect(item.operationId, 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb');
      expect(await cache.query('app_local_outbox'), isEmpty);
      expect(await primary.database.query('patients'), isEmpty);
    } finally {
      controller.dispose();
      await session.close();
      await root.delete(recursive: true);
    }
  });

  test('进入助手默认新建对话，不沿用上次会话', () async {
    final root = await Directory.systemTemp.createTemp('ai-fresh-session-');
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: _uuid,
    );
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: _uuid,
      deviceId: _device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    await session.publishInitialSnapshot();
    final store = _Store()..saved = _document();
    final controller = AiAssistantController(
      store: store,
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
    );
    try {
      await controller.attach(
        const ClinicActor(userId: 1, role: 'admin'),
        session,
      );
      expect(controller.document, isNull);
      expect(controller.showSetup, isTrue);
    } finally {
      controller.dispose();
      await session.close();
      await root.delete(recursive: true);
    }
  });

  testWidgets('历史返回当前会话，聊天返回助手首页后再退出', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller =
        AiAssistantController(cipher: AiKeyCipher(MemoryDeviceKeyStore()))
          ..document = _document()
          ..showSetup = false;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder:
                                (_) => AssistantScreen(controller: controller),
                          ),
                        ),
                    child: const Text('患者页面'),
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('患者页面'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('历史会话'));
    await tester.pumpAndSettle();
    expect(find.text('历史对话'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    // 回到对话页：标题是对话名，副标题是连接状态。
    expect(find.byKey(const ValueKey('connection-dot')), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('患者相关'), findsOneWidget);
    expect(find.text('患者页面').hitTestable(), findsNothing);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('患者页面'), findsOneWidget);
    expect(find.text('历史对话'), findsNothing);
  });

  test('确认草稿复用同步写入，逐项输出状态并保存回执', () async {
    final root = await Directory.systemTemp.createTemp('ai-confirm-audit-');
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: _uuid,
    );
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: _uuid,
      deviceId: _device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    await session.publishInitialSnapshot();
    final store = _Store();
    final controller =
        AiAssistantController(
            store: store,
            cipher: AiKeyCipher(MemoryDeviceKeyStore()),
          )
          ..boundSession = session
          ..actor = const ClinicActor(userId: 1, role: 'admin', doctor: '测试医生')
          ..document = AiSessionDocument(
            sessionId: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            accountUserId: 1,
            databaseUuid: _uuid,
            mode: AiSessionMode.patient,
            scopes: {AiScope.patient},
            anchorDate: DateTime(2026, 10, 19),
            draft: EntryDraft(
              version: 1,
              mode: AiSessionMode.patient,
              scopes: {AiScope.patient},
              items: [
                DraftItem(
                  id: 'patient-1',
                  label: '患者 1',
                  kind: 'patient',
                  action: DraftAction.create,
                  source: '图 1 第 1 行',
                  fields: {
                    'name': '确认患者',
                    'gender': '男',
                    'age': '30',
                    'phone': '',
                    'visitDate': '2026-10-19',
                  },
                ),
              ],
            ),
          );
    final stages = <String?>[];
    controller.addListener(() => stages.add(controller.activity));
    try {
      expect(await primary.database.query('patients'), isEmpty);
      await controller.confirm(refresh: () async {});
      final rows = await primary.database.query('patients');
      expect(rows, hasLength(1));
      expect(rows.single['name'], '确认患者');
      expect(controller.document!.results.single, contains('主库已确认'));
      expect(stages.whereType<String>().any((s) => s.contains('患者 1')), isTrue);
      expect(controller.document!.submitting, isFalse);
      expect(controller.busy, isFalse);
      expect(await primary.database.query('app_sync_receipts'), hasLength(1));
      await controller.confirm(refresh: () async {});
      expect(await primary.database.query('patients'), hasLength(1));
    } finally {
      controller.dispose();
      await session.close();
      await root.delete(recursive: true);
    }
  });
}
