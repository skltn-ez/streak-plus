import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';

import '../support/app_harness.dart';

String _today() => fuelDayKey(AppClock.today());
String _daysAgo(int n) =>
    fuelDayKey(AppClock.today().subtract(Duration(days: n)));

Future<NutritionController> _controller() async {
  final controller = NutritionController();
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  useEmptyStore();

  group('foods', () {
    test('addFood validates bounds and stores a standard food', () async {
      final c = await _controller();
      final food = await c.addFood(
        name: 'Dal',
        servingDesc: '1 bowl',
        kcal: 200,
        proteinG: 12,
        carbsG: 30,
        fatG: 4,
      );
      expect(food.kind, foodKindStandard);
      expect(c.foods, hasLength(1));
      expect(c.pickableFoods, hasLength(1));
      await expectLater(
        c.addFood(name: '', kcal: 1),
        throwsA(anything),
      );
      await expectLater(
        c.addFood(name: 'Bad', kcal: 99999),
        throwsA(anything),
      );
    });

    test('recipe components must be existing standard foods', () async {
      final c = await _controller();
      final dal = await c.addFood(name: 'Dal', kcal: 200);
      final recipe = await c.addFood(
        kind: foodKindRecipe,
        name: 'Dal bhat',
        recipeServings: 4,
        components: [
          RecipeComponent(foodId: dal.id, quantityServings: 2, position: 0),
        ],
      );
      expect(recipe.isRecipe, isTrue);
      await expectLater(
        c.addFood(
          kind: foodKindRecipe,
          name: 'Bad recipe',
          recipeServings: 4,
          components: const [],
        ),
        throwsA(anything),
      );
      await expectLater(
        c.addFood(
          kind: foodKindRecipe,
          name: 'Ghost recipe',
          recipeServings: 4,
          components: const [
            RecipeComponent(foodId: 'nope', quantityServings: 1, position: 0),
          ],
        ),
        throwsA(anything),
      );
    });

    test('editing a seed food marks userModified; favouriting does not',
        () async {
      final c = await _controller();
      final seed = await c.addFood(name: 'Seed food', kcal: 100);
      // Simulate a seed row.
      final seeded = seed.copyWith(seedKey: 'seed_x', seedVersion: 1);
      await c.updateFood(seeded);
      final stored = c.foodById(seed.id)!;
      expect(stored.userModified, isFalse);

      // Favourite toggle alone must NOT mark userModified.
      await c.toggleFavourite(seed.id);
      expect(c.foodById(seed.id)!.userModified, isFalse);
      expect(c.foodById(seed.id)!.isFavourite, isTrue);

      // A nutrition edit does.
      final edited = c.foodById(seed.id)!.copyWith(kcal: 150);
      await c.updateFood(edited);
      expect(c.foodById(seed.id)!.userModified, isTrue);
      expect(c.foodById(seed.id)!.kcal, 150);
    });

    test('removeFood is refused while meals or recipes reference it',
        () async {
      final c = await _controller();
      final food = await c.addFood(name: 'Egg', kcal: 70);
      await c.addMeal(food: food, slot: mealSlotBreakfast, quantityServings: 2);
      expect(c.foodReferenceCount(food.id), 1);
      expect(await c.removeFood(food.id), isFalse);

      // Recipe component reference also blocks.
      final c2 = await _controller();
      final dal = await c2.addFood(name: 'Dal', kcal: 200);
      await c2.addFood(
        kind: foodKindRecipe,
        name: 'Dal bhat',
        recipeServings: 2,
        components: [
          RecipeComponent(foodId: dal.id, quantityServings: 1, position: 0),
        ],
      );
      expect(c2.foodReferenceCount(dal.id), 1);
      expect(await c2.removeFood(dal.id), isFalse);
    });
  });

  group('meals', () {
    test('addMeal snapshots per-serving values × quantity', () async {
      final c = await _controller();
      final food = await c.addFood(
        name: 'Rice',
        servingDesc: '1 cup',
        kcal: 200,
        proteinG: 4,
        carbsG: 45,
        fatG: 0.5,
      );
      final meal = await c.addMeal(
        food: food,
        slot: mealSlotLunch,
        quantityServings: 1.5,
      );
      expect(meal.localDate, _today());
      expect(meal.caloriesKcal, 300);
      expect(meal.carbsG, 67.5);
      expect(meal.kind, foodKindStandard);
      expect(meal.foodName, 'Rice');
      expect(c.dayTotals(_today()).kcal, 300);
    });

    test('editing the food never changes a past meal snapshot', () async {
      final c = await _controller();
      final food = await c.addFood(name: 'Dal', kcal: 200, proteinG: 12);
      final meal = await c.addMeal(
        food: food,
        slot: mealSlotDinner,
        quantityServings: 1,
      );
      await c.updateFood(food.copyWith(kcal: 999, proteinG: 99));
      final stored = c.meals.singleWhere((m) => m.id == meal.id);
      expect(stored.caloriesKcal, 200);
      expect(stored.proteinG, 12);
      expect(c.dayTotals(_today()).kcal, 200);
    });

    test('recipe meals log computed per-serving macros', () async {
      final c = await _controller();
      final dal = await c.addFood(name: 'Dal', kcal: 200, proteinG: 12);
      final rice = await c.addFood(name: 'Rice', kcal: 200, proteinG: 4);
      final recipe = await c.addFood(
        kind: foodKindRecipe,
        name: 'Dal bhat',
        recipeServings: 4,
        components: [
          RecipeComponent(foodId: dal.id, quantityServings: 2, position: 0),
          RecipeComponent(foodId: rice.id, quantityServings: 3, position: 1),
        ],
      );
      final meal = await c.addMeal(
        food: recipe,
        slot: mealSlotLunch,
        quantityServings: 2, // two recipe servings
      );
      // per-serving = (2×dal + 3×rice)/4 → ×2 qty = (2×dal + 3×rice)/2
      expect(meal.caloriesKcal, closeTo((2 * 200 + 3 * 200) / 2, 0.001));
      expect(meal.kind, foodKindRecipe);
    });

    test('quickAdd creates a quick food and logs one serving', () async {
      final c = await _controller();
      final meal = await c.quickAdd(
        kcal: 350,
        proteinG: 20,
        slot: mealSlotSnacks,
      );
      expect(meal.kind, foodKindQuick);
      expect(meal.caloriesKcal, 350);
      final food = c.foodById(meal.foodId)!;
      expect(food.kind, foodKindQuick);
      expect(food.isPickable, isFalse);
      expect(c.pickableFoods, isEmpty);
    });

    test('future localDates are rejected for meals and water', () async {
      final c = await _controller();
      final food = await c.addFood(name: 'X', kcal: 1);
      final future = fuelDayKey(AppClock.today().add(const Duration(days: 1)));
      await expectLater(
        c.addMeal(
          food: food,
          slot: mealSlotLunch,
          quantityServings: 1,
          localDate: future,
        ),
        throwsA(anything),
      );
      await expectLater(
        c.addWater(amountMl: 250, localDate: future),
        throwsA(anything),
      );
      await expectLater(
        c.setDayComplete(future, true),
        throwsA(anything),
      );
    });

    test('backdated meals store the chosen localDate', () async {
      final c = await _controller();
      final food = await c.addFood(name: 'X', kcal: 1);
      final day = _daysAgo(3);
      final meal = await c.addMeal(
        food: food,
        slot: mealSlotBreakfast,
        quantityServings: 1,
        localDate: day,
      );
      expect(meal.localDate, day);
      expect(c.mealsOn(day), hasLength(1));
      expect(c.dayTotals(day).kcal, closeTo(food.kcal, 0.001));
    });
  });

  group('copyMeals', () {
    test('duplicates rows with new ids, target day, same snapshots',
        () async {
      final c = await _controller();
      final food = await c.addFood(name: 'Dal', kcal: 200);
      final from = _daysAgo(2);
      final to = _daysAgo(1);
      await c.addMeal(
        food: food,
        slot: mealSlotLunch,
        quantityServings: 2,
        localDate: from,
      );
      await c.addMeal(
        food: food,
        slot: mealSlotDinner,
        quantityServings: 1,
        localDate: from,
      );
      final preview = c.copyMealsPreview(from);
      expect(preview.count, 2);
      expect(preview.totals.kcal, 600);

      final copied = await c.copyMeals(from, to);
      expect(copied, 2);
      final target = c.mealsOn(to);
      expect(target, hasLength(2));
      for (final meal in target) {
        expect(meal.localDate, to);
        expect(meal.foodId, food.id);
        expect(meal.caloriesKcal, meal.quantityServings == 2 ? 400 : 200);
      }
      // Source untouched; ids differ.
      expect(c.mealsOn(from), hasLength(2));
      expect(
        target.map((m) => m.id).toSet().intersection(
              c.mealsOn(from).map((m) => m.id).toSet(),
            ),
        isEmpty,
      );
    });

    test('copying onto a day with meals merges, never wipes', () async {
      final c = await _controller();
      final food = await c.addFood(name: 'X', kcal: 100);
      final from = _daysAgo(2);
      final to = _daysAgo(1);
      await c.addMeal(
        food: food,
        slot: mealSlotLunch,
        quantityServings: 1,
        localDate: from,
      );
      await c.addMeal(
        food: food,
        slot: mealSlotBreakfast,
        quantityServings: 1,
        localDate: to,
      );
      await c.copyMeals(from, to);
      expect(c.mealsOn(to), hasLength(2));
    });
  });

  group('day complete + averages', () {
    test('only marked days count toward averages', () async {
      final c = await _controller();
      final food = await c.addFood(name: 'X', kcal: 1000);
      final d1 = _daysAgo(1);
      final d2 = _daysAgo(2);
      await c.addMeal(
        food: food,
        slot: mealSlotLunch,
        quantityServings: 1,
        localDate: d1,
      );
      await c.addMeal(
        food: food,
        slot: mealSlotLunch,
        quantityServings: 1,
        localDate: d2,
      );
      // Nothing marked → no averages even though meals exist.
      expect(c.completeDayAverages(days: 7), isNull);
      await c.setDayComplete(d1, true);
      expect(c.isDayComplete(d1), isTrue);
      final avg = c.completeDayAverages(days: 7)!;
      expect(avg.days, 1);
      expect(avg.kcal, 1000);
      // Mark second day → both count.
      await c.setDayComplete(d2, true);
      expect(c.completeDayAverages(days: 7)!.days, 2);
      // Unmark → back to one.
      await c.setDayComplete(d1, false);
      expect(c.isDayComplete(d1), isFalse);
      expect(c.completeDayAverages(days: 7)!.days, 1);
    });

    test('daysWithMeals and recentFoods derive from logs', () async {
      final c = await _controller();
      final food = await c.addFood(name: 'Rice', kcal: 200);
      final other = await c.addFood(name: 'Dal', kcal: 200);
      final day = _daysAgo(1);
      await c.addMeal(
        food: food,
        slot: mealSlotLunch,
        quantityServings: 1,
        localDate: day,
      );
      await c.addMeal(
        food: other,
        slot: mealSlotDinner,
        quantityServings: 1,
        localDate: day,
      );
      expect(c.daysWithMeals(), [day]);
      expect(c.recentFoods().map((f) => f.id).toSet(), {food.id, other.id});
    });
  });

  group('water', () {
    test('entries sum per day and respect bounds', () async {
      final c = await _controller();
      final day = _daysAgo(1);
      // plus: keep the returned entries — two adds can land in the same
      // millisecond, where the id tiebreak makes list order arbitrary.
      final first = await c.addWater(amountMl: 250, localDate: day);
      await c.addWater(amountMl: 500, localDate: day);
      expect(c.waterMlOn(day), 750);
      expect(c.waterOn(day), hasLength(2));
      await expectLater(c.addWater(amountMl: 0), throwsA(anything));
      await expectLater(c.addWater(amountMl: 5001), throwsA(anything));
      await c.removeWater(first.id);
      expect(c.waterMlOn(day), 500);
    });
  });
}
