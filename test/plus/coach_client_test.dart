import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:streak/services/plus/coach_client.dart';

const _key = 'sk-test-secret-123';

CoachClient _client(
  Future<http.Response> Function(http.Request) handler, {
  Duration? chatTimeout,
  Duration? testTimeout,
}) =>
    CoachClient(
      baseUrl: 'https://api.example.com/v1/',
      model: 'test-model',
      apiKey: () => _key,
      client: MockClient(handler),
      chatTimeout: chatTimeout ?? const Duration(seconds: 5),
      testTimeout: testTimeout ?? const Duration(seconds: 5),
    );

String _sse(List<String> deltas) =>
    '${deltas.map((d) => 'data: {"choices":[{"delta":{"content":"$d"}}]}\n\n').join()}data: [DONE]\n\n';

Map<String, dynamic> _decoded(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

void main() {
  group('chat streaming', () {
    test('parses SSE deltas, reports onDelta, sends stream request', () async {
      http.Request? seen;
      final client = _client((request) async {
        seen = request;
        return http.Response(
          _sse(['Hel', 'lo']),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });

      final deltas = <String>[];
      final reply = await client.chat(
        messages: const [CoachMessage(role: 'user', content: 'hi')],
        onDelta: deltas.add,
      );

      expect(reply.text, 'Hello');
      expect(reply.incomplete, isFalse);
      expect(deltas, ['Hel', 'lo']);

      expect(seen!.url.toString(), 'https://api.example.com/v1/chat/completions');
      expect(seen!.headers['authorization'], 'Bearer $_key');
      expect(seen!.headers['accept'], 'text/event-stream');
      final body = _decoded(seen!);
      expect(body['model'], 'test-model');
      expect(body['stream'], isTrue);
      expect((body['messages'] as List).single, {
        'role': 'user',
        'content': 'hi',
      });
    });

    test('non-SSE body falls back to one non-stream POST', () async {
      var calls = 0;
      http.Request? second;
      final client = _client((request) async {
        calls++;
        if (calls == 1) {
          // Server ignored stream:true and answered with plain text.
          return http.Response('garbage', 200,
              headers: {'content-type': 'text/plain'});
        }
        second = request;
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'fallback answer'}}
            ]
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final reply = await client.chat(
        messages: const [CoachMessage(role: 'user', content: 'hi')],
      );

      expect(calls, 2);
      expect(reply.text, 'fallback answer');
      expect(reply.incomplete, isFalse);
      expect(_decoded(second!)['stream'], isFalse);
    });

    test('JSON answer to a stream request is parsed without a second call',
        () async {
      var calls = 0;
      final client = _client((request) async {
        calls++;
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'direct json'}}
            ]
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final reply = await client.chat(
        messages: const [CoachMessage(role: 'user', content: 'hi')],
      );
      expect(calls, 1);
      expect(reply.text, 'direct json');
    });

    test('stream:false makes a single non-stream request', () async {
      var calls = 0;
      http.Request? seen;
      final client = _client((request) async {
        calls++;
        seen = request;
        return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'content': 'once'}}
            ]
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final reply = await client.chat(
        messages: const [CoachMessage(role: 'user', content: 'hi')],
        stream: false,
      );
      expect(calls, 1);
      expect(reply.text, 'once');
      expect(_decoded(seen!)['stream'], isFalse);
      expect(seen!.headers['accept'], 'application/json');
    });

    test('mid-stream drop keeps partial text when fallback also fails',
        () async {
      var calls = 0;
      final client = CoachClient(
        baseUrl: 'https://api.example.com/v1',
        model: 'm',
        apiKey: () => _key,
        chatTimeout: const Duration(seconds: 5),
        client: MockClient.streaming((request, bodyStream) async {
          calls++;
          if (calls == 1) {
            final bytes = utf8.encode(
              'data: {"choices":[{"delta":{"content":"par"}}]}\n\n',
            );
            return http.StreamedResponse(
              Stream<List<int>>.multi((controller) {
                controller.add(bytes);
                controller.addError(const SocketException('reset'));
              }),
              200,
              headers: {'content-type': 'text/event-stream'},
            );
          }
          return http.StreamedResponse(
            Stream.value(utf8.encode('oops')),
            500,
          );
        }),
      );

      final reply = await client.chat(
        messages: const [CoachMessage(role: 'user', content: 'hi')],
      );
      expect(calls, 2);
      expect(reply.text, 'par');
      expect(reply.incomplete, isTrue);
    });
  });

  group('error mapping', () {
    test('401 → keyRejected', () async {
      final client = _client((_) async => http.Response('no', 401));
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(
          isA<CoachException>()
              .having((e) => e.kind, 'kind', CoachErrorKind.keyRejected)
              .having((e) => e.statusCode, 'status', 401),
        ),
      );
    });

    test('403 → keyRejected', () async {
      final client = _client((_) async => http.Response('no', 403));
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.keyRejected)),
      );
    });

    test('404 → badUrl', () async {
      final client = _client((_) async => http.Response('no', 404));
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.badUrl)),
      );
    });

    test('429 → rateLimited', () async {
      final client = _client((_) async => http.Response('no', 429));
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.rateLimited)),
      );
    });

    test('500 → generic with status code', () async {
      final client = _client((_) async => http.Response('no', 500));
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>()
            .having((e) => e.kind, 'kind', CoachErrorKind.generic)
            .having((e) => e.statusCode, 'status', 500)),
      );
    });

    test('SocketException → offline', () async {
      final client = _client((_) async => throw const SocketException('no net'));
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.offline)),
      );
    });

    test('ClientException → unreachable', () async {
      final client = _client(
        (_) async => throw http.ClientException('connection failed'),
      );
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.unreachable)),
      );
    });

    test('hanging request → timeout', () async {
      final client = _client(
        (_) => Completer<http.Response>().future,
        chatTimeout: const Duration(milliseconds: 30),
      );
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.timeout)),
      );
    });

    test('missing key → StateError, never a network call', () async {
      var calls = 0;
      final client = CoachClient(
        baseUrl: 'https://api.example.com/v1',
        model: 'm',
        apiKey: () => null,
        client: MockClient((_) async {
          calls++;
          return http.Response('', 200);
        }),
      );
      await expectLater(
        client.chat(messages: const [CoachMessage(role: 'user', content: 'x')]),
        throwsA(isA<StateError>()),
      );
      expect(calls, 0);
    });

    test('API key never appears in thrown error messages', () async {
      // Even when the server echoes the key back in its body, exceptions
      // carry only the kind + status code.
      final client = _client(
        (_) async => http.Response('bad key $_key', 401),
      );
      try {
        await client.chat(
          messages: const [CoachMessage(role: 'user', content: 'x')],
        );
        fail('expected CoachException');
      } on CoachException catch (e) {
        expect(e.toString(), isNot(contains(_key)));
        expect(e.toString(), isNot(contains('Bearer')));
      }
    });
  });

  group('testConnection', () {
    test('2xx → success; sends max_tokens 1 ping', () async {
      http.Request? seen;
      final client = _client((request) async {
        seen = request;
        return http.Response('{}', 200);
      });
      await client.testConnection();
      final body = _decoded(seen!);
      expect(body['max_tokens'], 1);
      expect(body['stream'], isFalse);
      expect((body['messages'] as List).single, {
        'role': 'user',
        'content': 'hi',
      });
      expect(seen!.headers['authorization'], 'Bearer $_key');
    });

    test('401 → keyRejected', () async {
      final client = _client((_) async => http.Response('no', 401));
      await expectLater(
        client.testConnection(),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.keyRejected)),
      );
    });

    test('timeout → timeout', () async {
      final client = _client(
        (_) => Completer<http.Response>().future,
        testTimeout: const Duration(milliseconds: 30),
      );
      await expectLater(
        client.testConnection(),
        throwsA(isA<CoachException>().having(
            (e) => e.kind, 'kind', CoachErrorKind.timeout)),
      );
    });
  });
}
