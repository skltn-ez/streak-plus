import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/food_log_day.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';

/// kcal + macro totals for one serving or one day. `carbsG` is always
/// TOTAL carbs including fibre (label convention, phase-2 spec).
typedef MacroTotals = ({
  double kcal,
  double proteinG,
  double carbsG,
  double fatG,
});

/// Mean per-day totals over the marked-complete days in the window, plus
/// how many days were counted. Null-safe: callers check `days > 0`.
typedef DayMacroAverages = ({
  double kcal,
  double proteinG,
  double carbsG,
  double fatG,
  int days,
});

const zeroTotals = (kcal: 0.0, proteinG: 0.0, carbsG: 0.0, fatG: 0.0);

/// Per-serving macros of a recipe, computed on read from its components:
/// `Σ(component.quantityServings × component per-serving) ÷
/// recipeServings`. Never stored — editing a recipe only affects future
/// logs.
///
/// Returns null when the recipe is malformed or **any** component is
/// missing from [foodsById] or is not `kind='standard'` (nested recipes
/// and quick foods are not allowed as components). Returning null rather
/// than skipping the bad component is deliberate: a partial sum would
/// silently under-report the recipe's macros, so callers must refuse to
/// log it instead.
MacroTotals? recipePerServing(
  FoodItem recipe,
  Map<String, FoodItem> foodsById,
) {
  if (!recipe.isRecipe) return null;
  final servings = recipe.recipeServings;
  final components = recipe.components;
  if (servings == null || servings < 1 || components == null) return null;
  var kcal = 0.0;
  var proteinG = 0.0;
  var carbsG = 0.0;
  var fatG = 0.0;
  for (final component in components) {
    final food = foodsById[component.foodId];
    if (food == null || food.kind != foodKindStandard) return null;
    final per = foodPerServing(food, foodsById);
    if (per == null) return null;
    final factor = component.quantityServings / servings;
    kcal += per.kcal * factor;
    proteinG += per.proteinG * factor;
    carbsG += per.carbsG * factor;
    fatG += per.fatG * factor;
  }
  return (kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG);
}

/// Per-serving macros for any food: recipes are computed via
/// [recipePerServing]; standard and quick foods return their stored
/// fields. Null only when a recipe cannot be resolved (see above).
MacroTotals? foodPerServing(
  FoodItem food,
  Map<String, FoodItem> foodsById,
) {
  if (food.isRecipe) return recipePerServing(food, foodsById);
  if (food.kind == foodKindStandard || food.kind == foodKindQuick) {
    return (
      kcal: food.kcal,
      proteinG: food.proteinG,
      carbsG: food.carbsG,
      fatG: food.fatG,
    );
  }
  return null;
}

/// Sums the snapshot totals of [meals] — used for a single day or any
/// subset the caller grouped itself.
MacroTotals mealTotals(Iterable<MealEntry> meals) {
  var kcal = 0.0;
  var proteinG = 0.0;
  var carbsG = 0.0;
  var fatG = 0.0;
  for (final meal in meals) {
    kcal += meal.caloriesKcal;
    proteinG += meal.proteinG;
    carbsG += meal.carbsG;
    fatG += meal.fatG;
  }
  return (kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG);
}

/// Totals of the meals logged on [localDate] ('YYYY-MM-DD'). Meals for
/// other days are ignored; an unlogged day totals zero here — whether it
/// *counts* is decided by [completeDayAverages], not by this function.
MacroTotals dayTotals(Iterable<MealEntry> meals, String localDate) =>
    mealTotals(meals.where((m) => m.localDate == localDate));

/// Mean kcal/macros over the trailing [days]-day window ending at
/// [today] ('YYYY-MM-DD', defaults to the user's today), counting **only
/// days present in [logDays]** (marked complete). Unmarked days are
/// skipped — never zeroed (AGENTS data rule: unlogged ≠ zero).
///
/// A marked day with no meals contributes a real zero: the user asserted
/// the day was fully logged. Returns null when no marked day falls inside
/// the window.
DayMacroAverages? completeDayAverages(
  Iterable<MealEntry> meals,
  Iterable<FoodLogDay> logDays, {
  int days = 7,
  String? today,
}) {
  final end = fuelDayDate(today ?? fuelDayKey(AppClock.today()));
  final marked = {for (final day in logDays) day.localDate};
  final byDay = <String, List<MealEntry>>{};
  for (final meal in meals) {
    byDay.putIfAbsent(meal.localDate, () => []).add(meal);
  }
  var kcal = 0.0;
  var proteinG = 0.0;
  var carbsG = 0.0;
  var fatG = 0.0;
  var counted = 0;
  for (var i = 0; i < days; i++) {
    final key = fuelDayKey(end.subtract(Duration(days: i)));
    if (!marked.contains(key)) continue;
    counted++;
    final totals = mealTotals(byDay[key] ?? const <MealEntry>[]);
    kcal += totals.kcal;
    proteinG += totals.proteinG;
    carbsG += totals.carbsG;
    fatG += totals.fatG;
  }
  if (counted == 0) return null;
  return (
    kcal: kcal / counted,
    proteinG: proteinG / counted,
    carbsG: carbsG / counted,
    fatG: fatG / counted,
    days: counted,
  );
}

/// Distinct `foodId`s of [meals], most-recently-logged first (ties on
/// `createdAt` break by `localDate` then `id`), capped at [limit]. Used
/// for the "Recent" section of the food picker.
List<String> recentFoodIds(Iterable<MealEntry> meals, {int limit = 8}) {
  final sorted = meals.toList()
    ..sort((a, b) {
      final byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      final byDay = b.localDate.compareTo(a.localDate);
      return byDay != 0 ? byDay : b.id.compareTo(a.id);
    });
  final seen = <String>{};
  final out = <String>[];
  for (final meal in sorted) {
    if (!seen.add(meal.foodId)) continue;
    out.add(meal.foodId);
    if (out.length >= limit) break;
  }
  return out;
}
