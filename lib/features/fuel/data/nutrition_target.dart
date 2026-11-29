import 'package:streak/features/fuel/data/fuel_dates.dart';

/// One append-only nutrition target row in the `plus_targets` box.
///
/// Rows are never edited or deleted in phase 1; a new row with a later
/// [effectiveFrom] supersedes earlier ones for that date onward.
///
/// JSON: `{id, effectiveFrom, calories, proteinG, carbsG, fatG, createdAt}`
/// with `effectiveFrom` 'YYYY-MM-DD' and `createdAt` epoch milliseconds.
class NutritionTarget {
  const NutritionTarget({
    required this.id,
    required this.effectiveFrom,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.createdAt,
  });

  final String id;

  /// First 'YYYY-MM-DD' this target applies to.
  final String effectiveFrom;

  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;

  /// Epoch milliseconds; breaks ties between rows sharing [effectiveFrom].
  final int createdAt;

  /// Daily macros in grams/kcal as the user confirmed them.
  int get kcalFromMacros => proteinG * 4 + carbsG * 4 + fatG * 9;

  Map<String, dynamic> toMap() => {
        'id': id,
        'effectiveFrom': effectiveFrom,
        'calories': calories,
        'proteinG': proteinG,
        'carbsG': carbsG,
        'fatG': fatG,
        'createdAt': createdAt,
      };

  factory NutritionTarget.fromMap(Map<String, dynamic> map) {
    final effectiveFrom = map['effectiveFrom'] as String;
    requireFuelDayKey(effectiveFrom); // throws on malformed day keys
    return NutritionTarget(
      id: map['id'] as String,
      effectiveFrom: effectiveFrom,
      calories: (map['calories'] as num?)?.toInt() ?? 0,
      proteinG: (map['proteinG'] as num?)?.toInt() ?? 0,
      carbsG: (map['carbsG'] as num?)?.toInt() ?? 0,
      fatG: (map['fatG'] as num?)?.toInt() ?? 0,
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Resolves which target applies on [localDate] ('YYYY-MM-DD'):
/// the row with the latest `effectiveFrom <= localDate`; ties on
/// `effectiveFrom` go to the row with the latest `createdAt` (then `id`,
/// for determinism). Rows effective in the future are invisible.
/// Returns null when no row covers the date.
NutritionTarget? resolveNutritionTarget(
  Iterable<NutritionTarget> targets,
  String localDate,
) {
  NutritionTarget? best;
  for (final target in targets) {
    if (target.effectiveFrom.compareTo(localDate) > 0) continue;
    final current = best;
    if (current == null ||
        target.effectiveFrom.compareTo(current.effectiveFrom) > 0 ||
        (target.effectiveFrom == current.effectiveFrom &&
            (target.createdAt > current.createdAt ||
                (target.createdAt == current.createdAt &&
                    target.id.compareTo(current.id) > 0)))) {
      best = target;
    }
  }
  return best;
}
