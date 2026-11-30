/// Coach settings record in the `plus_coach_settings` box (Streak+ phase 4,
/// docs/plus/phase-coach.md §2).
///
/// A single row keyed [coachSettingsRecordId] holds the coach's display
/// name, the optional personality hint appended to the system prompt, the
/// opt-in spending-summary toggle (default OFF — wallet data stays out of
/// the context entirely while off) and the PLAN §9.7 disclosure
/// acknowledgement timestamp. [updatedAt] lets folder sync pick the newer
/// row (last-writer-wins, same rule as `wallet_settings`/`plus_profile`).
library;

/// Box key of the single settings row.
const coachSettingsRecordId = 'settings';

/// Personality bound from the spec: optional free text, max 200 chars.
const maxCoachPersonalityLength = 200;

class CoachSettings {
  const CoachSettings({
    this.coachName = 'Coach',
    this.personality = '',
    this.shareSpendingWithCoach = false,
    // plus: context expansion — per-section "What the coach can see"
    // toggles. All default ON; spending stays the historical opt-in.
    this.shareHabitsWithCoach = true,
    this.shareTodosWithCoach = true,
    this.shareCalendarWithCoach = true,
    this.shareFocusWithCoach = true,
    this.disclosureAcceptedAt,
    this.updatedAt = 0,
  });

  /// Display name used across coach UI and passed to the system prompt.
  final String coachName;

  /// Optional style hint for the system prompt, ≤ [maxCoachPersonalityLength].
  final String personality;

  /// Opt-in: include the wallet spending summary in coach context.
  /// Default OFF.
  final bool shareSpendingWithCoach;

  /// plus: include habits (names, schedules, streaks, day notes) in the
  /// coach context. Default ON.
  final bool shareHabitsWithCoach;

  /// plus: include to-dos in the coach context. Default ON.
  final bool shareTodosWithCoach;

  /// plus: include today's/tomorrow's calendar events in the coach
  /// context (only while calendar sync is enabled + granted). Default ON.
  final bool shareCalendarWithCoach;

  /// plus: include this week's focus sessions in the coach context.
  /// Default ON.
  final bool shareFocusWithCoach;

  /// Epoch milliseconds of the first-use disclosure acceptance, or null.
  final int? disclosureAcceptedAt;

  /// Epoch milliseconds — folder sync picks the newer row.
  final int updatedAt;

  CoachSettings copyWith({
    String? coachName,
    String? personality,
    bool? shareSpendingWithCoach,
    bool? shareHabitsWithCoach,
    bool? shareTodosWithCoach,
    bool? shareCalendarWithCoach,
    bool? shareFocusWithCoach,
    int? disclosureAcceptedAt,
    bool clearDisclosure = false,
    int? updatedAt,
  }) =>
      CoachSettings(
        coachName: coachName ?? this.coachName,
        personality: personality ?? this.personality,
        shareSpendingWithCoach:
            shareSpendingWithCoach ?? this.shareSpendingWithCoach,
        shareHabitsWithCoach:
            shareHabitsWithCoach ?? this.shareHabitsWithCoach,
        shareTodosWithCoach:
            shareTodosWithCoach ?? this.shareTodosWithCoach,
        shareCalendarWithCoach:
            shareCalendarWithCoach ?? this.shareCalendarWithCoach,
        shareFocusWithCoach:
            shareFocusWithCoach ?? this.shareFocusWithCoach,
        disclosureAcceptedAt: clearDisclosure
            ? null
            : (disclosureAcceptedAt ?? this.disclosureAcceptedAt),
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'coachName': coachName,
        'personality': personality,
        'shareSpendingWithCoach': shareSpendingWithCoach,
        'shareHabitsWithCoach': shareHabitsWithCoach,
        'shareTodosWithCoach': shareTodosWithCoach,
        'shareCalendarWithCoach': shareCalendarWithCoach,
        'shareFocusWithCoach': shareFocusWithCoach,
        'disclosureAcceptedAt': disclosureAcceptedAt,
        'updatedAt': updatedAt,
      };

  /// Tolerant parser: missing keys fall back to defaults, wrong-typed
  /// values throw [FormatException] so the store reader can skip the row.
  factory CoachSettings.fromMap(Map<String, dynamic> map) {
    final name = map['coachName'];
    if (name != null && name is! String) {
      throw const FormatException('coach name not a string');
    }
    final trimmedName = (name as String?)?.trim();
    final personality = map['personality'];
    if (personality != null && personality is! String) {
      throw const FormatException('coach personality not a string');
    }
    final share = map['shareSpendingWithCoach'];
    if (share != null && share is! bool) {
      throw const FormatException('coach shareSpending not a bool');
    }
    // plus: section toggles — absent keys default ON (context expansion
    // rolled out enabled); present keys must be bools.
    bool sectionFlag(String key) {
      final value = map[key];
      if (value != null && value is! bool) {
        throw FormatException('coach $key not a bool');
      }
      return value != false;
    }
    final disclosure = map['disclosureAcceptedAt'];
    if (disclosure != null && disclosure is! num) {
      throw const FormatException('coach disclosure not a number');
    }
    final updatedAt = map['updatedAt'];
    if (updatedAt != null && updatedAt is! num) {
      throw const FormatException('coach updatedAt not a number');
    }
    return CoachSettings(
      coachName: trimmedName == null || trimmedName.isEmpty
          ? 'Coach'
          : trimmedName,
      personality: personality as String? ?? '',
      shareSpendingWithCoach: share == true,
      shareHabitsWithCoach: sectionFlag('shareHabitsWithCoach'),
      shareTodosWithCoach: sectionFlag('shareTodosWithCoach'),
      shareCalendarWithCoach: sectionFlag('shareCalendarWithCoach'),
      shareFocusWithCoach: sectionFlag('shareFocusWithCoach'),
      disclosureAcceptedAt: (disclosure as num?)?.toInt(),
      updatedAt: (updatedAt as num?)?.toInt() ?? 0,
    );
  }
}
