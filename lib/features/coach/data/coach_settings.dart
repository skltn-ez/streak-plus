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

  /// Epoch milliseconds of the first-use disclosure acceptance, or null.
  final int? disclosureAcceptedAt;

  /// Epoch milliseconds — folder sync picks the newer row.
  final int updatedAt;

  CoachSettings copyWith({
    String? coachName,
    String? personality,
    bool? shareSpendingWithCoach,
    int? disclosureAcceptedAt,
    bool clearDisclosure = false,
    int? updatedAt,
  }) =>
      CoachSettings(
        coachName: coachName ?? this.coachName,
        personality: personality ?? this.personality,
        shareSpendingWithCoach:
            shareSpendingWithCoach ?? this.shareSpendingWithCoach,
        disclosureAcceptedAt: clearDisclosure
            ? null
            : (disclosureAcceptedAt ?? this.disclosureAcceptedAt),
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'coachName': coachName,
        'personality': personality,
        'shareSpendingWithCoach': shareSpendingWithCoach,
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
      disclosureAcceptedAt: (disclosure as num?)?.toInt(),
      updatedAt: (updatedAt as num?)?.toInt() ?? 0,
    );
  }
}
