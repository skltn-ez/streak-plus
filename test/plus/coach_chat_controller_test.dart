import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/coach/data/coach_context.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_report.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/services/plus/coach_client.dart';
import 'package:streak/services/plus/secure_key_store.dart';

import '../support/app_harness.dart';

/// In-memory [SecureKeyStore] — no platform channel in tests.
class _MemoryKeyStore extends SecureKeyStore {
  _MemoryKeyStore() : super();

  final map = <String, String>{};

  @override
  Future<String?> readKey(String providerId) async => map[providerId];

  @override
  Future<void> writeKey(String providerId, String key) async {
    map[providerId] = key;
  }

  @override
  Future<void> deleteKey(String providerId) async {
    map.remove(providerId);
  }
}

/// Scriptable [CoachClient]: each `chat` call pops the next queued
/// outcome — a [String] reply text, a [CoachReply], or an [Exception]
/// to throw. Records every request's message list.
class _FakeCoachClient extends CoachClient {
  _FakeCoachClient() : super(baseUrl: 'https://fake.test/v1', model: 'm', apiKey: () => 'k');

  final queue = <Object>[];
  final requests = <List<CoachMessage>>[];

  /// When set, the next chat call streams [deltas] through onDelta and
  /// then awaits this completer for the final reply.
  Completer<CoachReply>? hold;
  List<String> holdDeltas = const [];

  @override
  Future<CoachReply> chat({
    required List<CoachMessage> messages,
    bool stream = true,
    void Function(String delta)? onDelta,
  }) {
    requests.add(List.of(messages));
    final h = hold;
    if (h != null) {
      for (final d in holdDeltas) {
        onDelta?.call(d);
      }
      return h.future;
    }
    if (queue.isEmpty) return Future.value(const CoachReply(text: 'ok'));
    final next = queue.removeAt(0);
    if (next is Exception) return Future.error(next);
    if (next is CoachReply) return Future.value(next);
    return Future.value(CoachReply(text: next as String));
  }
}

CoachProvider _activeProvider() => CoachProvider.create(
      name: 'TestProv',
      baseUrl: 'https://fake.test/v1',
      model: 'm',
    ).copyWith(isActive: true);

/// Seeds an active provider + coach settings, then returns the loaded
/// controller. [disclosed] controls the §9.7 disclosure timestamp.
Future<CoachProvidersController> _seedProviders({
  bool provider = true,
  bool disclosed = true,
  bool shareSpending = false,
}) async {
  if (provider) {
    await LocalStore.writeCoachProvider(_activeProvider());
  }
  await LocalStore.writeCoachSettings(CoachSettings(
    coachName: 'Sage',
    shareSpendingWithCoach: shareSpending,
    disclosureAcceptedAt: disclosed ? 1000 : null,
    updatedAt: 1000,
  ));
  return CoachProvidersController(keyStore: _MemoryKeyStore());
}

/// Fixed "today" so localDate assertions are deterministic.
final _today = DateTime(2025, 6, 10);
String get _todayKey => fuelDayKey(_today);

CoachChatController _controller(
  CoachProvidersController providers,
  _FakeCoachClient fake, {
  FuelController? fuel,
  CoachContextInput Function()? inputBuilder,
  bool persist = true,
}) =>
    CoachChatController(
      providers: providers,
      fuel: fuel,
      clientFor: (_) async => fake,
      today: () => _today,
      inputBuilder: inputBuilder ?? () => const CoachContextInput(),
      persist: persist,
    );

String _replyJson(Object? suggestions) => jsonEncode({
      'schema_version': 1,
      'message': 'Here is my reply.',
      'suggestions': suggestions,
    });

