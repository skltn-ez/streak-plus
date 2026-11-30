import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/services/plus/coach_client.dart';
import 'package:streak/services/plus/secure_key_store.dart';

/// Owns the Streak+ AI-coach provider list and coach settings (phase 4,
/// docs/plus/phase-coach.md §1/§2).
///
/// Loads `plus_coach_providers` + `plus_coach_settings` once, exposes them
/// sorted, and writes mutations through [LocalStore] so folder sync and
/// backups see the change stamps. API keys are the exception: they are
/// passed in at save time and stored ONLY via [SecureKeyStore] — never in
/// Hive, controller fields (beyond the call), logs or backups.
///
/// Exactly one provider is active at a time; [setActiveProvider] clears
/// the others before writing.
class CoachProvidersController extends ChangeNotifier {
  CoachProvidersController({SecureKeyStore? keyStore})
      : _keys = keyStore ?? const SecureKeyStore() {
    _providers = LocalStore.readCoachProviders()..sort(_order);
    _settings = LocalStore.readCoachSettings() ?? const CoachSettings();
  }

  final SecureKeyStore _keys;

  late List<CoachProvider> _providers;
  late CoachSettings _settings;

  // ---- state --------------------------------------------------------------

  /// All providers, ordered by createdAt then id.
  List<CoachProvider> get providers => List.unmodifiable(_providers);

  /// The single active provider, or null when none is set / all are off.
  CoachProvider? get activeProvider {
    for (final provider in _providers) {
      if (provider.isActive) return provider;
    }
    return null;
  }

  CoachSettings get coachSettings => _settings;

  // ---- coach settings ------------------------------------------------------

