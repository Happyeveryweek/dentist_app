import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/ai_rules.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_screen.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_session_store.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uuid = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

AiSessionDocument _doc(
  String id,
  AiSessionMode mode,
  String ask, {
  DateTime? at,
  EntryDraft? draft,
}) => AiSessionDocument(
  sessionId: id.padRight(32, '0'),
  accountUserId: 1,
  databaseUuid: _uuid,
  mode: mode,
  scopes: mode == AiSessionMode.patient ? {AiScope.patient} : {},
  anchorDate: DateTime(2026, 10, 20),
  messages: [AiChatLine('user', ask)],
  draft: draft,
)..savedAt = at ?? DateTime.now();

AiAssistantController _controller() {
  final now = DateTime.now();
  return AiAssistantController(cipher: AiKeyCipher(MemoryDeviceKeyStore()))
    ..showSetup = true
    ..history = [
      _doc('a', AiSessionMode.query, '今天有哪些预约', at: now),
      _doc('b', AiSessionMode.purchase, '华南齿科采购单', at: now),
      _doc(
        'c',
        AiSessionMode.patient,
        '录一下登记表',
        at: now.subtract(const Duration(days: 1)),
        draft: EntryDraft(
          version: 1,
          mode: AiSessionMode.patient,
          scopes: {AiScope.patient},
          items: [],
        ),
      ),
    ];
}

Widget _app(AiAssistantController controller) => ChangeNotifierProvider(
  create: (_) => UserProvider(),
  child: MaterialApp(home: AssistantScreen(controller: controller)),
);

void main() {
  AnimatedAssistantAvatar.debugDisableIdle = true;

  testWidgets('首页：三种模式卡、最近对话、模式选择规则', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final controller = _controller();
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();
    expect(find.text('患者相关'), findsOneWidget);
    expect(find.text('采购信息'), findsOneWidget);
    expect(find.text('只读查询'), findsWidgets);
    expect(find.text('最近对话'), findsOneWidget);
    expect(find.text('今天有哪些预约'), findsOneWidget);
    expect(find.text('开始只读查询'), findsOneWidget);
    await tester.tap(find.text('患者相关'));
    await tester.pumpAndSettle();
    expect(find.text('开始「患者相关」对话'), findsOneWidget);
    // 再点一次取消选择 → 回到只读查询
    await tester.tap(find.text('患者相关'));
    await tester.pumpAndSettle();
    expect(find.text('开始只读查询'), findsOneWidget);
    await tester.tap(find.text('采购信息'));
    await tester.pumpAndSettle();
    expect(find.text('开始「采购信息」对话'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('历史页：按日分组、状态筛选、搜索、删除需确认', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final controller = _controller();
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部 ›'));
    await tester.pumpAndSettle();
    expect(find.text('历史对话'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(find.text('全部 3'), findsOneWidget);
    expect(find.text('待核对 1'), findsOneWidget);
    expect(find.textContaining('失败'), findsNothing); // 没有失败会话时不显示
    await tester.tap(find.text('只读 1'));
    await tester.pumpAndSettle();
    expect(find.text('今天有哪些预约'), findsOneWidget);
    expect(find.text('录一下登记表'), findsNothing);
    await tester.tap(find.text('全部 3'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '采购');
    await tester.pumpAndSettle();
    expect(find.text('华南齿科采购单'), findsOneWidget);
    expect(find.text('今天有哪些预约'), findsNothing);
    await tester.tap(find.text('删除').first);
    await tester.pumpAndSettle();
    expect(find.text('删除这段对话？'), findsOneWidget);
    controller.dispose();
  });

  test('会话状态：进行中、失败（出错或中断且未写入）、部分录入优先于失败', () {
    final failed =
        const AiProgress([
          AiProgressStep('识别表格', AiStepState.error),
        ], error: '网络超时').toLine();
    final interrupted =
        const AiProgress([AiProgressStep('识别表格', AiStepState.active)]).toLine();
    final ok =
        const AiProgress([AiProgressStep('识别表格', AiStepState.done)]).toLine();
    AiSessionDocument doc(List<AiChatLine> lines, {List<String>? results}) =>
        AiSessionDocument(
          sessionId: 'x' * 32,
          accountUserId: 1,
          databaseUuid: _uuid,
          mode: AiSessionMode.patient,
          scopes: {AiScope.patient},
          anchorDate: DateTime(2026, 10, 20),
          messages: lines,
          results: results ?? [],
        );
    expect(sessionStatusOf(doc([ok]), running: true), AiSessionStatus.running);
    expect(
      sessionStatusOf(doc([])..submitting = true),
      AiSessionStatus.running,
    );
    expect(sessionStatusOf(doc([failed])), AiSessionStatus.failed);
    expect(sessionStatusOf(doc([interrupted])), AiSessionStatus.failed);
    // 已有草稿，后续修改出错且未写入：仍是待核对
    final revised = doc([ok, failed])
      ..draft = EntryDraft(
        version: 2,
        mode: AiSessionMode.patient,
        scopes: {AiScope.patient},
        items: [],
      );
    expect(sessionStatusOf(revised), AiSessionStatus.waitingReview);
    expect(sessionStatusOf(doc([failed, ok])), AiSessionStatus.waitingUpload);
    expect(
      sessionStatusOf(doc([failed], results: ['患者 1 已录入'])),
      AiSessionStatus.written,
    );
  });

  test('标题栏连接说明', () {
    expect(aiConnectionLabel(null), '未配置');
    const config = AiProviderConfig(
      baseUrl: 'https://api.minimax.cn/v1',
      modelId: 'MiniMax-M3.1-Flash',
      hint: null,
      statusLabel: '',
      apiKey: 'k',
    );
    expect(aiConnectionLabel(config), '在线 · MiniMax-M3.1-Flash');
    const empty = AiProviderConfig(
      baseUrl: 'x',
      modelId: 'm',
      hint: null,
      statusLabel: '',
      apiKey: '',
    );
    expect(aiConnectionLabel(empty), '未配置');
  });

  testWidgets('对话页标题栏：连接说明 + 模式标签，保留历史与设置按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller =
        _controller()
          ..showSetup = false
          ..document = _doc('q', AiSessionMode.query, '问一下');
    await tester.pumpWidget(_app(controller));
    await tester.pumpAndSettle();
    expect(find.text('未配置'), findsOneWidget);
    expect(find.textContaining('草稿核对'), findsNothing);
    expect(find.text('问一下'), findsWidgets);
    expect(find.text('只读查询'), findsWidgets);
    expect(find.byTooltip('历史会话'), findsOneWidget);
    expect(find.byTooltip('AI 设置'), findsOneWidget);
    controller.dispose();
  });
}
