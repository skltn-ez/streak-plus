import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:streak/features/coach/data/coach_provider.dart';

/// One chat message sent to an OpenAI-compatible `/chat/completions`.
/// [role] is 'system' | 'user' | 'assistant' (the provider validates the
/// rest); [content] is plain text.
class CoachMessage {
  const CoachMessage({required this.role, required this.content});

  final String role;
  final String content;

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

/// Result of [CoachClient.chat].
///
/// [text] is the authoritative full reply — when the stream died mid-way
/// and the non-stream fallback also failed, [text] holds the partial
/// content and [incomplete] is true (the UI marks it and offers retry).
/// [incomplete] is also true when the stream ended without the `[DONE]`
/// sentinel (the provider may have truncated the reply).
class CoachReply {
  const CoachReply({required this.text, this.incomplete = false});

  final String text;
  final bool incomplete;
}

/// Failure categories mapped to the `plus_coach_err_*` l10n strings by the
/// UI. Carries ONLY the HTTP status code — never the API key, request or
/// response body (providers can echo secrets back).
enum CoachErrorKind {
  unreachable,
  offline,
  keyRejected,
  badUrl,
  rateLimited,
  timeout,
  generic,
}

class CoachException implements Exception {
  const CoachException(this.kind, {this.statusCode, this.retryAfter});

  final CoachErrorKind kind;
  final int? statusCode;

  /// plus: parsed `Retry-After` response header (429 and other
  /// retryable statuses) — lets callers back off politely. Null when
  /// the server did not send a usable value.
  final Duration? retryAfter;

  @override
  String toString() =>
      'CoachException(${kind.name}${statusCode == null ? '' : ', $statusCode'}'
      '${retryAfter == null ? '' : ', retryAfter ${retryAfter!.inSeconds}s'})';
}

/// OpenAI-compatible chat client for AI-coach providers (Streak+ phase 4,
/// docs/plus/phase-coach.md §1/§5).
///
/// Pure Dart over an injectable [http.Client] — Lane U uses [chat] for
/// both the Coach segment and the daily briefing (same endpoint, different
/// message lists), and [testConnection] for the provider editor.
///
/// Streaming API choice: [chat] returns a `Future<CoachReply>` rather than
/// a `Stream<String>`. Live deltas are delivered through the optional
/// `onDelta` callback while SSE chunks arrive; the returned reply is
/// authoritative for the final text (a mid-stream failure falls back to
/// one non-stream POST whose full text replaces whatever partial deltas
/// were already shown). This keeps one code path for chat, briefing and
/// "stop + partial" without the UI juggling two result types. "Stop" is
/// client-side: the caller simply ignores later deltas — there is no
/// server-side abort in v1.
///
/// Error contract: every network/HTTP failure is a [CoachException]
/// (or [StateError] when the provider has no key stored — a config bug,
/// not a network error). [SocketException] maps to `offline`; TLS and
/// other client failures map to `unreachable`. Timeouts are ~60 s total
/// for [chat] and ~15 s for [testConnection].
class CoachClient {
  CoachClient({
    required String baseUrl,
    required String? Function() apiKey,
    required this.model,
    http.Client? client,
    this.chatTimeout = const Duration(seconds: 60),
    this.testTimeout = const Duration(seconds: 15),
  })  : _baseUrl = normalizeCoachBaseUrl(baseUrl),
        _apiKey = apiKey,
        _client = client ?? http.Client();

  final String _baseUrl;
  final String? Function() _apiKey;
  final http.Client _client;

  /// Model id sent in every request body.
  final String model;

  /// Total budget for one [chat] call (stream + fallback included).
  final Duration chatTimeout;

  /// Budget for [testConnection].
  final Duration testTimeout;

  /// Releases the underlying [http.Client]'s connection pool. The owning
  /// `CoachProvidersController` caches one client per provider and closes
  /// it on provider delete/edit/reload/dispose — a closed client must
  /// not be reused (audit S1: one client per message used to leak a pool
  /// to GC on every send).
  void close() => _client.close();