  /// Persists name/personality/share toggles in one write. Empty names
  /// fall back to 'Coach'; personalities over
  /// [maxCoachPersonalityLength] are rejected with [ArgumentError] —
  /// callers validate first via the l10n error keys.
  Future<void> saveCoachSettings({
    String? coachName,
    String? personality,
    bool? shareSpendingWithCoach,
    bool? shareHabitsWithCoach,
    bool? shareTodosWithCoach,
    bool? shareCalendarWithCoach,
    bool? shareFocusWithCoach,
  }) async {
    final name = (coachName ?? _settings.coachName).trim();
    final persona = personality ?? _settings.personality;
    if (persona.length > maxCoachPersonalityLength) {
      throw ArgumentError.value(
        persona.length,
        'personality',
        'over $maxCoachPersonalityLength characters',
      );
    }
    _settings = _settings.copyWith(
      coachName: name.isEmpty ? 'Coach' : name,
      personality: persona,
      shareSpendingWithCoach:
          shareSpendingWithCoach ?? _settings.shareSpendingWithCoach,
      shareHabitsWithCoach:
          shareHabitsWithCoach ?? _settings.shareHabitsWithCoach,
      shareTodosWithCoach:
          shareTodosWithCoach ?? _settings.shareTodosWithCoach,
      shareCalendarWithCoach:
          shareCalendarWithCoach ?? _settings.shareCalendarWithCoach,
      shareFocusWithCoach:
          shareFocusWithCoach ?? _settings.shareFocusWithCoach,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await LocalStore.writeCoachSettings(_settings);
  }

  Future<void> updateCoachName(String name) =>
      saveCoachSettings(coachName: name);

  Future<void> setShareSpending(bool share) =>
      saveCoachSettings(shareSpendingWithCoach: share);

  // plus: context expansion — "What the coach can see" toggles.
  Future<void> setShareHabits(bool share) =>
      saveCoachSettings(shareHabitsWithCoach: share);

  Future<void> setShareTodos(bool share) =>
      saveCoachSettings(shareTodosWithCoach: share);

  Future<void> setShareCalendar(bool share) =>
      saveCoachSettings(shareCalendarWithCoach: share);

  Future<void> setShareFocus(bool share) =>
      saveCoachSettings(shareFocusWithCoach: share);

  /// Records the first-use AI disclosure acceptance (once — later calls
  /// keep the original timestamp).
  Future<void> markDisclosureAccepted() async {
    if (_settings.disclosureAcceptedAt != null) return;
    _settings = _settings.copyWith(
      disclosureAcceptedAt: DateTime.now().millisecondsSinceEpoch,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await LocalStore.writeCoachSettings(_settings);
  }

  // ---- providers -----------------------------------------------------------

  /// Validates and stores a new provider plus its API key. [apiKey] is
  /// required, non-empty, and goes straight to [SecureKeyStore] — it is
  /// never written to Hive. Throws [ArgumentError] on invalid input
  /// (callers should run [validateCoachProvider] first for UI errors).
  Future<CoachProvider> addProvider({
    required String name,
    required String baseUrl,
    required String model,
    required String apiKey,
  }) async {
    final error = validateCoachProvider(
      name: name,
      baseUrl: baseUrl,
      model: model,
    );
    if (error != null) {
      throw ArgumentError.value(error, 'provider', 'invalid provider');
    }
    if (apiKey.trim().isEmpty) {
      throw ArgumentError.value(apiKey, 'apiKey', 'required');
    }
    final provider = CoachProvider.create(
      name: name,
      baseUrl: baseUrl,
      model: model,
    );
    // First provider becomes active automatically — the honest default
    // for a single-provider setup; the user can still switch.
    final first = _providers.isEmpty;
    final saved = first
        ? provider.copyWith(isActive: true, updatedAt: provider.updatedAt)
        : provider;
    _providers.add(saved);
    _providers.sort(_order);
    notifyListeners();
    await _keys.writeKey(saved.id, apiKey.trim());
    await LocalStore.writeCoachProvider(saved);
    return saved;
  }

  /// Updates name/baseUrl/model (and optionally the API key — a null or
  /// blank [apiKey] keeps the stored one). [isActive] is managed only via
  /// [setActiveProvider]. Throws [ArgumentError] on invalid input or an
  /// unknown id.
  Future<void> updateProvider(
    String id, {
    String? name,
    String? baseUrl,
    String? model,
    String? apiKey,
  }) async {
    final index = _providers.indexWhere((p) => p.id == id);
    if (index < 0) {
      throw ArgumentError.value(id, 'id', 'unknown coach provider');
    }
    final current = _providers[index];
    final nextName = name ?? current.name;
    final nextUrl = baseUrl ?? current.baseUrl;
    final nextModel = model ?? current.model;
    final error = validateCoachProvider(
      name: nextName,
      baseUrl: nextUrl,
      model: nextModel,
    );
    if (error != null) {
      throw ArgumentError.value(error, 'provider', 'invalid provider');
    }
    final updated = current.copyWith(
      name: nextName.trim(),
      baseUrl: normalizeCoachBaseUrl(nextUrl),
      model: nextModel.trim(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _providers[index] = updated;
    _providers.sort(_order);
    notifyListeners();
    await LocalStore.writeCoachProvider(updated);
    final key = apiKey?.trim();
    if (key != null && key.isNotEmpty) {
      await _keys.writeKey(id, key);
    }
  }

  /// Removes the provider row AND its secure-store key.
  Future<void> deleteProvider(String id) async {
    final before = _providers.length;
    _providers.removeWhere((p) => p.id == id);
    if (_providers.length == before) return;
    notifyListeners();
    await LocalStore.removeCoachProvider(id);
    await _keys.deleteKey(id);
  }

  /// Makes [id] the only active provider (null deactivates all). Writes
  /// every changed row so sync stamps stay honest.
  Future<void> setActiveProvider(String? id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = <CoachProvider>[];
    for (var i = 0; i < _providers.length; i++) {
      final provider = _providers[i];
      final active = provider.id == id;
      if (provider.isActive == active) continue;
      final updated = provider.copyWith(isActive: active, updatedAt: now);
      _providers[i] = updated;
      changed.add(updated);
    }
    if (changed.isEmpty) return;
    _providers.sort(_order);
    notifyListeners();
    await LocalStore.writeCoachProviders(changed);
  }

  /// A configured [CoachClient] for [provider], or null when no API key
  /// is stored for it. The key is read from secure storage at call time
  /// and handed to the client as a getter — it is never cached here.
  Future<CoachClient?> clientFor(CoachProvider provider) async {
    final key = await _keys.readKey(provider.id);
    if (key == null || key.trim().isEmpty) return null;
    return CoachClient(
      baseUrl: provider.baseUrl,
      model: provider.model,
      apiKey: () => key,
    );
  }

  /// Reloads both stores (e.g. after a folder-sync pull).
  void reload() {
    _providers = LocalStore.readCoachProviders()..sort(_order);
    _settings = LocalStore.readCoachSettings() ?? const CoachSettings();
    notifyListeners();
  }

  static int _order(CoachProvider a, CoachProvider b) {
    final byCreated = a.createdAt.compareTo(b.createdAt);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }
}
