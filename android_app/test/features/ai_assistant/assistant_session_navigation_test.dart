import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_screen.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/record_workflow.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image/image.dart' as img;

AiSessionDocument _document({bool completed = false}) {
  final head =
      DraftItem(
          id: 'p1',
          label: '患者 1',
          kind: 'patient',
          action: DraftAction.create,
          source: 'image#1',
          fields: {'name': '测试患者'},
        )
        ..skipped = completed
        ..blockReason = completed ? recordSubmittedReason : null;
  return AiSessionDocument(
    sessionId: 'a' * 32,
    accountUserId: 1,
    databaseUuid: 'b' * 32,
    mode: AiSessionMode.patient,
    scopes: {AiScope.patient},
    anchorDate: DateTime(2026, 10, 22),
    messages: [
      const AiChatLine('user', '最初的录入请求'),
      const AiChatLine('assistant', '识别和修改过程'),
    ],
    results: completed ? ['患者 1 已录入'] : [],
    draft: EntryDraft(
      version: 1,
      mode: AiSessionMode.patient,
      scopes: {AiScope.patient},
      items: [head],
    ),
  );
}

class _HistoryStore extends AiSessionStore {
  @override
  Future<List<int>> readImage(
    AiSessionDocument document,
    AiSessionImage image,
  ) async => img.encodePng(img.Image(width: 2, height: 2));
}

class _HistoryController extends AiAssistantController {
  _HistoryController(AiSessionDocument saved)
    : super(
        cipher: AiKeyCipher(MemoryDeviceKeyStore()),
        store: _HistoryStore(),
      ) {
    history = [saved];
    showSetup = true;
  }

  @override
  Future<void> resume(String sessionId) async {
    document = history.singleWhere((item) => item.sessionId == sessionId);
    showSetup = false;
    notifyListeners();
  }
}

