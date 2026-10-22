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

class _HistoryController extends AiAssistantController {
  _HistoryController(AiSessionDocument saved)
    : super(cipher: AiKeyCipher(MemoryDeviceKeyStore())) {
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
    final controller = _HistoryController(_document(completed: true));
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
    await tester.ensureVisible(find.text('查看录入结果'));
    await tester.tap(find.text('查看录入结果'));
    await tester.pumpAndSettle();
    expect(find.text('录入结果'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('返回本次对话'), 250);
    await tester.tap(find.text('返回本次对话'));
    await tester.pumpAndSettle();
    expect(find.text('识别和修改过程'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    controller.dispose();
  });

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
