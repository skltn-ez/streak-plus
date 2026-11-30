import 'dart:convert';

/// Coach-proposed actions parsed from model output (Streak+ phase-coach
/// §8, FLIGHTDECK PLAN §9.4).
///
/// Pure Dart — no Flutter, no Hive, no network. The UI lane turns an
/// accepted [CoachTargetChange] into `FuelController.addTarget` args;
/// **the app never applies a suggestion without the user confirming**.
///
/// v1 supports exactly one actionable type: `target_change`.

/// Maximum accepted size of a coach response payload, checked before
/// parsing (PLAN §9.4 default 16 KB).
const coachMaxResponseBytes = 16 * 1024;

/// Sanity bounds for a proposed target change (phase-coach §8).
const coachTargetChangeCalorieDelta = 400;
const coachTargetChangeMaxMacroG = 500;

/// Maximum suggestions kept from one reply — extra entries are dropped.
const coachMaxSuggestions = 8;

/// A validated `target_change` suggestion. Every field is nullable:
/// null means "leave this target field unchanged" (partial updates are
/// allowed). Values are absolute targets, not deltas.
class CoachTargetChange {
  const CoachTargetChange({
    this.title = '',
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
  });

  /// Short human-readable label for the confirm card.
  final String title;

  final int? calories;
  final int? proteinG;
  final int? carbsG;
  final int? fatG;

  /// True when at least one target field would change.
  bool get hasChanges =>
      calories != null || proteinG != null || carbsG != null || fatG != null;

  /// The patch the UI lane feeds to `FuelController.addTarget`.
  /// `effectiveFrom` is decided by the caller (tomorrow's localDate) —
  /// targets are append-only.
  ({int? calories, int? proteinG, int? carbsG, int? fatG}) toTargetPatch() =>
      (
        calories: calories,
        proteinG: proteinG,
        carbsG: carbsG,
        fatG: fatG,
      );
}

/// One validated suggestion. v1 has a single kind; [CoachTargetChange] is
/// exposed via [targetChange]. Unknown types never reach this class —
/// [CoachSuggestion.tryParse] returns null for them.
class CoachSuggestion {
  const CoachSuggestion._({required this.targetChange});

  final CoachTargetChange targetChange;

  /// Parses one suggestion object. Returns null — the caller drops it —
  /// when [raw] is oversized, not a `target_change`, or has a malformed /
  /// out-of-bounds payload.
  ///
  /// Accepted shape (fields may also live under a `payload` sub-map):
  /// ```json
  /// {"type":"target_change","title":"...",
  ///  "calories":1800,"proteinG":140,"carbsG":180,"fatG":60}
  /// ```
  ///
  /// Bounds (phase-coach §8): calories within ±[coachTargetChangeCalorieDelta]
  /// of [currentCalories] and > 0; each macro 0–[coachTargetChangeMaxMacroG];
  /// at least one field present.
  static CoachSuggestion? tryParse(
    Map<String, dynamic> raw, {
    required int currentCalories,
  }) {
    // Size guard on the already-decoded object (the raw text size is
    // checked earlier in parseCoachJson; this keeps tryParse safe when
    // called directly). Unencodable values (NaN, infinity, cycles) are
    // malformed → reject.
    final int encodedLength;
    try {
      encodedLength = utf8.encode(jsonEncode(raw)).length;
    } catch (_) {
      return null;
    }
    if (encodedLength > coachMaxResponseBytes) return null;

    final type = raw['type'];
    if (type != 'target_change') return null;

    // Fields may sit at top level or inside a `payload` object; payload
    // wins on conflicts.
    final payload = raw['payload'];
    final merged = <String, dynamic>{...raw};
    if (payload is Map) {
      for (final entry in payload.entries) {
        merged[entry.key.toString()] = entry.value;
      }
    }

    final titleRaw = merged['title'];
    final title = titleRaw is String ? titleRaw : '';

    final calories = _targetInt(merged['calories'], currentCalories);
    if (merged.containsKey('calories') && calories == null) return null;
    final proteinG = _macroInt(merged['proteinG']);
    if (merged.containsKey('proteinG') && proteinG == null) return null;
    final carbsG = _macroInt(merged['carbsG']);
    if (merged.containsKey('carbsG') && carbsG == null) return null;
    final fatG = _macroInt(merged['fatG']);
    if (merged.containsKey('fatG') && fatG == null) return null;

    final change = CoachTargetChange(
      title: title,
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
    );
    if (!change.hasChanges) return null;
    return CoachSuggestion._(targetChange: change);
  }

