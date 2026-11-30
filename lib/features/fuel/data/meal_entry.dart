import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';

/// Meal slots in display order (phase-2 spec: breakfast → lunch → dinner →
/// snacks).
const mealSlotBreakfast = 'breakfast';
const mealSlotLunch = 'lunch';
const mealSlotDinner = 'dinner';
const mealSlotSnacks = 'snacks';
const mealSlots = [
  mealSlotBreakfast,
  mealSlotLunch,
  mealSlotDinner,
  mealSlotSnacks,
];

/// Upper bound for a logged meal's total kcal (100 servings × 2000 kcal —
/// generous; the per-serving bound lives on [FoodItem]).
const maxMealKcal = 200000.0;

/// Upper bound for a logged meal's total macro grams (100 × 500 g).
const maxMealMacroGrams = 50000.0;

/// Validates a meal slot.
String requireMealSlot(Object? value) {
  final slot = value as String?;
  if (slot == null || !mealSlots.contains(slot)) {
    throw const FormatException('unknown meal slot');
  }
  return slot;
}

double _requireTotal(Object? value, double max, String what) {
  final total = (value as num?)?.toDouble();
  if (total == null || !total.isFinite || total < 0 || total > max) {
    throw FormatException('$what out of bounds');
  }
  return total;
}

/// One logged food item in the `plus_meals` box (Streak+ phase 2).
///
/// The macro fields are a **snapshot**: they were computed at log time
/// from the food's per-serving values × [quantityServings], so editing or
/// deleting the food later never changes history. `kind` is the food's
/// kind at log time so the UI can label `kind='quick'` rows "Quick add".
///
/// JSON: `{id, localDate, slot, foodId, kind, foodName, servingDesc,
///   quantityServings, caloriesKcal, proteinG, carbsG, fatG, createdAt,
///   updatedAt}` with `localDate` 'YYYY-MM-DD' (stored at logging time,
/// never derived later) and timestamps epoch milliseconds.
class MealEntry {
  const MealEntry({
    required this.id,
    required this.localDate,
    required this.slot,
    required this.foodId,
    required this.kind,
    required this.foodName,
    required this.servingDesc,
    required this.quantityServings,
    required this.caloriesKcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;

  /// 'YYYY-MM-DD' in the user's time zone at the moment of logging.
  final String localDate;

  /// 'breakfast' | 'lunch' | 'dinner' | 'snacks'.
  final String slot;

  /// The food this meal was logged from (may since have been edited or
  /// deleted — the snapshot fields below keep history stable).
  final String foodId;

  /// The food's kind at log time ('standard' | 'recipe' | 'quick').
  final String kind;

  /// Display snapshots.
  final String foodName;
  final String servingDesc;

  /// Servings logged, (0, 100].
  final double quantityServings;

  /// TOTALS for [quantityServings] — not per-serving values.
  final double caloriesKcal;
  final double proteinG;
  final double carbsG;
  final double fatG;

  /// Epoch milliseconds.
  final int createdAt;
  final int updatedAt;

  MealEntry copyWith({
    String? localDate,
    String? slot,
    String? foodId,
    String? kind,
    String? foodName,
    String? servingDesc,
    double? quantityServings,
    double? caloriesKcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    int? updatedAt,
  }) =>
      MealEntry(
        id: id,
        localDate: localDate ?? this.localDate,
        slot: slot ?? this.slot,
        foodId: foodId ?? this.foodId,
        kind: kind ?? this.kind,
        foodName: foodName ?? this.foodName,
        servingDesc: servingDesc ?? this.servingDesc,
        quantityServings: quantityServings ?? this.quantityServings,
        caloriesKcal: caloriesKcal ?? this.caloriesKcal,
        proteinG: proteinG ?? this.proteinG,
        carbsG: carbsG ?? this.carbsG,
        fatG: fatG ?? this.fatG,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'localDate': localDate,
        'slot': slot,
        'foodId': foodId,
        'kind': kind,
        'foodName': foodName,
        'servingDesc': servingDesc,
        'quantityServings': quantityServings,
        'caloriesKcal': caloriesKcal,
        'proteinG': proteinG,
        'carbsG': carbsG,
        'fatG': fatG,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  /// Tolerant parser in the `WeightEntry` style: throws on malformed
  /// data so `LocalStore` readers skip the record. `localDate` must be a
  /// valid 'YYYY-MM-DD' key; the "no future logging" rule is enforced by
  /// the controller, not here, so synced records are never dropped by a
  /// clock difference.
  factory MealEntry.fromMap(Map<String, dynamic> map) {
    final localDate = map['localDate'] as String;
    requireFuelDayKey(localDate); // throws on malformed day keys
    final kind = map['kind'];
    if (kind is! String || !foodKinds.contains(kind)) {
      throw const FormatException('meal kind missing or unknown');
    }
    return MealEntry(
      id: map['id'] as String,
      localDate: localDate,
      slot: requireMealSlot(map['slot']),
      foodId: map['foodId'] as String,
      kind: kind,
      foodName: requireFoodName(map['foodName']),
      servingDesc: requireServingDesc(map['servingDesc']),
      quantityServings: requireQuantityServings(map['quantityServings']),
      caloriesKcal: _requireTotal(map['caloriesKcal'], maxMealKcal, 'kcal'),
      proteinG: _requireTotal(map['proteinG'], maxMealMacroGrams, 'proteinG'),
      carbsG: _requireTotal(map['carbsG'], maxMealMacroGrams, 'carbsG'),
      fatG: _requireTotal(map['fatG'], maxMealMacroGrams, 'fatG'),
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