void main() {
  useEmptyStore();

  group('send', () {
    test('happy path: user + assistant messages stored and persisted',
        () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('Hello there');
      final controller = _controller(providers, fake);

      expect(await controller.send('hi'), isTrue);
      expect(controller.messages, hasLength(2));
      expect(controller.messages[0].isUser, isTrue);
      expect(controller.messages[0].content, 'hi');
      expect(controller.messages[0].localDate, _todayKey);
      expect(controller.messages[1].isAssistant, isTrue);
      expect(controller.messages[1].content, 'Hello there');
      expect(controller.streamingText, isNull);
      expect(controller.isSending, isFalse);

      // Persisted to the plus_coach_messages box.
      final stored = LocalStore.readCoachMessages();
      expect(stored, hasLength(2));
      expect(stored.map((m) => m.role), containsAll(['user', 'assistant']));
    });

    test('empty text and no provider send nothing', () async {
      final providers = await _seedProviders(provider: false);
      final controller = _controller(providers, _FakeCoachClient());
      expect(await controller.send('   '), isFalse);
      expect(await controller.send('hi'), isFalse);
      expect(controller.messages, isEmpty);
      expect(controller.hasProvider, isFalse);
    });

    test('disclosure gate: first send blocked until accepted', () async {
      final providers = await _seedProviders(disclosed: false);
      final fake = _FakeCoachClient();
      final controller = _controller(providers, fake);

      expect(await controller.send('hi'), isFalse);
      expect(controller.awaitingDisclosure, isTrue);
      // The user message is NOT appended before disclosure.
      expect(controller.messages, isEmpty);
      expect(fake.requests, isEmpty);

      await controller.acceptDisclosure();
      expect(controller.awaitingDisclosure, isFalse);
      expect(await controller.send('hi'), isTrue);
      expect(controller.messages, hasLength(2));
      // Timestamp recorded once.
      expect(
        LocalStore.readCoachSettings()!.disclosureAcceptedAt,
        isNotNull,
      );
    });

    test('sheet screen key lands in the context JSON', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('ok');
      final controller = _controller(providers, fake);

      await controller.send('from the wallet tab', screen: 'wallet');
      final system = fake.requests.single.first;
      expect(system.role, 'system');
      expect(system.content, contains('"current_screen":"wallet"'));
      expect(system.content, contains('Wallet'));
    });

    test('provider error stores an error turn; retry replaces it',
        () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()
        ..queue.addAll([
          const CoachException(CoachErrorKind.rateLimited, statusCode: 429),
          'recovered',
        ]);
      final controller = _controller(providers, fake);

      expect(await controller.send('hi'), isTrue);
      expect(controller.lastErrorKind, 'rateLimited');
      expect(controller.lastErrorStatus, 429);
      var last = controller.messages.last;
      expect(last.isAssistant, isTrue);
      expect(last.errorKind, 'rateLimited');
      expect(last.errorStatus, 429);

      await controller.retry();
      expect(controller.messages, hasLength(2)); // error turn removed
      last = controller.messages.last;
      expect(last.content, 'recovered');
      expect(last.errorKind, isNull);
      expect(controller.lastErrorKind, isNull);
      // Two requests total: original + retry (no duplicate user message).
      expect(fake.requests, hasLength(2));
    });

    test('stop keeps partial text marked incomplete', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()
        ..hold = Completer<CoachReply>()
        ..holdDeltas = ['partial ', 'text'];
      final controller = _controller(providers, fake);

      final sending = controller.send('hi');
      // Poll until the dispatch is genuinely in flight — the async gap
      // count varies under parallel-suite load.
      for (var i = 0;
          i < 200 && controller.streamingText != 'partial text';
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(controller.isSending, isTrue);
      expect(controller.streamingText, 'partial text');

      controller.stop();
      fake.hold!.complete(const CoachReply(text: 'full reply ignored'));
      expect(await sending, isTrue);

      final last = controller.messages.last;
      expect(last.incomplete, isTrue);
      expect(last.content, 'partial text');
      expect(controller.isSending, isFalse);
    });

    test('suggestion reply stores pending card; accept writes tomorrow\'s target',
        () async {
      final providers = await _seedProviders();
      final fuel = FuelController();
      final todayKey = fuelDayKey(AppClock.today());
      await fuel.addTarget(
        effectiveFrom: todayKey,
        calories: 2000,
        proteinG: 150,
        carbsG: 200,
        fatG: 65,
      );
      final fake = _FakeCoachClient()
        ..queue.add(_replyJson([
          {'type': 'target_change', 'title': 'Bump', 'calories': 2100},
        ]));
      final controller = _controller(providers, fake, fuel: fuel);

      await controller.send('suggest something');
      final assistant = controller.messages.last;
      expect(assistant.suggestions, hasLength(1));
      expect(assistant.suggestions.single['state'], 'pending');
      expect(assistant.suggestions.single['calories'], 2100);

      final targetsBefore = fuel.targets.length;
      expect(await controller.acceptSuggestion(assistant, 0), isTrue);
      expect(fuel.targets, hasLength(targetsBefore + 1));
      // Append-only: effective TOMORROW (controller's fake today + 1).
      final tomorrow = DateTime(_today.year, _today.month, _today.day + 1);
      final tomorrowKey = fuelDayKey(tomorrow);
      final added = fuel.targets.firstWhere((t) => t.effectiveFrom == tomorrowKey);
      expect(added.calories, 2100);
      // Unspecified macros fill from the target in effect.
      expect(added.proteinG, 150);
      expect(added.carbsG, 200);
      expect(added.fatG, 65);

      // State persisted on the message — a second accept is refused.
      final stored = LocalStore.coachMessage(assistant.id)!;
      expect(stored.suggestions.single['state'], 'accepted');
      expect(await controller.acceptSuggestion(stored, 0), isFalse);
    });

    test('decline marks the suggestion without touching targets', () async {
      final providers = await _seedProviders();
      final fuel = FuelController();
      await fuel.addTarget(
        effectiveFrom: fuelDayKey(AppClock.today()),
        calories: 2000,
        proteinG: 150,
        carbsG: 200,
        fatG: 65,
      );
      final fake = _FakeCoachClient()
        ..queue.add(_replyJson([
          {'type': 'target_change', 'proteinG': 160},
        ]));
      final controller = _controller(providers, fake, fuel: fuel);

      await controller.send('hi');
      final assistant = controller.messages.last;
      final before = fuel.targets.length;
      await controller.declineSuggestion(assistant, 0);
      expect(fuel.targets, hasLength(before));
      final stored = LocalStore.coachMessage(assistant.id)!;
      expect(stored.suggestions.single['state'], 'declined');
    });

    test('clearHistory wipes messages but keeps reports', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('hi there');
      final controller = _controller(providers, fake);
      await controller.send('one');
      await controller.clearHistory();
      expect(controller.messages, isEmpty);
      expect(LocalStore.readCoachMessages(), isEmpty);
    });

    test('ephemeral controller (persist: false) writes nothing', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('sheet reply');
      final controller = _controller(providers, fake, persist: false);
      await controller.send('hi');
      expect(controller.messages, hasLength(2));
      expect(LocalStore.readCoachMessages(), isEmpty);
    });

    test('messages reload from the store on a fresh controller', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('stored reply');
      await _controller(providers, fake).send('hi');

      final reloaded = _controller(providers, _FakeCoachClient());
      expect(reloaded.messages, hasLength(2));
      expect(reloaded.messages.last.content, 'stored reply');
    });
  });

  group('daily briefing', () {
    test('generates, caches for the day, survives a second tap', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('Briefing: good week.');
      final controller = _controller(providers, fake);

      // Rendering never generates — only the explicit call does.
      expect(controller.briefingFor(_todayKey), isNull);
      await controller.generateBriefing();

      final report = controller.briefingFor(_todayKey);
      expect(report, isNotNull);
      expect(report!.kind, CoachReport.kindDailyBriefing);
      expect(report.content, 'Briefing: good week.');
      expect(report.providerName, 'TestProv');
      expect(report.contextFingerprint, isNotEmpty);
      expect(controller.isBriefingStale(report), isFalse);
      // Persisted.
      expect(LocalStore.readCoachReports(), hasLength(1));

      // A second generation stores a NEWER report; briefingFor picks it.
      fake.queue.add('Briefing v2');
      await controller.generateBriefing();
      expect(controller.reports, hasLength(2));
      expect(controller.briefingFor(_todayKey)!.content, 'Briefing v2');
    });

    test('fingerprint staleness tracks the context input', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('b');
      var unit = 'kg';
      final controller = _controller(
        providers,
        fake,
        inputBuilder: () => CoachContextInput(weightUnit: unit),
      );
      await controller.generateBriefing();
      final report = controller.briefingFor(_todayKey)!;
      expect(controller.isBriefingStale(report), isFalse);

      unit = 'lb';
      expect(controller.isBriefingStale(report), isTrue);
    });

    test('provider error keeps the last good report and sets briefingError',
        () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()
        ..queue.add('good briefing')
        ..queue.add(const CoachException(CoachErrorKind.offline));
      final controller = _controller(providers, fake);

      await controller.generateBriefing();
      expect(controller.briefingError, isNull);
      await controller.generateBriefing();
      expect(controller.briefingError, 'offline');
      expect(controller.briefingFor(_todayKey)!.content, 'good briefing');
    });

    test('no provider → briefingError, no request', () async {
      final providers = await _seedProviders(provider: false);
      final fake = _FakeCoachClient();
      final controller = _controller(providers, fake);
      await controller.generateBriefing();
      expect(controller.briefingError, 'no_provider');
      expect(fake.requests, isEmpty);
    });

    test('briefing also respects the disclosure gate', () async {
      final providers = await _seedProviders(disclosed: false);
      final fake = _FakeCoachClient();
      final controller = _controller(providers, fake);
      await controller.generateBriefing();
      expect(controller.awaitingDisclosure, isTrue);
      expect(fake.requests, isEmpty);
      expect(controller.reports, isEmpty);
    });

    test('report reloads from the store', () async {
      final providers = await _seedProviders();
      final fake = _FakeCoachClient()..queue.add('cached');
      await _controller(providers, fake).generateBriefing();
      final reloaded = _controller(providers, _FakeCoachClient());
      expect(reloaded.briefingFor(_todayKey)!.content, 'cached');
    });
  });
}
