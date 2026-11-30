import 'package:uuid/uuid.dart';

/// One stored coach chat message in the `plus_coach_messages` box
/// (Streak+ phase 4, docs/plus/phase-coach.md §5).
///
/// [role] is 'user' | 'assistant' | 'system_notice'. Assistant messages
/// carry the validated display [content] plus optional [suggestions] —
/// already bounds-checked data from `parseCoachJson`, never raw model
/// JSON. Each suggestion is a map
/// `{type:'target_change', title, calories?, proteinG?, carbsG?, fatG?, state}`
/// where `state` is 'pending' | 'accepted' | 'declined'; the user must
/// confirm before anything is applied (targets are append-only).
///
/// [errorKind] marks a failed assistant turn (a `CoachErrorKind` name) so
/// the inline error + retry survives reloads. [incomplete] marks a reply
/// cut off mid-stream.
///
/// Every record keeps its own [localDate] ('YYYY-MM-DD' in the user's
/// time zone at log time) — never derived later from a timestamp.
class CoachChatMessage {
  const CoachChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAtMs,
    required this.localDate,
    this.conversationId = '',
    this.incomplete = false,
    this.errorKind,
    this.errorStatus,
    this.suggestions = const [],
  });

  static const _ids = Uuid();

  static const roleUser = 'user';
  static const roleAssistant = 'assistant';
  static const roleSystemNotice = 'system_notice';

  final String id;
  final String role;
  final String content;

  /// Epoch milliseconds.
  final int createdAtMs;

  /// 'YYYY-MM-DD' stored at creation.
  final String localDate;

  /// Owning [CoachConversation] id. Empty only on rows written before
  /// conversations existed — `LocalStore.migrateCoachConversations`
  /// assigns them to a single migrated conversation.
  final String conversationId;

  /// True when the reply was cut off (stream ended without [DONE] or the
  /// user stopped mid-flight and partial text was kept).
  final bool incomplete;

  /// `CoachErrorKind` name when this assistant turn failed; null on
  /// success. UI shows the mapped `plus_coach_err_*` text + retry.
  final String? errorKind;

  /// HTTP status behind [errorKind] when there was one (for the
  /// `{code}` placeholder of `plus_coach_err_generic`).
  final int? errorStatus;

  /// Validated suggestion maps (see class doc); empty for plain turns.
  final List<Map<String, Object?>> suggestions;

  bool get isUser => role == roleUser;
  bool get isAssistant => role == roleAssistant;

  CoachChatMessage copyWith({
    String? content,
    String? conversationId,
    bool? incomplete,
    String? errorKind,
    int? errorStatus,
    bool clearError = false,
    List<Map<String, Object?>>? suggestions,
  }) =>
      CoachChatMessage(
        id: id,
        role: role,
        content: content ?? this.content,
        createdAtMs: createdAtMs,
        localDate: localDate,
        conversationId: conversationId ?? this.conversationId,
        incomplete: incomplete ?? this.incomplete,
        errorKind: clearError ? null : (errorKind ?? this.errorKind),
        errorStatus: clearError ? null : (errorStatus ?? this.errorStatus),
        suggestions: suggestions ?? this.suggestions,
      );

  /// Creates a message stamped with [localDate] (defaults handled by the
  /// caller — usually `fuelDayKey(AppClock.today())`).
  factory CoachChatMessage.create({
    required String role,
    required String content,
    required String localDate,
    String conversationId = '',
    int? createdAtMs,
    bool incomplete = false,
    String? errorKind,
    int? errorStatus,
    List<Map<String, Object?>> suggestions = const [],
  }) =>
      CoachChatMessage(
        id: _ids.v4(),
        role: role,
        content: content,
        createdAtMs: createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
        localDate: localDate,
        conversationId: conversationId,
        incomplete: incomplete,
        errorKind: errorKind,
        errorStatus: errorStatus,
        suggestions: suggestions,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'role': role,
        'content': content,
        'createdAtMs': createdAtMs,
        'localDate': localDate,
        'conversationId': conversationId,
        'incomplete': incomplete,
        'errorKind': errorKind,
        'errorStatus': errorStatus,
        'suggestions': [for (final s in suggestions) Map.of(s)],
      };

  /// Tolerant parser: throws [FormatException] on structurally bad rows
  /// so `LocalStore` readers and backup collectors skip them. Suggestion
  /// entries that are not maps are dropped rather than failing the row.
  factory CoachChatMessage.fromMap(Map<String, dynamic> map) {
    String field(String key) {
      final value = map[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('coach message $key missing');
      }
      return value;
    }

    final rawSuggestions = map['suggestions'];
    final suggestions = <Map<String, Object?>>[];
    if (rawSuggestions is List) {
      for (final item in rawSuggestions) {
        if (item is! Map) continue;
        suggestions.add(
          Map<String, Object?>.from(item.map(
            (k, v) => MapEntry(k.toString(), v is num || v is String || v is bool ? v : v?.toString()),
          )),
        );
      }
    }

    final errorKind = map['errorKind'];
    return CoachChatMessage(
      id: field('id'),
      role: field('role'),
      content: map['content'] is String ? map['content'] as String : '',
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
      localDate: field('localDate'),
      conversationId: map['conversationId'] is String
          ? map['conversationId'] as String
          : '',
      incomplete: map['incomplete'] == true,
      errorKind: errorKind is String && errorKind.isNotEmpty ? errorKind : null,
      errorStatus: (map['errorStatus'] as num?)?.toInt(),
      suggestions: suggestions,
    );
  }
}
