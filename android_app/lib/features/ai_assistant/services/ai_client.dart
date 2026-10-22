import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ai_responses.dart';

class AiHttpResponse {
  const AiHttpResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

typedef AiPoster =
    Future<AiHttpResponse> Function(
      Uri uri,
      Map<String, String> headers,
      String body,
    );

/// 统一的模型客户端：
/// - DeepSeek 以及 baseUrl 以 /chat/completions 结尾的 OpenAI 兼容服务走 Chat Completions；
/// - 其他（xAI 等）保持 Responses API。
/// 调用方始终传 Responses 风格的 body，返回值统一带 output_text，便于 extractOutputText 读取。
class AiClient {
  AiClient({this.post, this.timeout = const Duration(seconds: 180)});

  final AiPoster? post;
  final Duration timeout;

  Future<Map<String, Object?>> respond({
    required String apiKey,
    required String baseUrl,
    required Map<String, Object?> body,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw AiCallException('还没有可用的 API Key，不能识别或提问。');
    }
    final chat = usesChatCompletions(baseUrl);
    final uri = chat ? chatCompletionsUri(baseUrl) : responsesUri(baseUrl);
    final payload =
        chat ? buildChatBody(body, uri: uri) : adaptRequestBody(uri, body);
    final encoded = jsonEncode(payload);
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $key',
    };
    final started = DateTime.now();
    debugPrint('[AI] POST $uri model=${payload['model']} chat=$chat');
    final injectedPost = post;
    final response =
        injectedPost != null
            ? await injectedPost(uri, headers, encoded)
            : await _defaultPost(
              uri,
              headers,
              encoded,
              aiTimeoutFor(baseUrl, timeout),
            );
    debugPrint(
      '[AI] <- ${response.statusCode} ${response.body.length}B '
      '${DateTime.now().difference(started).inMilliseconds}ms',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiCallException(
        _friendly(response.body) ??
            'AI 服务请求失败（HTTP ${response.statusCode}）：'
                '${_snippet(response.body, key)}。没有写入数据。',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw AiCallException(
        'AI 服务返回的不是 JSON（HTTP ${response.statusCode}）：'
        '${_snippet(response.body, key)}。没有写入数据。',
      );
    }
    if (decoded is! Map) {
      throw AiCallException('AI 服务没有返回可读取的结果。没有写入数据。');
    }
    final map = decoded.map((name, value) => MapEntry(name.toString(), value));
    return chat ? normalizeChatResponse(map) : map;
  }