  /// Validates an absolute calorie target: positive and within
  /// ±[coachTargetChangeCalorieDelta] of the current target.
  static int? _targetInt(Object? value, int currentCalories) {
    final parsed = _asInt(value);
    if (parsed == null) return null;
    if ((parsed - currentCalories).abs() > coachTargetChangeCalorieDelta) {
      return null;
    }
    return parsed > 0 ? parsed : null;
  }

  /// Validates a macro target: 0–[coachTargetChangeMaxMacroG] grams.
  static int? _macroInt(Object? value) {
    final parsed = _asInt(value);
    if (parsed == null) return null;
    if (parsed < 0 || parsed > coachTargetChangeMaxMacroG) return null;
    return parsed;
  }

  /// Accepts int/double (finite, integral after rounding is NOT required —
  /// grams may be fractional in model output; we round to whole grams).
  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is double && value.isFinite) return value.round();
    if (value is num && value.isFinite) return value.toInt();
    return null;
  }
}

/// Result of [parseCoachJson]: either a structured [CoachAssistantReply]
/// or a [CoachPlainMessage] fallback (the raw text shown as a normal
/// message — never an error state for a usable answer, PLAN §9.6).
sealed class CoachResponse {
  const CoachResponse();
}

/// A validated coach reply: display [message] plus accepted
/// [suggestions] (already bounds-checked; the UI still requires user
/// confirmation before applying anything).
class CoachAssistantReply extends CoachResponse {
  const CoachAssistantReply({required this.message, this.suggestions = const []});

  final String message;
  final List<CoachSuggestion> suggestions;
}

/// Fallback: the model's text could not be parsed as a v1 JSON envelope,
/// so the whole text is treated as a plain chat message.
class CoachPlainMessage extends CoachResponse {
  const CoachPlainMessage(this.text);

  final String text;
}

/// Leniently parses a coach response (PLAN §9.4 / COACH-PLAN §4):
/// - oversized payloads (> [coachMaxResponseBytes]) → plain message;
/// - ```json fences and surrounding prose tolerated by extracting the
///   first `{` … last `}` span;
/// - `schema_version` must equal 1, `message` must be a string —
///   otherwise the whole text falls back to [CoachPlainMessage];
/// - each suggestion is validated through [CoachSuggestion.tryParse];
///   unknown types / malformed payloads are dropped, not fatal;
/// - total parse failure → [CoachPlainMessage] with the raw text.
///
/// [currentCalories] is the calorie target in effect today; required to
/// validate `target_change` calories bounds. Pass null when no target
/// exists — `target_change` suggestions are then dropped (they cannot be
/// bounds-checked).
CoachResponse parseCoachJson(
  String raw, {
  int? currentCalories,
}) {
  if (utf8.encode(raw).length > coachMaxResponseBytes) {
    return CoachPlainMessage(raw);
  }

  final start = raw.indexOf('{');
  final end = raw.lastIndexOf('}');
  if (start < 0 || end <= start) return CoachPlainMessage(raw);

  final Object? decoded;
  try {
    decoded = jsonDecode(raw.substring(start, end + 1));
  } catch (_) {
    return CoachPlainMessage(raw);
  }
  if (decoded is! Map) return CoachPlainMessage(raw);

  final envelope = Map<String, dynamic>.from(decoded);
  final version = envelope['schema_version'];
  if (version is! num || version != 1) return CoachPlainMessage(raw);

  final message = envelope['message'];
  if (message is! String) return CoachPlainMessage(raw);

  final suggestions = <CoachSuggestion>[];
  final rawSuggestions = envelope['suggestions'];
  if (rawSuggestions is List) {
    for (final item in rawSuggestions) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      // Without a current calorie target we cannot bounds-check a
      // proposed calorie value — drop the suggestion rather than guess.
      if (currentCalories == null && _mentionsCalories(map)) continue;
      final parsed = CoachSuggestion.tryParse(
        map,
        currentCalories: currentCalories ?? 0,
      );
      if (parsed != null) {
        suggestions.add(parsed);
        if (suggestions.length >= coachMaxSuggestions) break;
      }
    }
  }

  return CoachAssistantReply(message: message, suggestions: suggestions);
}

/// True when [map] proposes a calorie value at top level or inside
/// `payload`.
bool _mentionsCalories(Map<String, dynamic> map) {
  if (map.containsKey('calories')) return true;
  final payload = map['payload'];
  return payload is Map && payload.containsKey('calories');
}
