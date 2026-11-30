import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/food_log_day.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';

FoodItem _food({
  required String id,
  String kind = foodKindStandard,
  double kcal = 100,
  double proteinG = 10,
  double carbsG = 20,
  double fatG = 5,
  int? recipeServings,
  List<RecipeComponent>? components,
}) =>
    FoodItem(
      id: id,
      kind: kind,
      name: id,
      servingDesc: '1 serving',
      kcal: kcal,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      recipeServings: recipeServings,
      components: components,
      createdAt: 1,
      updatedAt: 1,
    );

MealEntry _meal(
  String id,
  String day, {
  double kcal = 100,
  int createdAt = 1,
}) =>
    MealEntry(
      id: id,
      localDate: day,
      slot: mealSlotLunch,
      foodId: 'f',
      kind: foodKindStandard,
      foodName: 'Food',
      servingDesc: '1 serving',
      quantityServings: 1,
      caloriesKcal: kcal,
      proteinG: 10,
      carbsG: 20,
      fatG: 5,
      createdAt: createdAt,
      updatedAt: createdAt,
    );

FoodLogDay _mark(String day) => FoodLogDay(localDate: day, markedAt: 1);

void main() {
  group('recipePerServing / foodPerServing', () {
    test('computes Σ(component × qty) ÷ servings', () {
      final foods = {
        'dal': _food(id: 'dal', kcal: 200, proteinG: 12, carbsG: 30, fatG: 4),
        'rice': _food(id: 'rice', kcal: 200, proteinG: 4, carbsG: 45, fatG: 0.5),
        'recipe': _food(
          id: 'recipe',
          kind: foodKindRecipe,
          recipeServings: 4,
          components: const [
            RecipeComponent(foodId: 'dal', quantityServings: 2, position: 0),
            RecipeComponent(foodId: 'rice', quantityServings: 3, position: 1),
          ],
        ),
      };
      final per = recipePerServing(foods['recipe']!, foods)!;
      // dal: 2 × (200/4)=100kcal … per serving = (2×dal + 3×rice)/4
      expect(per.kcal, closeTo((2 * 200 + 3 * 200) / 4, 0.001));
      expect(per.proteinG, closeTo((2 * 12 + 3 * 4) / 4, 0.001));
      expect(per.carbsG, closeTo((2 * 30 + 3 * 45) / 4, 0.001));
      expect(per.fatG, closeTo((2 * 4 + 3 * 0.5) / 4, 0.001));
      expect(foodPerServing(foods['recipe']!, foods), isNotNull);
    });

    test('returns null on missing or non-standard component', () {
      final quick = _food(id: 'q', kind: foodKindQuick);
      final missing = _food(
        id: 'r1',
        kind: foodKindRecipe,
        recipeServings: 2,
        components: const [
          RecipeComponent(foodId: 'ghost', quantityServings: 1, position: 0),
        ],
      );
      expect(recipePerServing(missing, {}), isNull);
      final nested = _food(
        id: 'r2',
        kind: foodKindRecipe,
        recipeServings: 2,
        components: const [
          RecipeComponent(foodId: 'q', quantityServings: 1, position: 0),
        ],
      );
      expect(recipePerServing(nested, {'q': quick}), isNull);
    });

    test('standard and quick foods return stored values', () {
      final foods = {'s': _food(id: 's', kcal: 250)};
      expect(foodPerServing(foods['s']!, foods)!.kcal, 250);
    });
  });

  group('dayTotals / mealTotals', () {
    test('sums only the requested day', () {
      final meals = [
        _meal('a', '2025-06-14', kcal: 100),
        _meal('b', '2025-06-15', kcal: 250),
        _meal('c', '2025-06-15', kcal: 50),
      ];
      final totals = dayTotals(meals, '2025-06-15');
      expect(totals.kcal, 300);
      expect(totals.proteinG, 20);
      expect(dayTotals(meals, '2025-06-16').kcal, 0);
    });
  });

  group('completeDayAverages', () {
    test('counts only marked days; unmarked are skipped not zeroed', () {
      final today = fuelDayKey(AppClock.today());
      final yesterday = fuelDayKey(AppClock.today().subtract(const Duration(days: 1)));
      final meals = [
        _meal('a', yesterday, kcal: 2000),
        _meal('b', today, kcal: 1000),
      ];
      // Only yesterday marked → average is yesterday's 2000, not (2000+1000)/2.
      final avg = completeDayAverages(
        meals,
        [_mark(yesterday)],
        days: 7,
        today: today,
      )!;
      expect(avg.days, 1);
      expect(avg.kcal, 2000);
      expect(avg.proteinG, 10);
    });

    test('a marked day with no meals contributes a real zero', () {
      final today = fuelDayKey(AppClock.today());
      final yesterday = fuelDayKey(AppClock.today().subtract(const Duration(days: 1)));
      final meals = [_meal('a', yesterday, kcal: 2000)];
      final avg = completeDayAverages(
        meals,
        [_mark(yesterday), _mark(today)],
        days: 7,
        today: today,
      )!;
      expect(avg.days, 2);
      expect(avg.kcal, 1000); // (2000 + 0) / 2
    });

    test('returns null when no marked day is in the window', () {
      final today = fuelDayKey(AppClock.today());
      expect(
        completeDayAverages(const [], [_mark('2020-01-01')], days: 7, today: today),
        isNull,
      );
    });
  });

  group('recentFoodIds', () {
    MealEntry withFood(String id, String foodId, int createdAt, String day) =>
        MealEntry(
          id: id,
          localDate: day,
          slot: mealSlotLunch,
          foodId: foodId,
          kind: foodKindStandard,
          foodName: foodId,
          servingDesc: 's',
          quantityServings: 1,
          caloriesKcal: 1,
          proteinG: 0,
          carbsG: 0,
          fatG: 0,
          createdAt: createdAt,
          updatedAt: createdAt,
        );

    test('distinct ids, most-recent first, capped', () {
      final meals = [
        withFood('a', 'old', 1, '2025-06-14'),
        withFood('b', 'new', 9, '2025-06-15'),
        withFood('c', 'new', 9, '2025-06-15'), // same food logged twice
        withFood('d', 'mid', 5, '2025-06-15'),
      ];
      expect(recentFoodIds(meals), ['new', 'mid', 'old']);
      expect(recentFoodIds(meals, limit: 2), ['new', 'mid']);
    });
  });
}
