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
    String? reasoningEffort,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw AiCallException('还没有可用的 API Key，不能识别或提问。');
    }
    final chat = usesChatCompletions(baseUrl);
    final uri = chat ? chatCompletionsUri(baseUrl) : responsesUri(baseUrl);
    final payload =
        chat
            ? buildChatBody(body, uri: uri, reasoningEffort: reasoningEffort)
            : adaptRequestBody(uri, body, reasoningEffort: reasoningEffort);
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
        _friendly(response.body, statusCode: response.statusCode) ??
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
    String? reasoningEffort,
    void Function(String delta)? onReasoning,
    void Function(String delta)? onContent,
  }) async {
    if (!usesChatCompletions(baseUrl)) {
      return respond(
        apiKey: apiKey,
        baseUrl: baseUrl,
        body: body,
        reasoningEffort: reasoningEffort,
      );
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
      reasoningEffort: reasoningEffort,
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
      final failure = miniMaxError(chunk) ?? openAiStyleError(chunk);
      if (failure != null) throw AiCallException(failure);
      if (chunk['error'] != null) {
        throw AiCallException(
          openAiStyleError(chunk) ??
              'AI 服务返回错误：${jsonEncode(chunk['error'])}',
        );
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
          _friendly(response.body, statusCode: response.statusCode) ??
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
      Object? lastError;
      var done = false;
      for (var attempt = 0; attempt < 2 && !done; attempt++) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 20)
          ..idleTimeout = const Duration(seconds: 30);
        try {
          final request = await client.postUrl(uri).timeout(timeout);
          request.followRedirects = false;
          request.persistentConnection = false;
          headers.forEach((name, value) {
            if (name.toLowerCase() == 'content-length') return;
            request.headers.set(name, value);
          });
          final bytes = utf8.encode(jsonEncode(payload));
          request.contentLength = bytes.length;
          request.add(bytes);
          final response = await request.close().timeout(timeout);
          if (response.statusCode < 200 || response.statusCode >= 300) {
            final text = await response
                .transform(utf8.decoder)
                .join()
                .timeout(timeout);
            throw AiCallException(
              _friendly(text, statusCode: response.statusCode) ??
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
          done = true;
        } on TimeoutException {
          throw AiCallException(
            _timeoutMessage(
              uri: uri,
              elapsed: DateTime.now().difference(started),
              limit: timeout,
              partial:
                  reasoning.isNotEmpty || content.isNotEmpty
                      ? 'reasoning=${reasoning.length}B content=${content.length}B'
                      : '',
              apiKey: key,
            ),
          );
        } on AiCallException {
          rethrow;
        } on HandshakeException catch (error) {
          lastError = error;
          if (attempt == 0 && _isTransientDisconnect(error)) {
            debugPrint('[AI] stream TLS abort, retry once: ${error.message}');
            continue;
          }
          throw AiCallException(_networkFailureMessage(error, uri));
        } on SocketException catch (error) {
          lastError = error;
          if (attempt == 0 && _isTransientDisconnect(error)) {
            debugPrint(
              '[AI] stream socket abort, retry once: ${error.message}',
            );
            continue;
          }
          throw AiCallException(_networkFailureMessage(error, uri));
        } on HttpException catch (error) {
          lastError = error;
          if (attempt == 0 && _isTransientDisconnect(error)) {
            debugPrint('[AI] stream http abort, retry once: ${error.message}');
            continue;
          }
          throw AiCallException(_networkFailureMessage(error, uri));
        } on IOException catch (error) {
          lastError = error;
          if (attempt == 0 && _isTransientDisconnect(error)) {
            debugPrint('[AI] stream io abort, retry once: $error');
            continue;
          }
          throw AiCallException(_networkFailureMessage(error, uri));
        } on ArgumentError catch (error) {
          throw AiCallException('AI 服务地址无效（$uri）：${error.message}');
        } finally {
          client.close(force: true);
        }
      }
      if (!done) {
        throw AiCallException(
          _networkFailureMessage(lastError ?? 'connection abort', uri),
        );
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

  static String? _friendly(String body, {int? statusCode}) {
    try {
      final decoded = jsonDecode(body);
      return miniMaxError(decoded) ??
          openAiStyleError(decoded, httpStatus: statusCode);
    } on FormatException {
      return null;
    }
  }

  static String _snippet(String body, String key) {
    var text = body.replaceAll(key, '****').replaceAll(RegExp(r'\s+'), ' ');
    if (text.length > 300) text = '${text.substring(0, 300)}…';
    return text.isEmpty ? '（空响应）' : text;
  }

  static String _timeoutMessage({
    required Uri uri,
    required Duration elapsed,
    required Duration limit,
    int? statusCode,
    String partial = '',
    String apiKey = '',
  }) {
    final secs = elapsed.inSeconds;
    final limitSecs = limit.inSeconds;
    final host = uri.host;
    final bits = <String>[
      '等待 AI 服务响应超时（已等 ${secs}s，上限 ${limitSecs}s，$host）',
      if (statusCode != null) '已收到 HTTP $statusCode',
    ];
    final trimmed = partial.trim();
    if (trimmed.isNotEmpty) {
      final friendly = _friendly(trimmed, statusCode: statusCode);
      if (friendly != null) {
        return '等待 AI 服务响应超时（已等 ${secs}s，上限 ${limitSecs}s，$host）。$friendly';
      }
      bits.add('已收到片段：${_snippet(trimmed, apiKey)}');
    } else {
      bits.add('服务未返回正文；可能是思考/视觉过慢，或网络中断。请重试');
    }
    bits.add('没有写入数据');
    return '${bits.join('。')}。';
  }

  static bool _isTransientDisconnect(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('connection abort') ||
        text.contains('connection reset') ||
        text.contains('broken pipe') ||
        text.contains('connection closed') ||
        text.contains('software caused') ||
        text.contains('connection prematurely closed');
  }

  static String _networkFailureMessage(Object error, Uri uri) {
    final host = uri.host;
    final detail = error is HttpException
        ? error.message
        : error is SocketException
            ? (error.message.isNotEmpty ? error.message : error.osError?.message ?? error.toString())
            : error.toString();
    final lower = detail.toLowerCase();
    if (_isTransientDisconnect(error) ||
        lower.contains('connection abort') ||
        lower.contains('software caused')) {
      return '连不上 AI 服务（$host）：连接被中断（$detail）。'
          '常见原因：方舟网关拒绝了请求体、网络抖动或大图上传中断。'
          '已自动重试仍失败时请检查 Key / 模型 ID，或稍后再试。没有写入数据。';
    }
    if (error is HandshakeException) {
      return '与 AI 服务的 TLS 握手失败（$host）：$detail。没有写入数据。';
    }
    if (error is SocketException) {
      return '连接 AI 服务失败（$host）：$detail。没有写入数据。';
    }
    if (error is HttpException) {
      return 'AI 服务连接中断（$host）：$detail。没有写入数据。';
    }
    return 'AI 服务网络错误（$host）：$error。没有写入数据。';
  }

  Future<AiHttpResponse> _defaultPost(
    Uri uri,
    Map<String, String> headers,
    String body, [
    Duration? limit,
  ]) async {
    final timeout = limit ?? this.timeout;
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20)
        ..idleTimeout = const Duration(seconds: 30);
      // 方舟等网关对 keep-alive / chunked 偶发 RST；每次新建短连接并带 Content-Length。
      client.autoUncompress = true;
      final started = DateTime.now();
      var partial = '';
      int? statusCode;
      try {
        final request = await client.postUrl(uri).timeout(timeout);
        request.followRedirects = false;
        request.persistentConnection = false;
        headers.forEach((name, value) {
          if (name.toLowerCase() == 'content-length') return;
          request.headers.set(name, value);
        });
        final bytes = utf8.encode(body);
        request.contentLength = bytes.length;
        request.add(bytes);
        final response = await request.close().timeout(timeout);
        statusCode = response.statusCode;
        final buffer = StringBuffer();
        await for (final chunk
            in response.transform(utf8.decoder).timeout(timeout)) {
          buffer.write(chunk);
          partial = buffer.toString();
        }
        return AiHttpResponse(response.statusCode, buffer.toString());
      } on TimeoutException {
        throw AiCallException(
          _timeoutMessage(
            uri: uri,
            elapsed: DateTime.now().difference(started),
            limit: timeout,
            statusCode: statusCode,
            partial: partial,
            apiKey:
                headers['Authorization']?.replaceFirst('Bearer ', '') ?? '',
          ),
        );
      } on HandshakeException catch (error) {
        lastError = error;
        if (attempt == 0 && _isTransientDisconnect(error)) {
          debugPrint('[AI] TLS/handshake abort, retry once: ${error.message}');
          continue;
        }
        throw AiCallException(_networkFailureMessage(error, uri));
      } on SocketException catch (error) {
        lastError = error;
        if (attempt == 0 && _isTransientDisconnect(error)) {
          debugPrint('[AI] socket abort, retry once: ${error.message}');
          continue;
        }
        throw AiCallException(_networkFailureMessage(error, uri));
      } on HttpException catch (error) {
        lastError = error;
        if (attempt == 0 && _isTransientDisconnect(error)) {
          debugPrint('[AI] http abort, retry once: ${error.message}');
          continue;
        }
        throw AiCallException(_networkFailureMessage(error, uri));
      } on IOException catch (error) {
        lastError = error;
        if (attempt == 0 && _isTransientDisconnect(error)) {
          debugPrint('[AI] io abort, retry once: $error');
          continue;
        }
        throw AiCallException(_networkFailureMessage(error, uri));
      } on ArgumentError catch (error) {
        throw AiCallException('AI 服务地址无效（$uri）：${error.message}');
      } finally {
        client.close(force: true);
      }
    }
    throw AiCallException(
      _networkFailureMessage(lastError ?? 'connection abort', uri),
    );
  }

}
