import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/coach/data/coach_context.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_report.dart';
import 'package:streak/features/coach/data/coach_suggestion.dart';
import 'package:streak/features/coach/prompts/system_prompt_v1.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/habits/state/habits_controller.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';
import 'package:streak/services/plus/coach_client.dart';

/// Owns the Streak+ coach conversation (Streak+ phase 4,
/// docs/plus/phase-coach.md §5–§8) and the daily-briefing cache.
///
/// One shared instance backs the Coach segment, the ✨ sheet on every
/// tab and the Today briefing card — they all read/write the same
/// `plus_coach_messages` history (v1 assumption: the sheet shares the
/// main thread; its origin screen only rides along in the context JSON
/// as `current_screen`).
///
/// Data flow per send: append the user message → snapshot the app
/// controllers into a [CoachContextInput] → `buildCoachContext` →
/// prepend a system message (versioned prompt + context JSON, plus
/// `current_screen`/`screen_note` when the sheet opened it) →
/// `CoachClient.chat` with live deltas → `parseCoachJson` → store the
/// assistant message with validated suggestions (never raw model JSON).
///
/// Safety: the PLAN §9.7 disclosure gate runs before the FIRST EVER
/// request ([ensureDisclosureAccepted] returns false until the UI shows
/// the dialog and calls [acceptDisclosure]); provider errors never
/// delete stored messages; suggestions are proposals — [acceptSuggestion]
/// is the only path that writes a target, and it goes through the
/// append-only `FuelController.addTarget` effective TOMORROW.
///
/// Testability: every collaborator is injectable — [clientFor] fakes
/// the network, [inputBuilder] fakes the context snapshot, [today]
/// fakes the clock. With no controllers passed the context is empty but
/// honest (the builder reports missing data as missing).
class CoachChatController extends ChangeNotifier {
  CoachChatController({
    CoachProvidersController? providers,
    FuelController? fuel,
    NutritionController? nutrition,
    WalletController? wallet,
    HabitsController? habits,
    Future<CoachClient?> Function(CoachProvider provider)? clientFor,
    DateTime Function()? today,
    CoachContextInput Function()? inputBuilder,
    // plus: the ✨ sheet is stateless per open (phase-coach §6) — pass
    // persist: false and the conversation lives only in memory.
    bool persist = true,
  })  : _providers = providers,
        _fuel = fuel,
        _nutrition = nutrition,
        _wallet = wallet,
        _habits = habits,
        _clientFor = clientFor,
        _today = today ?? AppClock.today,
        _inputBuilder = inputBuilder,
        _persist = persist {
    if (_persist) {
      _messages = LocalStore.readCoachMessages()..sort(_messageOrder);
      _reports = LocalStore.readCoachReports()..sort(_reportOrder);
    } else {
      _messages = [];
      _reports = [];
    }
  }

  final bool _persist;

  final CoachProvidersController? _providers;
  final FuelController? _fuel;
  final NutritionController? _nutrition;
  final WalletController? _wallet;
  final HabitsController? _habits;
  final Future<CoachClient?> Function(CoachProvider provider)? _clientFor;
  final DateTime Function() _today;
  final CoachContextInput Function()? _inputBuilder;

  late List<CoachChatMessage> _messages;
  late List<CoachReport> _reports;

  String? _streamingText;
  StringBuffer _stream = StringBuffer();
  bool _isSending = false;
  bool _stopped = false;
  int _generation = 0;
  CoachErrorKind? _lastError;
  String? _lastScreen;
  bool _awaitingDisclosure = false;
  int? _lastErrorStatus;

  bool _briefingGenerating = false;
  String? _briefingError;

  // ---- state --------------------------------------------------------------

  /// Stored history, oldest first.
  List<CoachChatMessage> get messages => List.unmodifiable(_messages);

  /// Live partial assistant text while a reply streams; null otherwise.
  String? get streamingText => _streamingText;

  bool get isSending => _isSending;

  /// `CoachErrorKind.name` of the last failed turn, or null.
  String? get lastErrorKind => _lastError?.name;

