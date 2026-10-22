import 'dart:math';
import 'dart:typed_data';

import 'package:dentist_app/features/ai_assistant/services/ai_key_cipher.dart';
import 'package:dentist_app/features/ai_assistant/services/recognition_document.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_client.dart';
import 'package:dentist_app/features/ai_assistant/services/ai_responses.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('请求体按 Responses API 关闭存储，并用 json_schema 而不是聊天 response_format', () {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    final body = buildResponsesBody(
      model: aiDefaultModel,
      instructions: '只抽取纸表',
      userText: '请识别',
      images: const [AiImagePart(mimeType: 'image/png', base64Data: png)],
      schema: paperSchema(),
    );
    expect(body['model'], 'deepseek-flash');
    expect(body['store'], isFalse);
    expect(body.containsKey('response_format'), isFalse);
    final format = (body['text']! as Map)['format'] as Map;
    expect(format['type'], 'json_schema');
    expect(format['strict'], isTrue);
    final input = body['input'] as List;
    final user = input[1] as Map;
    final content = user['content'] as List;
    expect(content.first, {
      'type': 'input_image',
      'image_url': 'data:image/png;base64,$png',
      'detail': 'high',
    });
    expect((content[1] as Map)['type'], 'input_text');
  });

  test('没有 Key 时不发请求，失败响应也不回显 Key', () async {
    var calls = 0;
    final client = AiClient(
      post: (uri, headers, body) async {
        calls += 1;
        expect(uri.toString(), 'https://api.deepseek.com/chat/completions');
        expect(headers['Authorization'], 'Bearer secret-value');
        return const AiHttpResponse(401, '{"error":"secret-value"}');
      },
    );
    expect(
      () => client.respond(
        apiKey: '  ',
        baseUrl: aiDefaultBaseUrl,
        body: const {},
      ),
      throwsA(isA<AiCallException>()),
    );
    expect(calls, 0);
    try {
      await client.respond(
        apiKey: 'secret-value',
        baseUrl: aiDefaultBaseUrl,
        body: const {'store': false},
      );
      fail('应当拒绝 401');
    } on AiCallException catch (error) {
      expect(error.message, isNot(contains('secret-value')));
      expect(error.message, contains('401'));
    }
  });

  test('本机密钥可以解开密文，别的设备密钥和过短 Key 不会泄露原文', () async {
    final cipher = AiKeyCipher(MemoryDeviceKeyStore(), random: Random(1));
    final seal = await cipher.seal('sk-test-key-1234');
    expect(seal.hint, '1234');
    expect(seal.ciphertext, isNot(contains('sk-test')));
    expect(await cipher.open(seal), 'sk-test-key-1234');
    expect((await cipher.seal('short')).hint, isNull);
    final other = AiKeyCipher(MemoryDeviceKeyStore()..value = Uint8List(32));
    expect(() => other.open(seal), throwsA(isA<AiKeyException>()));
    expect(
      () => AiKeyCipher(MemoryDeviceKeyStore()).open(seal),
      throwsA(isA<AiKeyException>()),
    );
  });

  test('模型返回 SQL 或无法识别的查询结构时不进入查库', () {
    expect(
      () => parseRecognition({'sql': 'delete from patients', 'rows': []}),
      throwsA(isA<RecognitionParseException>()),
    );
    expect(
      querySpecFromModel({
        'statement': 'select 1',
        'kind': 'query',
        'subject': 'patient',
      }),
      isNull,
    );
    expect(querySpecFromModel({'kind': 'query', 'subject': 'users'}), isNull);
    final accepted = querySpecFromModel({
      'kind': 'query',
      'subject': 'patient',
      'patientName': '王测试',
    });
    expect(accepted?.patientName, '王测试');
  });

  test('损坏的密文和 nonce 返回受控密钥错误', () async {
    final cipher = AiKeyCipher(MemoryDeviceKeyStore());
    final seal = await cipher.seal('fake-key');
    await expectLater(
      cipher.open(
        AiKeySeal(
          ciphertext: seal.ciphertext,
          nonce: 'invalid-base64!',
          hint: null,
        ),
      ),
      throwsA(isA<AiKeyException>()),
    );
    await expectLater(
      cipher.open(
        AiKeySeal(ciphertext: 'invalid-base64!', nonce: seal.nonce, hint: null),
      ),
      throwsA(isA<AiKeyException>()),
    );
  });
}
