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
  test('服务商识别与预设', () {
    expect(aiProviderOf('https://api.deepseek.com'), AiProvider.deepseek);
    expect(aiProviderOf(aiMiniMaxBaseUrl), AiProvider.minimax);
    expect(aiProviderOf('https://example.com/v1'), AiProvider.custom);
    expect(providerNameFor(aiMiniMaxBaseUrl), 'minimax');
    expect(aiPresetOf(AiProvider.minimax).modelId, 'MiniMax-M3.1-Flash');
    expect(
      chatCompletionsUri(aiMiniMaxBaseUrl).toString(),
      'https://api.minimax.cn/v1/chat/completions',
    );
    expect(usesChatCompletions(aiMiniMaxBaseUrl), isTrue);
    expect(usesChatCompletions('https://example.com/v1'), isTrue);
  });

  test(
    'MiniMax 请求：无 thinking、reasoning_effort=medium、无 response_format，图片 data URL',
    () {
      final uri = chatCompletionsUri(aiMiniMaxBaseUrl);
      final chat = buildChatBody(
        _body(aiMiniMaxModel),
        uri: uri,
        thinking: true,
      );
      expect(chat.containsKey('thinking'), isFalse);
      expect(chat['reasoning_effort'], 'medium');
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

  test('DeepSeek 请求保持不变：thinking 开关 + response_format，无 reasoning_effort', () {
    final uri = chatCompletionsUri(aiDefaultBaseUrl);
    final chat = buildChatBody(_body(aiDefaultModel), uri: uri);
    expect(chat['thinking'], {'type': 'disabled'});
    expect(chat['response_format'], {'type': 'json_object'});
    expect(chat.containsKey('reasoning_effort'), isFalse);
  });

  test('MiniMax 识别超时放宽到 300 秒，DeepSeek 仍是 180 秒', () {
    const base = Duration(seconds: 180);
    expect(aiTimeoutFor(aiMiniMaxBaseUrl, base), const Duration(seconds: 300));
    expect(aiTimeoutFor(aiDefaultBaseUrl, base), base);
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