  /// HTTP status behind [lastErrorKind] when there was one.
  int? get lastErrorStatus => _lastErrorStatus;

  /// True when a send/briefing was attempted before the first-use
  /// disclosure was accepted — the UI shows the dialog then retries.
  bool get awaitingDisclosure => _awaitingDisclosure;

  /// Cached reports, oldest first.
  List<CoachReport> get reports => List.unmodifiable(_reports);

  bool get briefingGenerating => _briefingGenerating;

  /// `CoachErrorKind.name` (or 'no_provider') of the last failed briefing
  /// generation; null after a success. The last good report is kept.
  String? get briefingError => _briefingError;

  /// The single active provider, or null — every coach surface hides or
  /// shows its setup state off this.
  CoachProvider? get activeProvider => _providers?.activeProvider;

  bool get hasProvider => activeProvider != null;

  String get coachName => _providers?.coachSettings.coachName ?? 'Coach';

  // ---- disclosure gate (PLAN §9.7) ----------------------------------------

  /// Returns true when the first-use disclosure was already accepted (or
  /// cannot be checked — no providers controller). When false the caller
  /// MUST show the disclosure dialog, then call [acceptDisclosure] and
  /// retry the action. [send]/[generateBriefing] enforce the same gate.
  Future<bool> ensureDisclosureAccepted() async {
    final settings = _providers?.coachSettings;
    if (settings == null) return true;
    return settings.disclosureAcceptedAt != null;
  }

  /// Records disclosure acceptance (once — the settings row keeps the
  /// first timestamp) and clears the pending-gate flag.
  Future<void> acceptDisclosure() async {
    await (_providers?.markDisclosureAccepted() ?? Future.value());
    if (_awaitingDisclosure) {
      _awaitingDisclosure = false;
      notifyListeners();
    }
  }

  // ---- chat ----------------------------------------------------------------

  /// Appends [text] as a user message and dispatches it to the provider.
  /// [screen] is the ✨-sheet origin key ('today', 'fuel_nutrition', …)
  /// added to the context JSON as `current_screen` + `screen_note`.
  /// Returns false when nothing was sent (empty, busy, no provider or
  /// disclosure pending — check [awaitingDisclosure]).
  Future<bool> send(String text, {String? screen}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isSending) return false;
    if (!await ensureDisclosureAccepted()) {
      _awaitingDisclosure = true;
      notifyListeners();
      return false;
    }
    _awaitingDisclosure = false;
    if (activeProvider == null) return false;
    _lastScreen = screen;

