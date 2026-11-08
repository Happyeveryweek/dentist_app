import 'package:dentist_app/features/ai_assistant/widgets/assistant_avatar.dart';
import 'package:dentist_app/features/ai_assistant/ai_assistant_controller.dart';
import 'package:dentist_app/features/ai_assistant/screens/assistant_settings_screen.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_settings_repository.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_client.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_chrome.dart';
import 'package:dentist_app/features/ai_assistant/widgets/assistant_fab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ClearController extends AiAssistantController {
  _ClearController() : super(cipher: AiKeyCipher(MemoryDeviceKeyStore()));
  final cleared = <AiProvider>[];
  @override
  Future<String> clearKey(AiProvider provider) async {
    cleared.add(provider);
    config = null;
    notifyListeners();
    return '已清除';
  }
}

void main() {
  // 头像待机动画无限循环，测试里关掉以便 pumpAndSettle。
  AnimatedAssistantAvatar.debugDisableIdle = true;
  testWidgets('已保存 Key 显示星号占位，输入框不持有已保存的明文', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final sentKeys = <String?>[];
    final controller = AiAssistantController(
        cipher: AiKeyCipher(MemoryDeviceKeyStore()),
        client: AiClient(
          post: (_, headers, __) async {
            sentKeys.add(headers['Authorization']);
            return const AiHttpResponse(
              200,
              '{"choices":[{"message":{"content":"ok"}}]}',
            );
          },
        ),
      )
      ..config = const AiProviderConfig(
        baseUrl: 'https://api.deepseek.com',
        modelId: 'deepseek-flash',
        hint: '1234',
        statusLabel: '本机可以解密',
        apiKey: 'saved-secret-key-1234',
      );
    await tester.pumpWidget(
      MaterialApp(home: AssistantSettingsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    // 已保存：只读，没有输入框。
    expect(find.byType(TextField), findsNothing);
    void expectSelectedProviderVisible(Set<WidgetState> states) {
      final selector = tester.widget<SegmentedButton<AiProvider>>(
        find.byType(SegmentedButton<AiProvider>),
      );
      expect(
        selector.style?.backgroundColor?.resolve({
          ...states,
          WidgetState.selected,
        }),
        isNot(selector.style?.backgroundColor?.resolve(states)),
      );
      expect(
        selector.style?.foregroundColor?.resolve({
          ...states,
          WidgetState.selected,
        }),
        isNot(selector.style?.foregroundColor?.resolve(states)),
      );
    }

    expectSelectedProviderVisible({WidgetState.disabled});
    expect(find.text('已保存 ····1234'), findsOneWidget);
    await tester.ensureVisible(find.text('编辑配置'));
    await tester.tap(find.text('编辑配置'));
    await tester.pumpAndSettle();
    expectSelectedProviderVisible({});
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller?.text, '********');
    expect(field.decoration?.hintText, '输入新的 API Key');
    expect(field.obscureText, isTrue);
    expect(field.obscuringCharacter, '*');
    expect(find.textContaining('saved-secret'), findsNothing);
    await tester.ensureVisible(find.text('测试连接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(sentKeys, ['Bearer saved-secret-key-1234']);
    await tester.enterText(
      find.byType(TextField).first,
      'replacement-test-key',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('测试连接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(sentKeys.last, 'Bearer replacement-test-key');
  });

  test('没有 Key 时测试连接不发请求，成功时也不回显 Key', () async {
    var calls = 0;
    final controller = AiAssistantController(
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
      client: AiClient(
        post: (uri, headers, body) async {
          calls += 1;
          expect(headers['Authorization'], 'Bearer secret-value');
          expect(body, isNot(contains('secret-value')));
          return const AiHttpResponse(200, '{"output_text":"ok"}');
        },
      ),
    );

    final missing = await controller.probeKey(apiKey: ' ');
    expect(calls, 0);
    expect(missing, '还没有 API Key，不能测试连接。');

    final ok = await controller.probeKey(apiKey: 'secret-value');
    expect(calls, 1);
    expect(ok, '连接成功。没有写入数据。');
    expect(ok, isNot(contains('secret-value')));
  });

  testWidgets('320 宽及大字体可编辑模型和强度，取消恢复，清除明确确认服务商', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = AiAssistantController(
        cipher: AiKeyCipher(MemoryDeviceKeyStore()),
      )
      ..config = const AiProviderConfig(
        baseUrl: aiMiniMaxBaseUrl,
        modelId: aiMiniMaxModel,
        hint: '1234',
        statusLabel: '已解锁',
        apiKey: 'fake-key-1234',
        reasoningEffort: 'high',
      );
    addTearDown(controller.dispose);
    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child ?? const SizedBox.shrink(),
            ),
        home: AssistantSettingsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(find.text('编辑配置'));
    await tester.enterText(find.byType(TextField).at(1), 'changed-model');
    await tapVisible(find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.text('低（low）').last);
    await tester.pumpAndSettle();
    await tapVisible(find.text('取消'));
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text(aiMiniMaxModel), findsOneWidget);
    expect(find.text('高（high）'), findsOneWidget);
    expect(find.text('清除 Key'), findsNothing);
    await tapVisible(find.text('编辑配置'));
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    await tapVisible(find.text('保存'));
    expect(find.text('清除 MiniMax 的 Key？'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')),
    );
    await tester.pumpAndSettle();
    expect(controller.config?.apiKey, 'fake-key-1234');
    expect(tester.takeException(), isNull);
  });

  testWidgets('删除星号后保存清除且无需连接测试，未保存过 Key 的空表单禁止保存', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller =
        _ClearController()
          ..config = const AiProviderConfig(
            baseUrl: aiMiniMaxBaseUrl,
            modelId: aiMiniMaxModel,
            hint: '1234',
            statusLabel: '已保存',
            apiKey: 'fake-key-1234',
          );
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(390, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AssistantSettingsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    expect(find.text('清除 Key'), findsNothing);
    await tester.tap(find.text('编辑配置'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      '********',
    );
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    final save = tester.widget<AssistantPrimaryButton>(
      find.byType(AssistantPrimaryButton),
    );
    expect(save.onPressed, isNotNull);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('清除 MiniMax 的 Key？'), findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    expect(controller.cleared, [AiProvider.minimax]);
    expect(controller.config, isNull);
    expect(
      tester
          .widget<AssistantPrimaryButton>(find.byType(AssistantPrimaryButton))
          .onPressed,
      isNull,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      isEmpty,
    );
  });

  testWidgets('配置页按原型展示，关闭动画中不再使用已释放的输入框', (tester) async {
    final controller = AiAssistantController(
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
      client: AiClient(
        post: (_, __, ___) async => const AiHttpResponse(200, '{}'),
      ),
    );
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder:
                        (_) => AssistantSettingsScreen(controller: controller),
                  ),
                );
              },
              child: const Text('打开配置'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('连接你的 AI 服务'), findsOneWidget);
    expect(find.text('牙宝'), findsOneWidget);
    expect(find.text('小狗'), findsOneWidget);
    expect(find.text('小龙'), findsOneWidget);
    expect(find.text('小蛇'), findsOneWidget);
    expect(find.text('小羊'), findsOneWidget);
    expect(find.textContaining('保存位置'), findsOneWidget);
    expect(find.text('DeepSeek'), findsOneWidget);
    expect(find.text('MiniMax'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    // 模型和推理强度直接可见，服务地址仍在高级区。
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('默认模型'), findsOneWidget);
    expect(find.text('推理强度'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'secret-key');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    // 有未保存内容：先确认放弃。
    expect(find.text('放弃修改？'), findsOneWidget);
    await tester.tap(find.text('放弃'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('打开配置'), findsOneWidget);
  });

  testWidgets('悬浮按钮没有蓝色底板', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Stack(children: [AssistantFab(onOpen: () {})])),
      ),
    );
    await tester.pump();

    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(AssistantFab),
        matching: find.byType(Material),
      ),
    );
    expect(material.type, MaterialType.transparency);
    expect(material.color, isNot(const Color(0xFF1A73E8)));
  });

  testWidgets('必须测试成功才能保存；改动后失效；切换服务商自动带出地址和模型', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final sent = <Uri>[];
    final payloads = <String>[];
    final controller = AiAssistantController(
      cipher: AiKeyCipher(MemoryDeviceKeyStore()),
      client: AiClient(
        post: (uri, headers, body) async {
          sent.add(uri);
          payloads.add(body);
          return const AiHttpResponse(
            200,
            '{"choices":[{"message":{"content":"ok"}}]}',
          );
        },
      ),
    );
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AssistantSettingsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    AssistantPrimaryButton save() => tester.widget<AssistantPrimaryButton>(
      find.byType(AssistantPrimaryButton),
    );
    expect(save().onPressed, isNull);

    await tester.tap(find.text('MiniMax'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('高级：服务地址'));
    await tester.tap(find.text('高级：服务地址'));
    await tester.pumpAndSettle();
    expect(find.text('https://api.minimax.cn/v1'), findsOneWidget);
    expect(find.text('MiniMax-M3.1-Flash'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'mm-key');
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(
      sent.single.toString(),
      'https://api.minimax.cn/v1/chat/completions',
    );
    expect(save().onPressed, isNotNull);

    // 推理档位变化也必须重新测试，并实际传给服务商。
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高（high）').last);
    await tester.pumpAndSettle();
    expect(save().onPressed, isNull);
    await tester.ensureVisible(find.text('测试连接'));
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(save().onPressed, isNotNull);
    expect(payloads.last, contains('"reasoning_effort":"high"'));

    // 测试后改了模型：测试结果失效。
    await tester.enterText(find.byType(TextField).at(1), 'MiniMax-M3');
    await tester.pumpAndSettle();
    expect(save().onPressed, isNull);
  });
}