  /// 流式调用（仅 Chat Completions 路径）。thinking=true 时开启 DeepSeek 思考模式，
  /// 思考内容通过 onReasoning 增量回调，最终答案通过 onContent 增量回调。
  /// 非 Chat 路径退回普通 respond()。返回值同样带 output_text，另有 reasoning_content。
  Future<Map<String, Object?>> respondStreaming({
    required String apiKey,
    required String baseUrl,
    required Map<String, Object?> body,
    bool thinking = true,
    void Function(String delta)? onReasoning,
    void Function(String delta)? onContent,
  }) async {
    if (!usesChatCompletions(baseUrl)) {
      return respond(apiKey: apiKey, baseUrl: baseUrl, body: body);
    }
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw AiCallException('还没有可用的 API Key，不能识别或提问。');
    }
    final uri = chatCompletionsUri(baseUrl);
    final payload = buildChatBody(
      body,
      uri: uri,
      thinking: thinking,
      stream: true,
    );
    final timeout = aiTimeoutFor(baseUrl, this.timeout);
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      'Authorization': 'Bearer $key',
    };
    final started = DateTime.now();
    debugPrint(
      '[AI] POST(stream) $uri model=${payload['model']} thinking=$thinking',
    );
    final reasoning = StringBuffer();
    final content = StringBuffer();
    void handleLine(String line) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('data:')) return;
      final data = trimmed.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') return;
      final Object? chunk;
      try {
        chunk = jsonDecode(data);
      } on FormatException {
        return;
      }
      if (chunk is! Map) return;
      final failure = miniMaxError(chunk);
      if (failure != null) throw AiCallException(failure);
      if (chunk['error'] != null) {
        throw AiCallException('AI 服务返回错误：${jsonEncode(chunk['error'])}');
      }
      final choices = chunk['choices'];
      if (choices is! List || choices.isEmpty || choices.first is! Map) return;
      final delta = (choices.first as Map)['delta'];
      if (delta is! Map) return;
      final r = delta['reasoning_content'];
      if (r is String && r.isNotEmpty) {
        reasoning.write(r);
        onReasoning?.call(r);
      }
      final c = delta['content'];
      if (c is String && c.isNotEmpty) {
        content.write(c);
        onContent?.call(c);
      }
    }

    final injected = post;
    if (injected != null) {
      final response = await injected(uri, headers, jsonEncode(payload));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AiCallException(
          'AI 服务请求失败（HTTP ${response.statusCode}）：'
          '${_snippet(response.body, key)}。没有写入数据。',
        );
      }
      if (response.body.contains('data:')) {
        for (final line in const LineSplitter().convert(response.body)) {
          handleLine(line);
        }
      } else {
        final Object? decoded;
        try {
          decoded = jsonDecode(response.body);
        } on FormatException {
          throw AiCallException(
            'AI 服务返回的不是 JSON：${_snippet(response.body, key)}',
          );
        }
        if (decoded is! Map) {
          throw AiCallException('AI 服务没有返回可读取的结果。没有写入数据。');
        }
        return normalizeChatResponse(
          decoded.map((name, value) => MapEntry(name.toString(), value)),
        );
      }
    } else {
      final client =
          HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final request = await client.postUrl(uri).timeout(timeout);
        headers.forEach(request.headers.set);
        request.add(utf8.encode(jsonEncode(payload)));
        final response = await request.close().timeout(timeout);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          final text = await response
              .transform(utf8.decoder)
              .join()
              .timeout(timeout);
          throw AiCallException(
            'AI 服务请求失败（HTTP ${response.statusCode}）：'
            '${_snippet(text, key)}。没有写入数据。',
          );
        }
        await for (final line in response
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(timeout)) {
          handleLine(line);
        }
      } on TimeoutException {
        throw AiCallException('等待 AI 服务响应超时，请重试；已有操作请以同步回执为准。');
      } on HandshakeException catch (error) {
        throw AiCallException('与 AI 服务的 TLS 握手失败：${error.message}。没有写入数据。');
      } on SocketException catch (error) {
        throw AiCallException('连接 AI 服务失败：${error.message}。没有写入数据。');
      } on HttpException catch (error) {
        throw AiCallException('AI 服务连接中断：${error.message}。没有写入数据。');
      } on IOException catch (error) {
        throw AiCallException('AI 服务网络错误：$error。没有写入数据。');
      } on ArgumentError catch (error) {
        throw AiCallException('AI 服务地址无效（$uri）：${error.message}');
      } finally {
        client.close();
      }
    }
    debugPrint(
      '[AI] <- stream done reasoning=${reasoning.length} content=${content.length} '
      '${DateTime.now().difference(started).inMilliseconds}ms',
    );
    return {
      'output_text': content.toString(),
      'reasoning_content': reasoning.toString(),
    };
  }

  static String? _friendly(String body) {
    try {
      return miniMaxError(jsonDecode(body));
    } on FormatException {
      return null;
    }
  }

  static String _snippet(String body, String key) {
    var text = body.replaceAll(key, '****').replaceAll(RegExp(r'\s+'), ' ');
    if (text.length > 300) text = '${text.substring(0, 300)}…';
    return text.isEmpty ? '（空响应）' : text;
  }

  Future<AiHttpResponse> _defaultPost(
    Uri uri,
    Map<String, String> headers,
    String body, [
    Duration? limit,
  ]) async {
    final timeout = limit ?? this.timeout;
    final client =
        HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.postUrl(uri).timeout(timeout);
      headers.forEach(request.headers.set);
      request.add(utf8.encode(body));
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      return AiHttpResponse(response.statusCode, text);
    } on TimeoutException {
      throw AiCallException('等待 AI 服务响应超时，请重试；已有操作请以同步回执为准。');
    } on HandshakeException catch (error) {
      throw AiCallException('与 AI 服务的 TLS 握手失败：${error.message}。没有写入数据。');
    } on SocketException catch (error) {
      throw AiCallException('连接 AI 服务失败：${error.message}。没有写入数据。');
    } on HttpException catch (error) {
      throw AiCallException('AI 服务连接中断：${error.message}。没有写入数据。');
    } on IOException catch (error) {
      throw AiCallException('AI 服务网络错误：$error。没有写入数据。');
    } on ArgumentError catch (error) {
      throw AiCallException('AI 服务地址无效（$uri）：${error.message}');
    } finally {
      client.close();
    }
  }
}
