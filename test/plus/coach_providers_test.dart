import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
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

const _secret = 'sk-live-SECRET-999';

/// Every box LocalStore opens — used to prove the API key never lands in
/// Hive. Box names mirror the private constants in local_store.dart.
const _boxNames = [
  'habits',
  'settings',
  'categories',
  'notes',
  'focus',
  'todos',
  'todo_tags',
  'plus_profile',
  'plus_weights',
  'plus_targets',
  'plus_foods',
  'plus_meals',
  'plus_food_log_days',
  'plus_water',
  'plus_wallet_txns',
  'plus_wallet_cat_prefs',
  'plus_wallet_settings',
  'plus_coach_providers',
  'plus_coach_settings',
  // plus: phase 4 coach (lane U)
  'plus_coach_messages',
  'plus_coach_reports',
];

void _expectNoSecretAnywhere(String secret) {
  for (final name in _boxNames) {
    final box = Hive.box(name);
    for (final key in box.keys) {
      final value = box.get(key);
      expect(
        '$value',
        isNot(contains(secret)),
        reason: 'secret leaked into box $name key $key',
      );
    }
  }
}

void main() {
  useEmptyStore();

  group('validateCoachProvider', () {
    test('accepts https and local http', () {
      expect(
        validateCoachProvider(
            name: 'n', baseUrl: 'https://api.example.com/v1', model: 'm'),
        isNull,
      );
      for (final host in ['localhost', '127.0.0.1', '10.0.2.2']) {
        expect(
          validateCoachProvider(
              name: 'n', baseUrl: 'http://$host:8080/v1', model: 'm'),
          isNull,
          reason: host,
        );
      }
    });

    test('rejects remote http, bad schemes and credentials', () {
      expect(
        validateCoachProvider(
            name: 'n', baseUrl: 'http://api.example.com/v1', model: 'm'),
        CoachProviderError.httpsOnly,
      );
      expect(
        validateCoachProvider(
            name: 'n', baseUrl: 'ftp://api.example.com', model: 'm'),
        CoachProviderError.badUrl,
      );
      expect(
        validateCoachProvider(
            name: 'n',
            baseUrl: 'https://user:pw@api.example.com/v1',
            model: 'm'),
        CoachProviderError.badUrl,
      );
      expect(
        validateCoachProvider(name: ' ', baseUrl: 'https://x.com', model: 'm'),
        CoachProviderError.nameRequired,
      );
      expect(
        validateCoachProvider(name: 'n', baseUrl: 'https://x.com', model: ''),
        CoachProviderError.modelRequired,
      );
    });
  });

  group('CoachProvidersController', () {
    test('addProvider stores record + secure key; first is auto-active',
        () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);

      final provider = await controller.addProvider(
        name: 'OpenRouter',
        baseUrl: 'https://openrouter.ai/api/v1/',
        model: 'openai/gpt-4o-mini',
        apiKey: '  $_secret  ',
      );

      expect(provider.isActive, isTrue);
      expect(provider.baseUrl, 'https://openrouter.ai/api/v1');
      expect(keys.map[provider.id], _secret);
      expect(LocalStore.coachProvider(provider.id)?.name, 'OpenRouter');
      expect(controller.activeProvider?.id, provider.id);
      _expectNoSecretAnywhere(_secret);
    });

    test('setActiveProvider keeps exactly one active', () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);
      final a = await controller.addProvider(
        name: 'A',
        baseUrl: 'https://a.example.com/v1',
        model: 'm1',
        apiKey: 'key-a',
      );
      final b = await controller.addProvider(
        name: 'B',
        baseUrl: 'https://b.example.com/v1',
        model: 'm2',
        apiKey: 'key-b',
      );
      expect(b.isActive, isFalse);

      await controller.setActiveProvider(b.id);
      expect(controller.activeProvider?.id, b.id);
      expect(
        controller.providers.where((p) => p.isActive),
        hasLength(1),
      );
      expect(LocalStore.coachProvider(a.id)!.isActive, isFalse);
      expect(LocalStore.coachProvider(b.id)!.isActive, isTrue);

      // Deactivating all is allowed (null id).
      await controller.setActiveProvider(null);
      expect(controller.activeProvider, isNull);
      expect(
        controller.providers.where((p) => p.isActive),
        isEmpty,
      );
    });

    test('updateProvider edits fields; blank key keeps the stored one',
        () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);
      final provider = await controller.addProvider(
        name: 'A',
        baseUrl: 'https://a.example.com/v1',
        model: 'm1',
        apiKey: _secret,
      );

      await controller.updateProvider(
        provider.id,
        name: 'Renamed',
        model: 'm2',
        apiKey: '   ',
      );
      final updated = LocalStore.coachProvider(provider.id)!;
      expect(updated.name, 'Renamed');
      expect(updated.model, 'm2');
      expect(updated.baseUrl, 'https://a.example.com/v1');
      expect(keys.map[provider.id], _secret);

      await controller.updateProvider(provider.id, apiKey: 'new-key');
      expect(keys.map[provider.id], 'new-key');
      _expectNoSecretAnywhere(_secret);
      _expectNoSecretAnywhere('new-key');
    });

    test('invalid input throws ArgumentError', () async {
      final controller = CoachProvidersController(keyStore: _MemoryKeyStore());
      await expectLater(
        controller.addProvider(
          name: 'A',
          baseUrl: 'http://remote.example.com',
          model: 'm',
          apiKey: 'k',
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        controller.addProvider(
          name: 'A',
          baseUrl: 'https://a.example.com',
          model: 'm',
          apiKey: '  ',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('deleteProvider removes the Hive row AND the secure key', () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);
      final provider = await controller.addProvider(
        name: 'A',
        baseUrl: 'https://a.example.com/v1',
        model: 'm',
        apiKey: _secret,
      );
      await controller.deleteProvider(provider.id);
      expect(controller.providers, isEmpty);
      expect(LocalStore.coachProvider(provider.id), isNull);
      expect(keys.map[provider.id], isNull);
      _expectNoSecretAnywhere(_secret);
    });

    test('clientFor is null without a key, configured with one', () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);
      final provider = await controller.addProvider(
        name: 'A',
        baseUrl: 'https://a.example.com/v1',
        model: 'm-x',
        apiKey: _secret,
      );
      final client = await controller.clientFor(provider);
      expect(client, isNotNull);
      expect(client!.model, 'm-x');

      // Simulate a synced provider record whose key never arrived.
      final orphan = CoachProvider(
        id: 'orphan-1',
        name: 'Orphan',
        baseUrl: 'https://o.example.com/v1',
        model: 'm',
      );
      await LocalStore.writeCoachProvider(orphan);
      controller.reload();
      expect(await controller.clientFor(orphan), isNull);
      // Key still not cached anywhere.
      _expectNoSecretAnywhere(_secret);
    });

    test('clientFor caches one client per provider; reload rebuilds',
        () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);
      final provider = await controller.addProvider(
        name: 'A',
        baseUrl: 'https://a.example.com/v1',
        model: 'm-x',
        apiKey: _secret,
      );

      // Same provider → same client (no per-send http.Client leak).
      final first = await controller.clientFor(provider);
      final second = await controller.clientFor(provider);
      expect(identical(first, second), isTrue);

      // reload() drops the cache → the next call builds a fresh client.
      controller.reload();
      final third = await controller.clientFor(provider);
      expect(identical(first, third), isFalse);
    });
  });

  group('coach settings', () {
    test('defaults are honest: Coach / empty / off / no disclosure', () {
      final controller = CoachProvidersController(keyStore: _MemoryKeyStore());
      final settings = controller.coachSettings;
      expect(settings.coachName, 'Coach');
      expect(settings.personality, '');
      expect(settings.shareSpendingWithCoach, isFalse);
      expect(settings.disclosureAcceptedAt, isNull);
    });

    test('saveCoachSettings persists and survives reload', () async {
      final keys = _MemoryKeyStore();
      final controller = CoachProvidersController(keyStore: keys);
      await controller.saveCoachSettings(
        coachName: 'Sage',
        personality: 'Be brief',
        shareSpendingWithCoach: true,
      );
      expect(controller.coachSettings.coachName, 'Sage');
      expect(LocalStore.readCoachSettings()!.shareSpendingWithCoach, isTrue);

      controller.reload();
      expect(controller.coachSettings.coachName, 'Sage');
      expect(controller.coachSettings.personality, 'Be brief');
    });

    test('empty name falls back to Coach; long personality rejected',
        () async {
      final controller = CoachProvidersController(keyStore: _MemoryKeyStore());
      await controller.updateCoachName('   ');
      expect(controller.coachSettings.coachName, 'Coach');
      await expectLater(
        controller.saveCoachSettings(personality: 'x' * 201),
        throwsA(isA<ArgumentError>()),
      );
      await controller.saveCoachSettings(personality: 'x' * 200);
      expect(controller.coachSettings.personality.length, 200);
    });

    test('markDisclosureAccepted stamps once', () async {
      final controller = CoachProvidersController(keyStore: _MemoryKeyStore());
      await controller.markDisclosureAccepted();
      final first = controller.coachSettings.disclosureAcceptedAt;
      expect(first, isNotNull);
      await controller.markDisclosureAccepted();
      expect(controller.coachSettings.disclosureAcceptedAt, first);
    });

    test('section toggles default ON except spending; persist + reload',
        () async {
      final controller = CoachProvidersController(keyStore: _MemoryKeyStore());
      var s = controller.coachSettings;
      expect(s.shareHabitsWithCoach, isTrue);
      expect(s.shareTodosWithCoach, isTrue);
      expect(s.shareCalendarWithCoach, isTrue);
      expect(s.shareFocusWithCoach, isTrue);
      expect(s.shareSpendingWithCoach, isFalse);

      await controller.setShareTodos(false);
      await controller.setShareCalendar(false);
      await controller.setShareFocus(false);
      await controller.setShareHabits(false);
      await controller.setShareSpending(true);
      controller.reload();
      s = controller.coachSettings;
      expect(s.shareTodosWithCoach, isFalse);
      expect(s.shareCalendarWithCoach, isFalse);
      expect(s.shareFocusWithCoach, isFalse);
      expect(s.shareHabitsWithCoach, isFalse);
      expect(s.shareSpendingWithCoach, isTrue);
      expect(
        LocalStore.readCoachSettings()!.shareTodosWithCoach,
        isFalse,
      );

      // Stored maps missing the new keys (pre-expansion installs)
      // default every section ON.
      final legacy = CoachSettings.fromMap(const {'coachName': 'Old'});
      expect(legacy.shareTodosWithCoach, isTrue);
      expect(legacy.shareHabitsWithCoach, isTrue);
      expect(legacy.shareCalendarWithCoach, isTrue);
      expect(legacy.shareFocusWithCoach, isTrue);
    });
  });

  group('CoachProvider model', () {
    test('toMap/fromMap round-trips; malformed records throw', () {
      final provider = CoachProvider.create(
        name: 'A',
        baseUrl: 'https://a.example.com/v1/',
        model: 'm',
      ).copyWith(isActive: true);
      final back = CoachProvider.fromMap(provider.toMap());
      expect(back.id, provider.id);
      expect(back.name, 'A');
      expect(back.baseUrl, 'https://a.example.com/v1');
      expect(back.model, 'm');
      expect(back.isActive, isTrue);

      expect(
        () => CoachProvider.fromMap({'id': 'x'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => CoachProvider.fromMap({'name': 'n', 'model': 'm'}),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
