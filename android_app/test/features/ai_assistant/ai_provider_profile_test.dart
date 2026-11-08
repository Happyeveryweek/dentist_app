import 'dart:convert';

import 'package:dentist_app/features/ai_assistant/services/ai_client.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _body(String model, {bool schema = true}) =>
    buildResponsesBody(
      model: model,
      instructions: '识别',
      userText: '看图',
      images: const [AiImagePart(mimeType: 'image/jpeg', base64Data: 'QUJD')],
      schema:
          schema
              ? const {
                'type': 'object',
                'properties': {
                  'ok': {'type': 'boolean'},
                },
              }
              : null,
    );

void main() {
  test('各服务商按选择发送推理强度，默认行为保留', () {
    for (final provider in AiProvider.values) {
      final base =
          provider == AiProvider.custom
              ? 'https://example.com/v1'
              : aiPresetOf(provider).baseUrl;
      for (final effort in aiReasoningEffortsFor(provider)) {
        final chat = buildChatBody(
          _body('custom-vision-model'),
          uri: chatCompletionsUri(base),
          thinking: true,
          reasoningEffort: effort,
        );
        expect(chat['model'], 'custom-vision-model');
        expect(chat['reasoning_effort'], effort);
        if (provider == AiProvider.deepseek) {
          expect(chat['thinking'], {
            'type': effort == 'none' ? 'disabled' : 'enabled',
          });
        } else if (provider == AiProvider.minimax || effort == 'minimal') {
          expect(chat.containsKey('thinking'), isFalse);
        }
      }
    }
    expect(
      () => buildChatBody(
        _body(aiMiniMaxModel),
        uri: chatCompletionsUri(aiMiniMaxBaseUrl),
        reasoningEffort: 'none',
      ),
      throwsA(isA<AiCallException>()),
    );
    expect(
      adaptRequestBody(
        Uri.parse('https://example.com/v1/responses'),
        _body('vision'),
        reasoningEffort: 'high',
      )['reasoning'],
      {'effort': 'high'},
    );
  });

  test('普通和流式请求都使用选定强度，Responses 回退也保留', () async {
    final sent = <Map<String, dynamic>>[];
    final client = AiClient(
      post: (_, __, body) async {
        sent.add(jsonDecode(body) as Map<String, dynamic>);
        return const AiHttpResponse(
          200,
          '{"choices":[{"message":{"content":"ok"}}],"output_text":"ok"}',
        );
      },
    );
    for (final base in [
      aiDefaultBaseUrl,
      aiMiniMaxBaseUrl,
      aiDoubaoBaseUrl,
      'https://example.com/v1',
      'https://example.com/v1/responses',
    ]) {
      await client.respond(
        apiKey: 'test-key',
        baseUrl: base,
        body: _body('selected-model'),
        reasoningEffort: 'high',
      );
      await client.respondStreaming(
        apiKey: 'test-key',
        baseUrl: base,
        body: _body('selected-model'),
        reasoningEffort: 'high',
        thinking: false,
      );
    }
    for (final body in sent) {
      expect(body['model'], 'selected-model');
      expect(
        body['reasoning_effort'] ?? (body['reasoning'] as Map?)?['effort'],
        'high',
      );
    }
  });

  test('服务商识别与预设', () {
    expect(aiProviderOf('https://api.deepseek.com'), AiProvider.deepseek);
    expect(aiProviderOf(aiMiniMaxBaseUrl), AiProvider.minimax);
    expect(aiProviderOf(aiDoubaoBaseUrl), AiProvider.doubao);
    expect(aiProviderOf('https://example.com/v1'), AiProvider.custom);
    expect(providerNameFor(aiMiniMaxBaseUrl), 'minimax');
    expect(providerNameFor(aiDoubaoBaseUrl), 'doubao');
    expect(aiPresetOf(AiProvider.minimax).modelId, 'MiniMax-M3.1-Flash');
    expect(aiPresetOf(AiProvider.doubao).modelId, aiDoubaoModel);
    expect(
      chatCompletionsUri(aiMiniMaxBaseUrl).toString(),
      'https://api.minimax.cn/v1/chat/completions',
    );
    expect(
      chatCompletionsUri(aiDoubaoBaseUrl).toString(),
      'https://ark.cn-beijing.volces.com/api/v3/chat/completions',
    );
    expect(usesChatCompletions(aiMiniMaxBaseUrl), isTrue);
    expect(usesChatCompletions(aiDoubaoBaseUrl), isTrue);
    expect(usesChatCompletions('https://example.com/v1'), isTrue);
  });

  test(
    'MiniMax 默认低推理：无 thinking、reasoning_effort=low、无 response_format，图片 data URL',
    () {
      final uri = chatCompletionsUri(aiMiniMaxBaseUrl);
      final chat = buildChatBody(
        _body(aiMiniMaxModel),
        uri: uri,
        thinking: true,
      );
      expect(chat.containsKey('thinking'), isFalse);
      expect(chat['reasoning_effort'], 'low');
      expect(chat.containsKey('response_format'), isFalse);
      final user = (chat['messages'] as List).last as Map;
      final parts = user['content'] as List;
      expect(
        parts,
        contains(
          equals({
            'type': 'image_url',
            'image_url': {'url': 'data:image/jpeg;base64,QUJD'},
          }),
        ),
      );
      final system = (chat['messages'] as List).first as Map;
      expect(system['content'], contains('JSON Schema'));
    },
  );

  test('DeepSeek 默认开启低推理并保留 response_format，手选关闭仍生效', () {
    final uri = chatCompletionsUri(aiDefaultBaseUrl);
    final chat = buildChatBody(_body(aiDefaultModel), uri: uri);
    expect(chat['thinking'], {'type': 'enabled'});
    expect(chat['response_format'], {'type': 'json_object'});
    expect(chat['reasoning_effort'], 'low');
    final disabled = buildChatBody(
      _body(aiDefaultModel),
      uri: uri,
      reasoningEffort: 'none',
    );
    expect(disabled['thinking'], {'type': 'disabled'});
    expect(disabled['reasoning_effort'], 'none');
  });

  test('DeepSeek 和 MiniMax 默认普通与流式调用均发送 low，手选 medium 不覆盖', () async {
    final sent = <Map<String, dynamic>>[];
    final client = AiClient(
      post: (_, __, body) async {
        sent.add(jsonDecode(body) as Map<String, dynamic>);
        return const AiHttpResponse(
          200,
          '{"choices":[{"message":{"content":"ok"}}]}',
        );
      },
    );
    for (final base in [aiDefaultBaseUrl, aiMiniMaxBaseUrl]) {
      await client.respond(
        apiKey: 'fake-key',
        baseUrl: base,
        body: _body('vision'),
      );
      await client.respondStreaming(
        apiKey: 'fake-key',
        baseUrl: base,
        body: _body('vision'),
      );
    }
    expect(sent, hasLength(4));
    expect(sent.map((body) => body['reasoning_effort']), everyElement('low'));
    expect(aiReasoningDefaultLabel(AiProvider.deepseek), '默认（低推理，low）');
    expect(aiReasoningDefaultLabel(AiProvider.minimax), '默认（低推理，low）');
    await client.respond(
      apiKey: 'fake-key',
      baseUrl: aiMiniMaxBaseUrl,
      body: _body(aiMiniMaxModel),
      reasoningEffort: 'medium',
    );
    expect(sent.last['reasoning_effort'], 'medium');
  });

  test(
    '豆包请求：默认无 thinking、reasoning_effort=minimal + response_format，图片 data URL',
    () {
      expect(aiDoubaoEnableThinking, isFalse);
      final uri = chatCompletionsUri(aiDoubaoBaseUrl);
      final chat = buildChatBody(
        _body(aiDoubaoModel),
        uri: uri,
        thinking: false,
      );
      expect(chat.containsKey('thinking'), isFalse);
      expect(chat['reasoning_effort'], aiDoubaoDisableReasoningEffort);
      expect(chat['response_format'], {'type': 'json_object'});
      expect(chat['model'], aiDoubaoModel);
      final user = (chat['messages'] as List).last as Map;
      final parts = user['content'] as List;
      expect(
        parts,
        contains(
          equals({
            'type': 'image_url',
            'image_url': {'url': 'data:image/jpeg;base64,QUJD'},
          }),
        ),
      );
    },
  );

  test('MiniMax/豆包 300 秒，DeepSeek 仍是 180 秒', () {
    const base = Duration(seconds: 180);
    expect(aiTimeoutFor(aiMiniMaxBaseUrl, base), const Duration(seconds: 300));
    expect(aiTimeoutFor(aiDoubaoBaseUrl, base), const Duration(seconds: 300));
    expect(aiTimeoutFor(aiDefaultBaseUrl, base), base);
  });

  test('方舟/OpenAI 错误体解析成可读说明', () {
    expect(
      openAiStyleError({
        'error': {
          'code': 'InvalidParameter',
          'message': 'model does not exist',
          'type': 'invalid_request_error',
        },
      }, httpStatus: 400),
      allOf(
        contains('HTTP 400'),
        contains('InvalidParameter'),
        contains('model does not exist'),
      ),
    );
    expect(
      openAiStyleError({
        'code': 'AccountOverdueError',
        'message': '欠费',
      }, httpStatus: 403),
      allOf(
        contains('HTTP 403'),
        contains('AccountOverdueError'),
        contains('欠费'),
      ),
    );
    expect(openAiStyleError({'choices': []}), isNull);
  });

  test('豆包 HTTP 错误展示 code/message，超时带主机与上限', () async {
    late Uri sent;
    final client = AiClient(
      post: (uri, headers, body) async {
        sent = uri;
        return const AiHttpResponse(
          400,
          '{"error":{"code":"InvalidEndpointOrModel.NotFound","message":"The model or endpoint does not exist","type":"Not Found"}}',
        );
      },
    );
    await expectLater(
      client.respond(
        apiKey: 'ark-key',
        baseUrl: aiDoubaoBaseUrl,
        body: _body(aiDoubaoModel),
      ),
      throwsA(
        isA<AiCallException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('HTTP 400'),
            contains('InvalidEndpointOrModel.NotFound'),
            contains('does not exist'),
          ),
        ),
      ),
    );
    expect(
      sent.toString(),
      'https://ark.cn-beijing.volces.com/api/v3/chat/completions',
    );

    await expectLater(
      AiClient(timeout: const Duration(milliseconds: 30), post: null).respond(
        apiKey: 'ark-key',
        baseUrl: 'https://example.invalid/v1',
        body: _body('m'),
      ),
      throwsA(
        isA<AiCallException>().having(
          (e) => e.message,
          'message',
          anyOf(
            contains('超时'),
            contains('连接'),
            contains('网络'),
            contains('TLS'),
          ),
        ),
      ),
    );
  });

  test('base_resp 错误转成中文说明（HTTP 200 也要识别）', () async {
    expect(
      miniMaxError({
        'base_resp': {'status_code': 0},
      }),
      isNull,
    );
    expect(
      miniMaxError({
        'base_resp': {'status_code': 1004, 'status_msg': 'login fail'},
      }),
      contains('API Key 无效'),
    );
    expect(
      miniMaxError({
        'base_resp': {'status_code': 1008},
      }),
      contains('余额不足'),
    );
    expect(
      miniMaxError({
        'base_resp': {'status_code': 2013},
      }),
      contains('参数错误'),
    );
    late Uri sent;
    late Map<String, Object?> payload;
    final client = AiClient(
      post: (uri, headers, body) async {
        sent = uri;
        payload = jsonDecode(body) as Map<String, Object?>;
        return const AiHttpResponse(
          200,
          '{"choices":[],"base_resp":{"status_code":1008,"status_msg":"insufficient balance"}}',
        );
      },
    );
    await expectLater(
      client.respond(
        apiKey: 'k',
        baseUrl: aiMiniMaxBaseUrl,
        body: _body(aiMiniMaxModel),
      ),
      throwsA(
        isA<AiCallException>().having(
          (e) => e.message,
          'message',
          contains('余额不足'),
        ),
      ),
    );
    expect(sent.toString(), 'https://api.minimax.cn/v1/chat/completions');
    expect(payload['model'], aiMiniMaxModel);
    final ok = await AiClient(
      post:
          (_, __, ___) async => const AiHttpResponse(
            200,
            '{"choices":[{"message":{"content":"{\\"ok\\":true}","reasoning_content":"想"}}],"base_resp":{"status_code":0}}',
          ),
    ).respond(
      apiKey: 'k',
      baseUrl: aiMiniMaxBaseUrl,
      body: _body(aiMiniMaxModel),
    );
    expect(ok['output_text'], '{"ok":true}');
  });
}