    final user = CoachChatMessage.create(
      role: CoachChatMessage.roleUser,
      content: trimmed,
      localDate: _todayKey(),
    );
    _messages.add(user);
    _messages.sort(_messageOrder);
    notifyListeners();
    if (_persist) await LocalStore.writeCoachMessage(user);
    await _dispatch(user);
    return true;
  }

  /// Resends the last user message after a failure or an incomplete
  /// reply: drops the trailing assistant placeholder, then dispatches
  /// the same text again (no duplicate user bubble).
  Future<void> retry() async {
    if (_isSending) return;
    var index = -1;
    for (var i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].isUser) {
        index = i;
        break;
      }
    }
    if (index < 0) return;
    final doomed = _messages.sublist(index + 1);
    _messages.removeRange(index + 1, _messages.length);
    if (_persist) {
      for (final message in doomed) {
        await LocalStore.removeCoachMessage(message.id);
      }
    }
    notifyListeners();
    await _dispatch(_messages[index]);
  }

  /// Client-side stop: later deltas are ignored; whatever partial text
  /// arrived is kept and stored marked `incomplete`.
  void stop() {
    if (!_isSending) return;
    _stopped = true;
  }

  /// Deletes every stored chat message (confirm is the UI's job). Reports
  /// are NOT touched — they are cached briefings, not conversation.
  Future<void> clearHistory() async {
    final ids = [for (final m in _messages) m.id];
    _messages.clear();
    _lastError = null;
    _lastErrorStatus = null;
    notifyListeners();
    if (_persist && ids.isNotEmpty) {
      await LocalStore.removeCoachMessages(ids);
    }
  }

  /// Marks one pending suggestion accepted and applies it through the
  /// append-only target path: `FuelController.addTarget` with
  /// `effectiveFrom` = tomorrow's localDate; unchanged macro fields are
  /// filled from the target currently in effect. Returns false when the
  /// suggestion is not pending, already resolved, unresolvable (no
  /// calorie value anywhere) or there is no fuel controller.
  Future<bool> acceptSuggestion(CoachChatMessage message, int index) async {
    final fuel = _fuel;
    if (fuel == null || index < 0 || index >= message.suggestions.length) {
      return false;
    }
    final suggestion = message.suggestions[index];
    if (suggestion['state'] != 'pending') return false;

    final current = fuel.currentTarget;
    final calories = _suggestionInt(suggestion['calories']) ?? current?.calories;
    if (calories == null) return false;
    final proteinG =
        _suggestionInt(suggestion['proteinG']) ?? current?.proteinG ?? 0;
    final carbsG = _suggestionInt(suggestion['carbsG']) ?? current?.carbsG ?? 0;
    final fatG = _suggestionInt(suggestion['fatG']) ?? current?.fatG ?? 0;

    // Targets are append-only — the patch takes effect TOMORROW, never
    // retroactively and never by editing an existing row.
    final tomorrow = DateTime(
      _today().year,
      _today().month,
      _today().day + 1,
    );
    await fuel.addTarget(
      effectiveFrom: fuelDayKey(tomorrow),
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
    );

    final updated = _withSuggestionState(message, index, 'accepted');
    await _persistMessage(updated);
    return true;
  }

  /// Marks one pending suggestion declined — persisted on the message so
  /// it does not reappear after reload.
  Future<void> declineSuggestion(CoachChatMessage message, int index) async {
    if (index < 0 || index >= message.suggestions.length) return;
    if (message.suggestions[index]['state'] != 'pending') return;
    await _persistMessage(_withSuggestionState(message, index, 'declined'));
  }

  // ---- daily briefing -------------------------------------------------------

  /// The cached daily briefing for [localDate] ('YYYY-MM-DD'), or null.
  /// When several exist the newest generation wins.
  CoachReport? briefingFor(String localDate) {
    CoachReport? best;
    for (final report in _reports) {
      if (report.kind != CoachReport.kindDailyBriefing) continue;
      if (report.localDate != localDate) continue;
      if (best == null || report.generatedAtMs > best.generatedAtMs) {
        best = report;
      }
    }
    return best;
  }

  /// True when the stored fingerprint no longer matches a freshly built
  /// context — pure computation, never a request. The UI offers
  /// "Refresh"; generation still only happens on an explicit tap.
  bool isBriefingStale(CoachReport report) =>
      report.contextFingerprint != _fingerprint(null);

  /// Generates today's briefing on demand (button tap only — rendering
  /// never triggers this). Stores a new [CoachReport]; on provider error
  /// the last good report is kept and [briefingError] is set.
  Future<void> generateBriefing() async {
    if (_briefingGenerating) return;
    if (!await ensureDisclosureAccepted()) {
      _awaitingDisclosure = true;
      notifyListeners();
      return;
    }
    _awaitingDisclosure = false;
    final provider = activeProvider;
    if (provider == null) {
      _briefingError = 'no_provider';
      notifyListeners();
      return;
    }

    _briefingGenerating = true;
    _briefingError = null;
    notifyListeners();
    try {
      final contextJson = _contextJson(null);
      final fingerprint = _fingerprintOf(contextJson);
      final client = await _resolveClient(provider);
      if (client == null) {
        throw const CoachException(CoachErrorKind.keyRejected);
      }
      final reply = await client.chat(
        messages: [
          _systemMessage(contextJson),
          const CoachMessage(
            role: 'user',
            content: 'Write a short daily briefing for me based on the '
                'context above — today\'s highlights, this week\'s '
                'consistency, the weight trend and one or two suggested '
                'next actions. Plain text, at most about 120 words, no '
                'JSON.',
          ),
        ],
        stream: false,
      );
      final parsed = parseCoachJson(
        reply.text,
        currentCalories: _fuel?.currentTarget?.calories,
      );
      final content = switch (parsed) {
        CoachAssistantReply(:final message) => message,
        CoachPlainMessage(:final text) => text,
      };
      if (content.trim().isEmpty) {
        throw const CoachException(CoachErrorKind.generic);
      }
      final report = CoachReport.create(
        kind: CoachReport.kindDailyBriefing,
        localDate: _todayKey(),
        content: content.trim(),
        contextFingerprint: fingerprint,
        providerName: provider.name,
      );
      _reports.add(report);
      _reports.sort(_reportOrder);
      if (_persist) await LocalStore.writeCoachReport(report);
      _briefingError = null;
    } on CoachException catch (e) {
      _briefingError = e.kind.name;
    } catch (_) {
      _briefingError = CoachErrorKind.generic.name;
    } finally {
      _briefingGenerating = false;
      notifyListeners();
    }
  }

  /// Deletes every cached report (tests / future "reset coach data").
  Future<void> clearReports() async {
    final ids = [for (final r in _reports) r.id];
    _reports.clear();
    notifyListeners();
    if (_persist && ids.isNotEmpty) {
      await LocalStore.removeCoachReports(ids);
    }
  }

  /// Reloads messages + reports from the store (e.g. after folder sync).
  /// No-op for ephemeral (sheet) controllers.
  void reload() {
    if (!_persist) return;
    _messages = LocalStore.readCoachMessages()..sort(_messageOrder);
    _reports = LocalStore.readCoachReports()..sort(_reportOrder);
    _lastError = null;
    notifyListeners();
  }

  // ---- internals ------------------------------------------------------------

  Future<void> _dispatch(CoachChatMessage user) async {
    final provider = activeProvider;
    if (provider == null || _isSending) return;
    final generation = ++_generation;
    _isSending = true;
    _stopped = false;
    _stream = StringBuffer();
    _streamingText = '';
    _lastError = null;
    notifyListeners();

    try {
      final client = await _resolveClient(provider);
      if (client == null) {
        throw const CoachException(CoachErrorKind.keyRejected);
      }
      final contextJson = _contextJson(_lastScreen);
      final reply = await client.chat(
        messages: [
          _systemMessage(contextJson),
          ..._historyForApi(excludeId: user.id),
          CoachMessage(role: 'user', content: user.content),
        ],
        onDelta: (delta) {
          if (generation != _generation || _stopped) return;
          _stream.write(delta);
          _streamingText = _stream.toString();
          notifyListeners();
        },
      );
      if (generation != _generation) return;
      if (_stopped) {
        await _finishPartial();
      } else {
        await _finishReply(reply.text, reply.incomplete);
      }
    } on CoachException catch (e) {
      if (generation != _generation) return;
      await _fail(e.kind, e.statusCode);
    } catch (_) {
      if (generation != _generation) return;
      await _fail(CoachErrorKind.generic);
    }
  }

  Future<CoachClient?> _resolveClient(CoachProvider provider) {
    final factory = _clientFor;
    if (factory != null) return factory(provider);
    return _providers?.clientFor(provider) ?? Future.value(null);
  }

  CoachMessage _systemMessage(String contextJson) => CoachMessage(
        role: 'system',
        content:
            '${buildSystemPromptV1(coachName: coachName, personality: _providers?.coachSettings.personality ?? '')}\n\n'
            'Context JSON: $contextJson',
      );

  /// Stored turns mapped back to API roles, bounded to the most recent
  /// [_historyLimit]. Error placeholders and empty/system rows are
  /// skipped — they are UI state, not conversation.
  List<CoachMessage> _historyForApi({String? excludeId}) {
    final out = <CoachMessage>[];
    final usable = _messages
        .where((m) =>
            m.id != excludeId &&
            m.errorKind == null &&
            m.content.trim().isNotEmpty &&
            (m.isUser || m.isAssistant))
        .toList();
    for (final message in usable.length <= _historyLimit
        ? usable
        : usable.sublist(usable.length - _historyLimit)) {
      out.add(CoachMessage(
        role: message.isUser ? 'user' : 'assistant',
        content: message.content,
      ));
    }
    return out;
  }

  static const _historyLimit = 40;

  Future<void> _finishReply(String raw, bool incomplete) async {
    final parsed = parseCoachJson(
      raw,
      currentCalories: _fuel?.currentTarget?.calories,
    );
    final (content, suggestions) = switch (parsed) {
      CoachAssistantReply(:final message, :final suggestions) => (
          message,
          _serializeSuggestions(suggestions),
        ),
      CoachPlainMessage(:final text) => (text, const <Map<String, Object?>>[]),
    };
    await _appendAssistant(
      content: content,
      incomplete: incomplete,
      suggestions: suggestions,
    );
  }

  Future<void> _finishPartial() => _appendAssistant(
        content: _stream.toString(),
        incomplete: true,
        suggestions: const [],
      );

  Future<void> _fail(CoachErrorKind kind, [int? statusCode]) async {
    _lastError = kind;
    _lastErrorStatus = statusCode;
    await _appendAssistant(
      content: '',
      incomplete: false,
      suggestions: const [],
      errorKind: kind.name,
      errorStatus: statusCode,
    );
  }

  Future<void> _appendAssistant({
    required String content,
    required bool incomplete,
    required List<Map<String, Object?>> suggestions,
    String? errorKind,
    int? errorStatus,
  }) async {
    final message = CoachChatMessage.create(
      role: CoachChatMessage.roleAssistant,
      content: content,
      localDate: _todayKey(),
      incomplete: incomplete,
      errorKind: errorKind,
      errorStatus: errorStatus,
      suggestions: suggestions,
    );
    _messages.add(message);
    _messages.sort(_messageOrder);
    _streamingText = null;
    _isSending = false;
    notifyListeners();
    // Awaited: callers (send/retry/generateBriefing) complete only after
    // the row is durable, so tests and sync see a consistent store.
    if (_persist) await LocalStore.writeCoachMessage(message);
  }

  Future<void> _persistMessage(CoachChatMessage message) async {
    final index = _messages.indexWhere((m) => m.id == message.id);
    if (index >= 0) {
      _messages[index] = message;
      _messages.sort(_messageOrder);
    } else {
      _messages.add(message);
      _messages.sort(_messageOrder);
    }
    notifyListeners();
    if (_persist) await LocalStore.writeCoachMessage(message);
  }

  CoachChatMessage _withSuggestionState(
    CoachChatMessage message,
    int index,
    String state,
  ) {
    final suggestions = [
      for (var i = 0; i < message.suggestions.length; i++)
        i == index
            ? {...message.suggestions[i], 'state': state}
            : message.suggestions[i],
    ];
    return message.copyWith(suggestions: suggestions);
  }

  static List<Map<String, Object?>> _serializeSuggestions(
    List<CoachSuggestion> suggestions,
  ) =>
      [
        for (final suggestion in suggestions)
          {
            'type': 'target_change',
            'title': suggestion.targetChange.title,
            if (suggestion.targetChange.calories != null)
              'calories': suggestion.targetChange.calories,
            if (suggestion.targetChange.proteinG != null)
              'proteinG': suggestion.targetChange.proteinG,
            if (suggestion.targetChange.carbsG != null)
              'carbsG': suggestion.targetChange.carbsG,
            if (suggestion.targetChange.fatG != null)
              'fatG': suggestion.targetChange.fatG,
            'state': 'pending',
          },
      ];

  static int? _suggestionInt(Object? value) => switch (value) {
        final int v => v,
        final num v => v.toInt(),
        _ => null,
      };

  // ---- context ---------------------------------------------------------------

  String _todayKey() => fuelDayKey(_today());

  /// The context JSON exactly as sent to the model: the bounded
  /// [buildCoachContext] output plus `current_screen`/`screen_note` when
  /// a sheet origin is known. Also the briefing fingerprint input.
  String _contextJson(String? screen) {
    final input = _inputBuilder?.call() ?? _snapshotInput();
    final context = buildCoachContext(input: input, today: _today());
    final map = Map<String, Object?>.from(context.toMap());
    if (screen != null && screen.isNotEmpty) {
      map['current_screen'] = screen;
      map['screen_note'] = _screenNotes[screen] ?? screen;
    }
    return jsonEncode(map);
  }

  String _fingerprint(String? screen) =>
      _fingerprintOf(_contextJson(screen));

  static String _fingerprintOf(String contextJson) =>
      sha256.convert(utf8.encode(contextJson)).toString();

  /// One-line English descriptions of each sheet origin — model-facing
  /// context, not UI copy (no l10n needed).
  static const _screenNotes = {
    'today': 'the Today tab (daily habits and progress)',
    'plan_timeline': 'Plan → Timeline (day schedule)',
    'plan_todos': 'Plan → To-dos',
    'fuel_nutrition': 'Fuel → Nutrition (meals and water logging)',
    'fuel_weight': 'Fuel → Weight (weigh-ins and trends)',
    'fuel_goals': 'Fuel → Goals (nutrition targets)',
    'wallet': 'Wallet (expenses, income and monthly budget)',
    'insights_stats': 'Insights → Stats (habit statistics)',
    'insights_coach': 'Insights → Coach (this chat)',
  };

  /// Snapshots the live controllers into a [CoachContextInput]. Spending
  /// is included ONLY when the user opted in — otherwise the wallet
  /// section stays absent entirely.
  CoachContextInput _snapshotInput() {
    final fuel = _fuel;
    final nutrition = _nutrition;
    final wallet = _wallet;
    final habits = _habits;
    final today = _today();
    final base = DateTime(today.year, today.month, today.day);
    final todayKey = fuelDayKey(today);
    final shareSpending =
        _providers?.coachSettings.shareSpendingWithCoach ?? false;

    return CoachContextInput(
      profile: fuel?.profile,
      latestWeight: fuel?.latestWeight,
      average7dKg: fuel?.average7d,
      weightUnit: fuel?.weightUnit ?? 'kg',
      dailyWeights: fuel?.dailyWeights ?? const {},
      targets: fuel?.targets ?? const [],
      nutritionDays: [
        for (var i = 6; i >= 0; i--)
          () {
            final key = fuelDayKey(base.subtract(Duration(days: i)));
            final marked = nutrition?.isDayComplete(key) ?? false;
            final totals = marked ? nutrition!.dayTotals(key) : null;
            return CoachDayNutrition(
              localDate: key,
              marked: marked,
              kcal: totals?.kcal ?? 0,
              proteinG: totals?.proteinG ?? 0,
              carbsG: totals?.carbsG ?? 0,
              fatG: totals?.fatG ?? 0,
              waterMl: nutrition?.waterMlOn(key) ?? 0,
            );
          }(),
      ],
      habits: [
        for (final habit in (habits?.habits ?? const <Habit>[]).take(12))
          CoachHabitInput(
            name: habit.name,
            isDoneOn: (date) => habit.isCompletedOn(date),
          ),
      ],
      habitWeekStart: Habit.weekStart,
      wallet: shareSpending && wallet != null
          ? () {
              final month = WalletController.monthKeyOf(todayKey);
              return CoachWalletInput(
                month: month,
                budget: wallet.monthlyBudget,
                spent: wallet.spentForMonth(month),
                categories: [
                  for (final total
                      in wallet.categoryTotalsForMonth(month).take(8))
                    CoachWalletCategory(
                      label: wallet.categoryById(total.categoryId)?.label ??
                          total.categoryId,
                      total: total.total,
                    ),
                ],
              );
            }()
          : null,
    );
  }

  // ---- ordering ---------------------------------------------------------------

  static int _messageOrder(CoachChatMessage a, CoachChatMessage b) {
    final byTime = a.createdAtMs.compareTo(b.createdAtMs);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  static int _reportOrder(CoachReport a, CoachReport b) {
    final byTime = a.generatedAtMs.compareTo(b.generatedAtMs);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }
}