void main() {
  AnimatedAssistantAvatar.debugDisableIdle = true;
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('只有全部录入结束才只读，部分录入、处理中、仅忽略仍可处理', () {
    final doc = _document(completed: true);
    expect(doc.entryCompleted, isTrue);
    doc.submitting = true;
    expect(doc.entryCompleted, isFalse);
    doc.submitting = false;
    doc.draft!.items.add(
      DraftItem(
        id: 'p2',
        label: '患者 2',
        kind: 'patient',
        action: DraftAction.create,
        source: 'image#2',
        fields: {},
      ),
    );
    expect(doc.entryCompleted, isFalse);
    final ignored = _document(completed: true);
    ignored.draft!.items.single.blockReason = '用户忽略';
    expect(ignored.entryCompleted, isFalse);
  });

  test('已完成会话在控制器层拒绝聊天，保留原消息与结果', () async {
    final doc = _document(completed: true);
    final controller = AiAssistantController(
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
    )..document = doc;
    await controller.send('再新增一位患者', refresh: () async => fail('不应刷新业务数据'));
    expect(doc.messages, hasLength(2));
    expect(doc.results, ['患者 1 已录入']);
    expect(controller.banner, contains('仅供查看'));
    controller.dispose();
  });

  testWidgets('重新打开完成会话先显示全过程，仍可切换查看结果并返回', (tester) async {
    final doc = _document(completed: true);
    doc.images = [
      const AiSessionImage(
        id: 'paper-1',
        sha256: 'test-paper',
        relativePath: 'images/test.png',
        mimeType: 'image/png',
      ),
    ];
    final controller = _HistoryController(doc);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('最初的录入请求'), 200);
    await tester.tap(find.text('最初的录入请求'));
    await tester.pumpAndSettle();
    expect(find.text('识别和修改过程'), findsOneWidget);
    expect(find.textContaining('本次录入已结束'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.scrollUntilVisible(find.text('最终确认内容（只读）'), 200);
    expect(find.byKey(const ValueKey('chat-image-test-paper')), findsOneWidget);
    expect(find.textContaining('测试患者'), findsWidgets);
    await tester.scrollUntilVisible(find.text('查看录入结果'), 200);
    await tester.tap(find.text('查看录入结果'));
    await tester.pumpAndSettle();
    expect(find.text('录入结果'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('返回本次对话'), 250);
    await tester.tap(find.text('返回本次对话'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('识别和修改过程'), -200);
    expect(find.text('识别和修改过程'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    controller.dispose();
  });

  testWidgets('部分成功历史会话显示全部沟通，可查看结果并继续处理未完成项', (tester) async {
    final doc = _document();
    doc.results = ['患者 1：已关联。病历号 1'];
    doc.messages = [
      ...doc.messages,
      const AiChatLine('user', '逐条补充的原话'),
      const AiChatLine('assistant', '逐条补充的完整解析'),
    ];
    final controller = _HistoryController(doc);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => UserProvider(),
        child: MaterialApp(home: AssistantScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('最初的录入请求'), 200);
    await tester.tap(find.text('最初的录入请求'));
    await tester.pumpAndSettle();
    expect(find.text('逐条补充的完整解析'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.scrollUntilVisible(find.text('继续处理未完成项'), 200);
    await tester.tap(find.text('继续处理未完成项'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    controller.dispose();
  });

  for (final purchase in [false, true]) {
    testWidgets('${purchase ? '采购' : '患者'}完成内容在 320 宽／2 倍字体下可回看且无写入入口', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final head =
          DraftItem(
              id: 'h1',
              label: purchase ? '采购单 1' : '患者 1',
              kind: purchase ? 'purchaseSheet' : 'patient',
              action: DraftAction.skip,
              source: 'img-1 第 1 行',
              fields:
                  purchase
                      ? {'date': '2026-10-20', 'supplier': '需要完整换行展示的采购供应商名称'}
                      : {'name': '需要完整换行展示的患者姓名', 'age': 30, 'gender': '男'},
            )
            ..skipped = true
            ..blockReason = recordSubmittedReason;
      final doc = AiSessionDocument(
        sessionId: 's',
        accountUserId: 1,
        databaseUuid: 'db',
        mode: purchase ? AiSessionMode.purchase : AiSessionMode.patient,
        scopes: {},
        anchorDate: DateTime(2026, 10, 20),
        messages: const [AiChatLine('user', '查看完整录入过程')],
        results: ['${head.label}：主库已确认。已保存'],
        draft: EntryDraft(
          version: 1,
          mode: purchase ? AiSessionMode.purchase : AiSessionMode.patient,
          scopes: {},
          items: [head],
        ),
      );
      final controller =
          _HistoryController(doc)
            ..document = doc
            ..showSetup = false;
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => UserProvider(),
          child: MaterialApp(
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2)),
                  child: child ?? const SizedBox.shrink(),
                ),
            home: AssistantScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('最终确认内容（只读）'), 200);
      expect(find.byType(TextField), findsNothing);
      await tester.scrollUntilVisible(find.text('查看录入结果'), 200);
      expect(tester.takeException(), isNull);
      controller.dispose();
    });
  }

  for (final systemBack in [false, true]) {
    testWidgets('${systemBack ? '系统' : '标题栏'}返回先到助手首页，再退出到业务页', (tester) async {
      final controller =
          AiAssistantController(cipher: AiKeyCipher(MemoryDeviceKeyStore()))
            ..document = _document(completed: true)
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
                                  (_) =>
                                      AssistantScreen(controller: controller),
                            ),
                          ),
                      child: const Text('业务页面'),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('业务页面'));
      await tester.pumpAndSettle();
      expect(find.text('最初的录入请求'), findsNWidgets(2));
      expect(find.text('识别和修改过程'), findsOneWidget);
      expect(find.textContaining('本次录入已结束'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      if (systemBack) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byTooltip('返回'));
      }
      await tester.pumpAndSettle();
      expect(find.text('患者相关'), findsOneWidget);
      expect(find.text('业务页面').hitTestable(), findsNothing);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('业务页面').hitTestable(), findsOneWidget);
      controller.dispose();
    });
  }
}
