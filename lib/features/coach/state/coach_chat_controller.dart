import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';
import 'package:streak/features/coach/data/coach_context.dart';
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_report.dart';
import 'package:streak/features/coach/data/coach_suggestion.dart';
import 'package:streak/features/coach/prompts/system_prompt_v1.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/focus/state/focus_controller.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/habits/state/habits_controller.dart';
import 'package:streak/features/habits/state/notes_controller.dart';
import 'package:streak/features/todos/state/todos_controller.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';
import 'package:streak/services/plus/coach_client.dart';

/// Owns the Streak+ coach conversations (Streak+ phase 4,
/// docs/plus/phase-coach.md §5–§8) and the daily-briefing cache.
///
/// The coach supports multiple conversations: [conversations] lists them
/// newest-first, [activeConversationId] picks the one shown in
/// Insights → Coach, and every stored message carries its
/// `conversationId`. Pre-conversation single-thread history is folded
/// into one conversation by `LocalStore.migrateCoachConversations`.
/// The coach has no entry points outside Insights → Coach.
///
/// Data flow per send: append the user message → snapshot the app
/// controllers into a [CoachContextInput] → `buildCoachContext` →
/// prepend a system message (versioned prompt + context JSON, plus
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
    // plus: context expansion — todos, day notes, calendar events and
    // focus sessions join the snapshot; every one is optional so tests
    // and minimal embeddings keep working.
    TodosController? todos,
    NotesController? notes,
    CalendarController? calendar,
    FocusController? focus,
    Future<CoachClient?> Function(CoachProvider provider)? clientFor,
    DateTime Function()? today,
    CoachContextInput Function()? inputBuilder,
    // plus: ephemeral mode for tests and any future non-persisted use —
    // the conversation lives only in memory.
    bool persist = true,
  })  : _providers = providers,
        _fuel = fuel,
        _nutrition = nutrition,
        _wallet = wallet,
        _habits = habits,
        _todos = todos,
        _notes = notes,
        _calendar = calendar,
        _focus = focus,
        _clientFor = clientFor,
        _today = today ?? AppClock.today,
        _inputBuilder = inputBuilder,
        _persist = persist {
    if (_persist) {
      _messages = LocalStore.readCoachMessages()..sort(_messageOrder);
      _reports = LocalStore.readCoachReports()..sort(_reportOrder);
      _conversations = LocalStore.readCoachConversations()
        ..sort(_conversationOrder);
    } else {
      _messages = [];
      _reports = [];
      _conversations = [];
    }
    _ensureActiveConversation();
  }

  final bool _persist;

  final CoachProvidersController? _providers;
  final FuelController? _fuel;
  final NutritionController? _nutrition;
  final WalletController? _wallet;
  final HabitsController? _habits;
  final TodosController? _todos;
  final NotesController? _notes;
  final CalendarController? _calendar;
  final FocusController? _focus;
  final Future<CoachClient?> Function(CoachProvider provider)? _clientFor;
  final DateTime Function() _today;
  final CoachContextInput Function()? _inputBuilder;

  late List<CoachChatMessage> _messages;
  late List<CoachReport> _reports;
  late List<CoachConversation> _conversations;
  String? _activeConversationId;

  /// True after [startNewChat] until the next send/open — keeps
  /// [reload] from snapping back to the latest conversation while the
  /// user is looking at a fresh empty chat.
  bool _freshChat = false;

  String? _streamingText;
  StringBuffer _stream = StringBuffer();
  bool _isSending = false;
  bool _stopped = false;
  int _generation = 0;
  CoachErrorKind? _lastError;
  bool _awaitingDisclosure = false;
  int? _lastErrorStatus;

  bool _briefingGenerating = false;
  String? _briefingError;

  /// plus: audit C1 — set by [dispose]; every notify goes through
  /// [_notify] so late stream deltas, Hive-write completions and
  /// folder-sync reloads can never touch a dead controller.
  bool _disposed = false;

  // ---- state --------------------------------------------------------------

  /// plus: notifies only while alive — ChangeNotifier.notifyListeners
  /// after dispose is a framework error in debug and meaningless in
  /// release.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Invalidate any in-flight send/briefing: the generation checks in
    // _dispatch/generateBriefing drop their late deltas and results.
    _generation++;
    super.dispose();
  }

  /// Stored history across ALL conversations, oldest first — use
  /// [messages] for the active thread.
  List<CoachChatMessage> get allMessages =>
      List.unmodifiable(_messages);

  /// Messages of the active conversation, oldest first.
  List<CoachChatMessage> get messages => List.unmodifiable([
        for (final m in _messages)
          if (m.conversationId == _activeConversationId) m,
      ]);

  /// All conversations, newest activity first.
  List<CoachConversation> get conversations =>
      List.unmodifiable(_conversations);

  /// The conversation shown in Insights → Coach, or null for a fresh
  /// unsent chat.
  CoachConversation? get activeConversation {
    final id = _activeConversationId;
    if (id == null) return null;
    for (final c in _conversations) {
      if (c.id == id) return c;
    }
    return null;
  }

  String? get activeConversationId => _activeConversationId;

  /// Message count for [conversationId] (history list subtitle).
  int messageCountFor(String conversationId) => _messages
      .where((m) => m.conversationId == conversationId)
      .length;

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

  // ---- cross-screen open requests -----------------------------------------
  // plus: the settings "Chat history" list calls [requestOpenConversation];
  // the Insights SegmentPager consumes [insightsPageRequest] (a non-null
  // page index → jump to that segment, then reset to null) and
  // CoachChatView consumes [openConversationRequest] (select the
  // conversation, then reset to null). Requests survive until consumed,
  // so they also work when the target page is built afterwards.

  /// Page index the Insights SegmentPager should jump to; null = none.
  static final ValueNotifier<int?> insightsPageRequest = ValueNotifier(null);

  /// Conversation id CoachChatView should select; null = none.
  static final ValueNotifier<String?> openConversationRequest =
      ValueNotifier(null);

  /// plus: live index of the Insights SegmentPager (0 = Stats, 1 = Coach),
  /// fed by each statistics page's `onPageChanged`. The briefing card
  /// collapses when the user switches away from Coach.
  static final ValueNotifier<int> insightsSegment = ValueNotifier(0);

  /// plus: bumped whenever the chat wants the expanded daily briefing
  /// folded — a user scroll or composer focus. The card listens and
  /// collapses once per bump; outside taps and segment/tab switches are
  /// handled inside the card itself.
  static final ValueNotifier<int> briefingCollapseSignal = ValueNotifier(0);

  /// plus: asks the app to show [conversationId] inside Insights → Coach.
  /// The Coach segment is the second page of the Insights pager.
  static void requestOpenConversation(String conversationId) {
    openConversationRequest.value = conversationId;
    insightsPageRequest.value = 1;
  }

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
      _notify();
    }
  }

  // ---- chat ----------------------------------------------------------------

  /// Switches the visible thread to [conversationId] (read or continue).
  /// Unknown ids are ignored. Does not create anything.
  void openConversation(String conversationId) {
    if (!_conversations.any((c) => c.id == conversationId)) return;
    if (_activeConversationId == conversationId) return;
    _activeConversationId = conversationId;
    _freshChat = false;
    _lastError = null;
    _lastErrorStatus = null;
    _notify();
  }

  /// Shows a fresh empty chat; the next [send] creates a new
  /// conversation titled from the first user message.
  void startNewChat() {
    if (_activeConversationId == null && _freshChat) return;
    _activeConversationId = null;
    _freshChat = true;
    _lastError = null;
    _lastErrorStatus = null;
    _notify();
  }

  /// Renames [conversationId]; a blank title is ignored (titles are
  /// never empty in practice — auto-derived or user-set).
  Future<void> renameConversation(String conversationId, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index < 0) return;
    final updated = _conversations[index].copyWith(title: trimmed);
    _conversations[index] = updated;
    _conversations.sort(_conversationOrder);
    _notify();
    if (_persist) await LocalStore.writeCoachConversation(updated);
  }

  /// Deletes one conversation and every message in it. When it was the
  /// active thread the view falls back to the newest remaining
  /// conversation (or a fresh chat when none is left).
  Future<void> deleteConversation(String conversationId) async {
    final doomed = [
      for (final m in _messages)
        if (m.conversationId == conversationId) m.id,
    ];
    _conversations.removeWhere((c) => c.id == conversationId);
    _messages.removeWhere((m) => m.conversationId == conversationId);
    if (_activeConversationId == conversationId) {
      _activeConversationId = null;
      _freshChat = false;
      _ensureActiveConversation();
    }
    _lastError = null;
    _lastErrorStatus = null;
    _notify();
    if (!_persist) return;
    await LocalStore.removeCoachConversation(conversationId);
    if (doomed.isNotEmpty) {
      await LocalStore.removeCoachMessages(doomed);
    }
  }

  /// Deletes ALL conversations and their messages (the settings
  /// "Delete all history" action). Reports are NOT touched — they are
  /// cached briefings, not conversation.
  Future<void> deleteAllHistory() async {
    final messageIds = [for (final m in _messages) m.id];
    final conversationIds = [for (final c in _conversations) c.id];
    _messages.clear();
    _conversations.clear();
    _activeConversationId = null;
    _freshChat = true;
    _lastError = null;
    _lastErrorStatus = null;
    _notify();
    if (!_persist) return;
    if (conversationIds.isNotEmpty) {
      await LocalStore.removeCoachConversations(conversationIds);
    }
    if (messageIds.isNotEmpty) {
      await LocalStore.removeCoachMessages(messageIds);
    }
  }

  /// Appends [text] as a user message and dispatches it to the provider.
  /// The first send of a fresh chat creates the conversation (title from
  /// the message itself — no extra AI call). Returns false when nothing
  /// was sent (empty, busy, no provider or disclosure pending — check
  /// [awaitingDisclosure]).
  Future<bool> send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isSending) return false;
    if (!await ensureDisclosureAccepted()) {
      _awaitingDisclosure = true;
      _notify();
      return false;
    }
    _awaitingDisclosure = false;
    if (activeProvider == null) return false;

    final conversationId = await _conversationForSend(trimmed);

    final user = CoachChatMessage.create(
      role: CoachChatMessage.roleUser,
      content: trimmed,
      localDate: _todayKey(),
      conversationId: conversationId,
    );
    _messages.add(user);
    _messages.sort(_messageOrder);
    _notify();
    if (_persist) await LocalStore.writeCoachMessage(user);
    await _dispatch(user);
    return true;
  }

  /// The conversation a send belongs to: the active one, or a newly
  /// created one titled from [firstText].
  Future<String> _conversationForSend(String firstText) async {
    final active = _activeConversationId;
    if (active != null &&
        _conversations.any((c) => c.id == active)) {
      await _bumpConversation(active);
      return active;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final conversation = CoachConversation.create(
      title: CoachConversation.titleFromMessage(firstText),
      createdAtMs: now,
      updatedAtMs: now,
    );
    _conversations.add(conversation);
    _conversations.sort(_conversationOrder);
    _activeConversationId = conversation.id;
    _freshChat = false;
    _notify();
    if (_persist) {
      await LocalStore.writeCoachConversation(conversation);
    }
    return conversation.id;
  }

  /// Refreshes a conversation's [CoachConversation.updatedAtMs] so the
  /// history list sorts by last activity.
  Future<void> _bumpConversation(String conversationId) async {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index < 0) return;
    final updated = _conversations[index].copyWith(
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _conversations[index] = updated;
    _conversations.sort(_conversationOrder);
    _notify();
    if (_persist) await LocalStore.writeCoachConversation(updated);
  }

  /// Picks the newest conversation when none is active (first load,
  /// after deletes). A fresh chat ([startNewChat]) stays empty until the
  /// next send creates its conversation.
  void _ensureActiveConversation() {
    if (_freshChat) return;
    final active = _activeConversationId;
    if (active != null && _conversations.any((c) => c.id == active)) {
      return;
    }
    _activeConversationId =
        _conversations.isEmpty ? null : _conversations.first.id;
  }

  /// Resends the last user message of the ACTIVE conversation after a
  /// failure or an incomplete reply: drops the trailing assistant
  /// placeholder, then dispatches the same text again (no duplicate
  /// user bubble).
  Future<void> retry() async {
    if (_isSending) return;
    final convId = _activeConversationId;
    var index = -1;
    for (var i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      if (m.isUser && m.conversationId == convId) {
        index = i;
        break;
      }
    }
    if (index < 0) return;
    // Only drop trailing turns of the SAME conversation.
    var end = _messages.length;
    for (var i = index + 1; i < _messages.length; i++) {
      if (_messages[i].conversationId != convId) {
        end = i;
        break;
      }
    }
    final doomed = _messages.sublist(index + 1, end);
    _messages.removeRange(index + 1, end);
    if (_persist) {
      for (final message in doomed) {
        await LocalStore.removeCoachMessage(message.id);
      }
    }
    _notify();
    await _dispatch(_messages[index]);
  }

  /// Client-side stop: later deltas are ignored; whatever partial text
  /// arrived is kept and stored marked `incomplete`.
  void stop() {
    if (!_isSending) return;
    _stopped = true;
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
  ///
  /// plus: building the context walks every Plus store — a single bad
  /// record must not crash the briefing card (this runs inside build),
  /// so failures degrade to "not stale"; sends surface the real error.
  bool isBriefingStale(CoachReport report) {
    try {
      return report.contextFingerprint != _fingerprint();
    } catch (_) {
      return false;
    }
  }

  /// Generates today's briefing on demand (button tap only — rendering
  /// never triggers this). Stores a new [CoachReport]; on provider error
  /// the last good report is kept and [briefingError] is set.
  Future<void> generateBriefing() async {
    if (_briefingGenerating) return;
    if (!await ensureDisclosureAccepted()) {
      _awaitingDisclosure = true;
      _notify();
      return;
    }
    _awaitingDisclosure = false;
    final provider = activeProvider;
    if (provider == null) {
      _briefingError = 'no_provider';
      _notify();
      return;
    }

    _briefingGenerating = true;
    _briefingError = null;
    _notify();
    try {
      final contextJson = _contextJson();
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
                'next actions. Plain text, at most 4 short sentences '
                '(~60 words), digits for all numbers, no JSON.',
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
      _notify();
    }
  }

  /// Deletes every cached report (tests / future "reset coach data").
  Future<void> clearReports() async {
    final ids = [for (final r in _reports) r.id];
    _reports.clear();
    _notify();
    if (_persist && ids.isNotEmpty) {
      await LocalStore.removeCoachReports(ids);
    }
  }

  /// Reloads messages, reports and conversations from the store (e.g.
  /// after folder sync). No-op for ephemeral controllers.
  void reload() {
    if (!_persist) return;
    _messages = LocalStore.readCoachMessages()..sort(_messageOrder);
    _reports = LocalStore.readCoachReports()..sort(_reportOrder);
    _conversations = LocalStore.readCoachConversations()
      ..sort(_conversationOrder);
    _lastError = null;
    _ensureActiveConversation();
    _notify();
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
    _notify();

    try {
      final client = await _resolveClient(provider);
      if (client == null) {
        throw const CoachException(CoachErrorKind.keyRejected);
      }
      final contextJson = _contextJson();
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
          _notify();
        },
      );
      if (generation != _generation) return;
      if (_stopped) {
        await _finishPartial(user.conversationId);
      } else {
        await _finishReply(reply.text, reply.incomplete, user.conversationId);
      }
    } on CoachException catch (e) {
      if (generation != _generation) return;
      await _fail(e.kind, e.statusCode, user.conversationId);
    } catch (_) {
      if (generation != _generation) return;
      await _fail(CoachErrorKind.generic, null, user.conversationId);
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

  /// Stored turns of the ACTIVE conversation mapped back to API roles,
  /// bounded to the most recent [_historyLimit]. Error placeholders and
  /// empty/system rows are skipped — they are UI state, not conversation.
  List<CoachMessage> _historyForApi({String? excludeId}) {
    final convId = _activeConversationId;
    final out = <CoachMessage>[];
    final usable = _messages
        .where((m) =>
            m.id != excludeId &&
            m.conversationId == convId &&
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

  Future<void> _finishReply(
    String raw,
    bool incomplete,
    String conversationId,
  ) async {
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
      conversationId: conversationId,
    );
  }

  Future<void> _finishPartial(String conversationId) => _appendAssistant(
        content: _stream.toString(),
        incomplete: true,
        suggestions: const [],
        conversationId: conversationId,
      );

  Future<void> _fail(
    CoachErrorKind kind, [
    int? statusCode,
    String conversationId = '',
  ]) async {
    _lastError = kind;
    _lastErrorStatus = statusCode;
    await _appendAssistant(
      content: '',
      incomplete: false,
      suggestions: const [],
      errorKind: kind.name,
      errorStatus: statusCode,
      conversationId: conversationId,
    );
  }

  Future<void> _appendAssistant({
    required String content,
    required bool incomplete,
    required List<Map<String, Object?>> suggestions,
    String conversationId = '',
    String? errorKind,
    int? errorStatus,
  }) async {
    final message = CoachChatMessage.create(
      role: CoachChatMessage.roleAssistant,
      content: content,
      localDate: _todayKey(),
      conversationId: conversationId,
      incomplete: incomplete,
      errorKind: errorKind,
      errorStatus: errorStatus,
      suggestions: suggestions,
    );
    _messages.add(message);
    _messages.sort(_messageOrder);
    _streamingText = null;
    _isSending = false;
    _notify();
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
    _notify();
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
  /// [buildCoachContext] output. Also the briefing fingerprint input.
  String _contextJson() {
    final input = _inputBuilder?.call() ?? _snapshotInput();
    final context = buildCoachContext(input: input, today: _today());
    return jsonEncode(context.toMap());
  }

  String _fingerprint() => _fingerprintOf(_contextJson());

  static String _fingerprintOf(String contextJson) =>
      sha256.convert(utf8.encode(contextJson)).toString();

  /// Snapshots the live controllers into a [CoachContextInput]. The
  /// "What the coach can see" toggles map onto
  /// [CoachContextSections]; spending additionally keeps its historical
  /// opt-in — the wallet input stays null unless the user enabled it.
  CoachContextInput _snapshotInput() {
    final fuel = _fuel;
    final nutrition = _nutrition;
    final wallet = _wallet;
    final habits = _habits;
    final today = _today();
    final base = DateTime(today.year, today.month, today.day);
    final todayKey = fuelDayKey(today);
    final settings = _providers?.coachSettings;
    final shareSpending = settings?.shareSpendingWithCoach ?? false;

    // plus: context expansion — the 7-day window every detail section
    // shares (habit notes, done todos, nutrition).
    final windowStart = DateTime(base.year, base.month, base.day - 6);

    // Day notes grouped per habit, inside the window only. A malformed
    // stored date must never take the snapshot (and with it the whole
    // coach UI) down — skip the note instead.
    final notesByHabit = <String, List<CoachHabitNoteInput>>{};
    for (final note in _notes?.all ?? const []) {
      final DateTime day;
      try {
        day = parseDayKey(note.date);
      } catch (_) {
        continue;
      }
      final dayDate = DateTime(day.year, day.month, day.day);
      if (dayDate.isBefore(windowStart) || dayDate.isAfter(base)) continue;
      if (note.text.trim().isEmpty) continue;
      (notesByHabit[note.habitId] ??= []).add(
        CoachHabitNoteInput(
          date: fuelDayKey(day),
          text: note.text,
        ),
      );
    }

    // Calendar: probe + cover today/tomorrow, then snapshot whatever is
    // loaded. Both calls are no-ops once verified/covered, and the
    // section only appears while sync is enabled AND granted.
    List<CoachCalendarEventInput>? calendarEvents;
    final calendar = _calendar;
    if (calendar != null && calendar.enabled) {
      unawaited(calendar.ensureProbed());
      final needStart = DateTime(base.year, base.month, base.day - 1);
      final needEnd = DateTime(base.year, base.month, base.day + 2);
      final covered = calendar.eventsStart != null &&
          !calendar.eventsStart!.isAfter(needStart) &&
          calendar.eventsEnd != null &&
          !calendar.eventsEnd!.isBefore(needEnd);
      if (!covered) unawaited(calendar.loadEvents(needStart, needEnd));
      if (calendar.canReadEvents) {
        calendarEvents = [
          for (final e in calendar.events)
            CoachCalendarEventInput(
              title: e.title,
              start: e.startDate,
              end: e.endDate,
              allDay: e.isAllDay,
              location: e.location ?? '',
            ),
        ];
      }
    }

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
        // plus: streak getters walk completion history — bound the
        // snapshot to the builder's own cap so extras stay cheap.
        for (final habit
            in (habits?.habits ?? const <Habit>[]).take(12))
          CoachHabitInput(
            name: habit.name,
            isDoneOn: (date) => habit.isCompletedOn(date),
            description: habit.description,
            category: habit.category,
            schedule: _habitScheduleLabel(habit),
            currentStreak: habit.currentStreak,
            bestStreak: habit.longestStreak,
            notes: notesByHabit[habit.id] ?? const [],
          ),
      ],
      habitWeekStart: Habit.weekStart,
      todos: [
        for (final todo in _todos?.all ?? const [])
          if (!todo.done ||
              (todo.doneAt != null &&
                  !DateTime(
                    todo.doneAt!.year,
                    todo.doneAt!.month,
                    todo.doneAt!.day,
                  ).isBefore(windowStart)))
            CoachTodoInput(
              title: todo.title,
              notes: todo.body,
              dueDate:
                  todo.due == null ? null : fuelDayKey(todo.due!),
              tags: todo.tags,
              done: todo.done,
              doneAt: todo.doneAt,
            ),
      ],
      calendarEvents: calendarEvents,
      focusSessions: [
        for (final s in _focus?.sessions ?? const [])
          if (!s.startedAt.isBefore(
            DateTime(base.year, base.month, base.day - 62),
          ))
            CoachFocusSessionInput(
              startedAt: s.startedAt,
              seconds: s.seconds,
            ),
      ],
      sections: CoachContextSections(
        habits: settings?.shareHabitsWithCoach ?? true,
        todos: settings?.shareTodosWithCoach ?? true,
        calendar: settings?.shareCalendarWithCoach ?? true,
        focus: settings?.shareFocusWithCoach ?? true,
        spending: shareSpending,
      ),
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

  /// Compact English schedule label for the context ('daily',
  /// 'Mon, Wed', 'every 3 days'…) — the model reads structure, not UI
  /// strings, so a stable machine-ish label beats localized text.
  static String _habitScheduleLabel(Habit habit) {
    switch (habit.interval) {
      case HabitInterval.daily:
        return 'daily';
      case HabitInterval.weekly:
        return 'weekly ×${habit.targetFrequency}';
      case HabitInterval.monthly:
        return 'monthly ×${habit.targetFrequency}';
      case HabitInterval.weekdays:
        const names = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        final days = [
          for (final d in habit.scheduleWeekdays)
            if (d >= 1 && d <= 7) names[d],
        ];
        return days.isEmpty ? 'weekdays' : days.join(', ');
      case HabitInterval.everyXDays:
        final unit = switch (habit.scheduleUnit) {
          ScheduleUnit.days => 'days',
          ScheduleUnit.weeks => 'weeks',
          ScheduleUnit.months => 'months',
        };
        return 'every ${habit.scheduleEvery} $unit';
    }
  }

  // ---- ordering ---------------------------------------------------------------

  static int _messageOrder(CoachChatMessage a, CoachChatMessage b) {
    final byTime = a.createdAtMs.compareTo(b.createdAtMs);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  /// Newest activity first; id breaks ties deterministically.
  static int _conversationOrder(CoachConversation a, CoachConversation b) {
    final byTime = b.updatedAtMs.compareTo(a.updatedAtMs);
    return byTime != 0 ? byTime : b.id.compareTo(a.id);
  }

  static int _reportOrder(CoachReport a, CoachReport b) {
    final byTime = a.generatedAtMs.compareTo(b.generatedAtMs);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }
}
