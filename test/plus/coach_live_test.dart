// plus: live LLM integration tests — NOT part of the normal suite.
//
// These hit a real OpenAI-compatible endpoint and are only meaningful
// when the owner provides a disposable test provider via environment:
//
//   STREAKPLUS_LLM_BASE   e.g. https://api.example.com/v1
//   STREAKPLUS_LLM_MODEL  e.g. gpt-4o-mini
//   STREAKPLUS_LLM_KEY    the API key
//
// Run with:  flutter test --tags live test/plus/coach_live_test.dart
//
// Without the env vars every test skips itself, so a plain
// `flutter test` never needs the key and never touches the network.
//
// RULES (also in AGENTS.md): the key must never be written to any file,
// fixture, log, report or commit message, and never printed (mask as
// sk-...last4). Keep live calls minimal — a few short requests per run —
// to stay inside the free quota.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/coach/data/coach_suggestion.dart';
import 'package:streak/features/coach/prompts/system_prompt_v1.dart';
import 'package:streak/services/plus/coach_client.dart';
import 'package:test_api/hooks.dart' show TestHandle;

String? get _base => Platform.environment['STREAKPLUS_LLM_BASE'];
String? get _model => Platform.environment['STREAKPLUS_LLM_MODEL'];
String? get _key => Platform.environment['STREAKPLUS_LLM_KEY'];

bool get _configured =>
    _base != null && _base!.isNotEmpty && _model != null && _key != null;

const _skipReason =
    'live LLM test — set STREAKPLUS_LLM_BASE/_MODEL/_KEY to run';

CoachClient _client() => CoachClient(
      baseUrl: _base!,
      model: _model!,
      apiKey: () => _key,
      chatTimeout: const Duration(minutes: 2),
      testTimeout: const Duration(seconds: 45),
    );

// plus: live-request pacing — ~10 s between calls so a run stays well
// inside free-tier quotas. On 429 the request waits once (honouring the
// server's Retry-After, capped at 60 s) and retries exactly once; a
// second 429 marks the test skipped as "rate-limited" instead of failed.
const _pace = Duration(seconds: 10);
const _maxRetryWait = Duration(seconds: 60);
const _defaultRetryWait = Duration(seconds: 30);

class _RateLimited implements Exception {
  const _RateLimited();
}

DateTime? _lastRequestAt;

Future<void> _gap() async {
  final last = _lastRequestAt;
  if (last != null) {
    final wait = _pace - DateTime.now().difference(last);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }
  _lastRequestAt = DateTime.now();
}

Future<T> _request<T>(Future<T> Function() call) async {
  await _gap();
  Duration? retryAfter;
  try {
    return await call();
  } on CoachException catch (e) {
    if (e.kind != CoachErrorKind.rateLimited) rethrow;
    retryAfter = e.retryAfter;
  }
  var wait = retryAfter ?? _defaultRetryWait;
  if (wait > _maxRetryWait) wait = _maxRetryWait;
  await Future<void>.delayed(wait);
  await _gap();
  try {
    return await call();
  } on CoachException catch (e) {
    if (e.kind == CoachErrorKind.rateLimited) {
      TestHandle.current.markSkipped('rate-limited');
      throw const _RateLimited();
    }
    rethrow;
  }
}

/// Runs a live test body; a persistent 429 surfaces as a skip, not a
/// failure.
Future<void> _liveTest(Future<void> Function() body) async {
  try {
    await body();
  } on _RateLimited {
    // Already marked skipped via TestHandle.current.markSkipped.
  }
}

void main() {
  // Cheap sanity: all three vars must be present together.
  test('env config is complete or fully absent', () {
    final present = [_base, _model, _key].where((v) => v != null).length;
    expect(present == 3 || present == 0, isTrue,
        reason: 'set all three STREAKPLUS_LLM_* vars or none');
  });

  group('live provider', () {
    test(
      'testConnection succeeds against the real endpoint',
      () => _liveTest(() async {
        final client = _client();
        await _request(client.testConnection);
      }),
      tags: 'live',
      skip: !_configured ? _skipReason : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'chat round-trip returns a non-empty reply',
      () => _liveTest(() async {
        final reply = await _request(() => _client().chat(
              messages: const [
                CoachMessage(
                    role: 'user', content: 'Reply with one short word.'),
              ],
              stream: false,
            ));
        expect(reply.text.trim(), isNotEmpty);
        expect(reply.incomplete, isFalse);
        }),
      tags: 'live',
      skip: !_configured ? _skipReason : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'streaming delivers deltas and a complete reply',
      () => _liveTest(() async {
        final deltas = <String>[];
        final reply = await _request(() => _client().chat(
              messages: const [
                CoachMessage(
                    role: 'user',
                    content: 'Count from 1 to 5, one per line.'),
              ],
              onDelta: deltas.add,
            ));
        expect(deltas, isNotEmpty);
        expect(deltas.join(), reply.text);
        expect(reply.text.trim(), isNotEmpty);
        }),
      tags: 'live',
      skip: !_configured ? _skipReason : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'coach JSON envelope parses through parseCoachJson',
      () => _liveTest(() async {
        // The real system prompt + a trivial question: the model must
        // honour the {"schema_version":1,...} output contract and the
        // production parser must accept it.
        final reply = await _request(() => _client().chat(
              messages: [
                CoachMessage(
                  role: 'system',
                  content: buildSystemPromptV1(coachName: 'Coach'),
                ),
                const CoachMessage(
                  role: 'user',
                  content: 'In one sentence, what is a calorie?',
                ),
              ],
              stream: false,
            ));
        final parsed = parseCoachJson(reply.text);
        switch (parsed) {
          case CoachAssistantReply(:final message):
            expect(message.trim(), isNotEmpty);
          case CoachPlainMessage(:final text):
            // The parser's contract fallback is acceptable only if the
            // model clearly did not follow the JSON contract at all —
            // a schema_version/message shape failure is a real defect.
            fail('model did not produce a v1 JSON envelope: '
                '${text.length > 200 ? '${text.substring(0, 200)}…' : text}');
        }
        }),
      tags: 'live',
      skip: !_configured ? _skipReason : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