  Uri get _endpoint => Uri.parse('$_baseUrl/chat/completions');

  String get _key {
    final key = _apiKey();
    if (key == null || key.trim().isEmpty) {
      // Config bug — the provider record exists but its secure-store key
      // does not. Never includes the key itself.
      throw StateError('coach provider has no API key');
    }
    return key;
  }

  Map<String, dynamic> _body({
    required List<CoachMessage> messages,
    required bool stream,
    int? maxTokens,
  }) =>
      {
        'model': model,
        'messages': [for (final m in messages) m.toJson()],
        'stream': stream,
        if (maxTokens != null) 'max_tokens': maxTokens,
      };

  http.Request _request(Map<String, dynamic> body, {required bool stream}) {
    // _key may throw StateError — evaluated before the try in _post so it
    // is never swallowed into a generic CoachException.
    return http.Request('POST', _endpoint)
      ..headers.addAll({
        'Authorization': 'Bearer $_key',
        'Content-Type': 'application/json',
        'Accept': stream ? 'text/event-stream' : 'application/json',
      })
      ..body = jsonEncode(body);
  }

  /// Sends one POST and returns the raw streamed response. HTTP status is
  /// checked by the caller; transport errors become [CoachException]s.
  Future<http.StreamedResponse> _post(
    Map<String, dynamic> body, {
    required bool stream,
  }) async {
    final request = _request(body, stream: stream);
    try {
      return await _client.send(request);
    } catch (e) {
      throw _asCoachException(e);
    }
  }

  void _checkStatus(http.StreamedResponse response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _statusError(response.statusCode, response.headers);
    }
  }

  /// Sends one chat request.
  ///
  /// With [stream] true (default) the request asks for SSE; deltas are
  /// reported through [onDelta] as they arrive. On any stream failure —
  /// non-SSE response, connection drop — the client falls back to ONE
  /// non-stream POST: a failure before any content arrived falls back
  /// cleanly; a mid-stream failure keeps the partial text with
  /// `incomplete: true` when the fallback also fails, or returns the
  /// fallback's full text when it succeeds.
  ///
  /// With [stream] false a single non-stream POST is made.
  Future<CoachReply> chat({
    required List<CoachMessage> messages,
    bool stream = true,
    void Function(String delta)? onDelta,
  }) {
    final run = stream
        ? _chatStreamed(messages, onDelta)
        : _chatOnce(messages, stream: false);
    return run.timeout(
      chatTimeout,
      onTimeout: () => throw const CoachException(CoachErrorKind.timeout),
    );
  }

  /// `POST {base}/chat/completions` with `max_tokens: 1` and a 'hi' ping —
  /// any 2xx is success (phase-coach §1); the body is not parsed.
  /// ~[testTimeout] budget.
  Future<void> testConnection() {
    return _ping().timeout(
      testTimeout,
      onTimeout: () => throw const CoachException(CoachErrorKind.timeout),
    );
  }

  Future<void> _ping() async {
    final response = await _post(
      _body(
        messages: const [CoachMessage(role: 'user', content: 'hi')],
        stream: false,
        maxTokens: 1,
      ),
      stream: false,
    );
    _checkStatus(response);
  }

  // ---------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------

  /// One non-stream chat completion. Also the universal fallback.
  Future<CoachReply> _chatOnce(
    List<CoachMessage> messages, {
    required bool stream,
    int? maxTokens,
  }) async {
    final response = await _post(
      _body(messages: messages, stream: stream, maxTokens: maxTokens),
      stream: stream,
    );
    _checkStatus(response);
    final raw = await response.stream.bytesToString();
    final text = _completionText(raw);
    if (text != null) return CoachReply(text: text);
    throw const CoachException(CoachErrorKind.generic);
  }

  Future<CoachReply> _chatStreamed(
    List<CoachMessage> messages,
    void Function(String delta)? onDelta,
  ) async {
    final response = await _post(
      _body(messages: messages, stream: true),
      stream: true,
    );
    _checkStatus(response);

    // A server that ignored `stream: true` answers with a JSON body —
    // parse it directly instead of spending a second request.
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';
    if (contentType.contains('json')) {
      final raw = await response.stream.bytesToString();
      final text = _completionText(raw);
      if (text != null) return CoachReply(text: text);
      return _chatOnce(messages, stream: false);
    }

    final text = StringBuffer();
    var sawDone = false;
    try {
      await for (final line in response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data == '[DONE]') {
          sawDone = true;
          break;
        }
        final delta = _deltaContent(data);
        if (delta != null) {
          text.write(delta);
          onDelta?.call(delta);
        }
      }
    } catch (_) {
      // Mid-stream failure: before any content → clean fallback; with
      // partial content → one fallback attempt, else keep the partial.
      final partial = text.toString();
      if (partial.isEmpty) {
        return _chatOnce(messages, stream: false);
      }
      try {
        return await _chatOnce(messages, stream: false);
      } catch (_) {
        return CoachReply(text: partial, incomplete: true);
      }
    }

    final full = text.toString();
    if (full.isEmpty && !sawDone) {
      // Closed without SSE data or [DONE] — treat like a non-SSE answer.
      return _chatOnce(messages, stream: false);
    }
    return CoachReply(text: full, incomplete: !sawDone);
  }

  /// Extracts `choices[0].message.content` (or `choices[0].delta.content`)
  /// from a decoded chat-completion payload; null when absent/malformed.
  static String? _completionText(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['choices'] is! List) return null;
      final choices = json['choices'] as List;
      if (choices.isEmpty || choices.first is! Map) return null;
      final choice = choices.first as Map;
      final message = choice['message'];
      final delta = choice['delta'];
      final content = message is Map
          ? message['content']
          : delta is Map
              ? delta['content']
              : null;
      return content is String ? content : null;
    } catch (_) {
      return null;
    }
  }

  /// Extracts `choices[0].delta.content` from one SSE `data:` payload.
  static String? _deltaContent(String data) {
    try {
      final json = jsonDecode(data);
      if (json is! Map || json['choices'] is! List) return null;
      final choices = json['choices'] as List;
      if (choices.isEmpty || choices.first is! Map) return null;
      final delta = (choices.first as Map)['delta'];
      final content = delta is Map ? delta['content'] : null;
      return content is String && content.isNotEmpty ? content : null;
    } catch (_) {
      return null;
    }
  }

  // plus: Retry-After is either delay-seconds or an HTTP-date.
  static Duration? _retryAfter(Map<String, String> headers) {
    final raw = headers['retry-after']?.trim();
    if (raw == null || raw.isEmpty) return null;
    final seconds = int.tryParse(raw);
    if (seconds != null) {
      return Duration(seconds: seconds < 0 ? 0 : seconds);
    }
    final date = DateTime.tryParse(raw);
    if (date != null) {
      final wait = date.difference(DateTime.now());
      return wait.isNegative ? Duration.zero : wait;
    }
    return null;
  }

  CoachException _statusError(
          int statusCode, Map<String, String> headers) =>
      switch (statusCode) {
        401 || 403 => CoachException(CoachErrorKind.keyRejected,
            statusCode: statusCode),
        404 => CoachException(CoachErrorKind.badUrl, statusCode: statusCode),
        429 => CoachException(CoachErrorKind.rateLimited,
            statusCode: statusCode,
            retryAfter: _retryAfter(headers)),
        _ => CoachException(CoachErrorKind.generic, statusCode: statusCode),
      };

  CoachException _asCoachException(Object error) {
    if (error is CoachException) return error;
    if (error is TimeoutException) {
      return const CoachException(CoachErrorKind.timeout);
    }
    if (error is SocketException) {
      return const CoachException(CoachErrorKind.offline);
    }
    if (error is http.ClientException ||
        error is HandshakeException ||
        error is TlsException) {
      return const CoachException(CoachErrorKind.unreachable);
    }
    if (error is FormatException || error is ArgumentError) {
      return const CoachException(CoachErrorKind.badUrl);
    }
    return const CoachException(CoachErrorKind.generic);
  }
}
