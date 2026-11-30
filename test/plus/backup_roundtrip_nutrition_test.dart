import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/food_log_day.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/water_entry.dart';
import 'package:streak/services/backup_service.dart';

import '../support/app_harness.dart';

FoodItem _food({
  String id = 'f1',
  String kind = foodKindStandard,
  String name = 'Dal',
  String? seedKey,
  int seedVersion = 0,
  bool userModified = false,
  int? recipeServings,
  List<RecipeComponent>? components,
}) =>
    FoodItem(
      id: id,
      kind: kind,
      name: name,
      servingDesc: '1 bowl',
      kcal: 200,
      proteinG: 12,
      carbsG: 30,
      fatG: 4,
      isFavourite: true,
      seedKey: seedKey,
      seedVersion: seedVersion,
      userModified: userModified,
      recipeServings: recipeServings,
      components: components,
      createdAt: 1000,
      updatedAt: 2000,
    );

MealEntry _meal(String id, String day) => MealEntry(
      id: id,
      localDate: day,
      slot: mealSlotLunch,
      foodId: 'f1',
      kind: foodKindStandard,
      foodName: 'Dal',
      servingDesc: '1 bowl',
      quantityServings: 1.5,
      caloriesKcal: 300,
      proteinG: 18,
      carbsG: 45,
      fatG: 6,
      createdAt: 1000,
      updatedAt: 2000,
    );

WaterEntry _water(String id, String day, int ml) => WaterEntry(
      id: id,
      localDate: day,
      amountMl: ml,
      createdAt: 1000,
      updatedAt: 2000,
    );

/// Same hand-built payload shape as backup_roundtrip_plus_test.dart, plus
/// the phase-2 nutrition keys.
String _exportedPayload() {
  final payload = {
    'app': 'streak',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'habits': const [],
    'plusFoods': LocalStore.readFoods().map((f) => f.toMap()).toList(),
    'plusMeals': LocalStore.readMeals().map((m) => m.toMap()).toList(),
    'plusFoodLogDays':
        LocalStore.readFoodLogDays().map((d) => d.toMap()).toList(),
    'plusWater':
        LocalStore.readWaterEntries().map((w) => w.toMap()).toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

Future<void> _seedNutrition() async {
  await LocalStore.writeFood(_food(seedKey: 'dal', seedVersion: 1));
  await LocalStore.writeFood(
    _food(
      id: 'r1',
      kind: foodKindRecipe,
      name: 'Dal bhat',
      recipeServings: 4,
      components: const [
        RecipeComponent(foodId: 'f1', quantityServings: 2, position: 0),
      ],
    ),
  );
  await LocalStore.writeMeal(_meal('m1', '2025-06-14'));
  await LocalStore.writeMeal(_meal('m2', '2025-06-14'));
  await LocalStore.writeMeal(_meal('m3', '2025-06-15'));
  await LocalStore.writeFoodLogDay(
    const FoodLogDay(localDate: '2025-06-14', markedAt: 5000),
  );
  await LocalStore.writeWaterEntry(_water('w1', '2025-06-14', 500));
  await LocalStore.writeWaterEntry(_water('w2', '2025-06-15', 250));
}

void main() {
  useEmptyStore();

  test('foods, meals, log days and water survive export → parse → import',
      () async {
    await _seedNutrition();
    final data = BackupService.parse(_exportedPayload());

    expect(data.skipped, 0);
    expect(data.foods, hasLength(2));
    expect(data.meals, hasLength(3));
    expect(data.foodLogDays, hasLength(1));
    expect(data.waterEntries, hasLength(2));

    final seed = data.foods.firstWhere((f) => f.seedKey == 'dal');
    expect(seed.userModified, isFalse);
    expect(seed.isFavourite, isTrue);
    final recipe = data.foods.firstWhere((f) => f.isRecipe);
    expect(recipe.recipeServings, 4);
    expect(recipe.components!.single.foodId, 'f1');

    expect(data.meals.first.caloriesKcal, 300);
    expect(data.meals.first.quantityServings, 1.5);
    expect(data.foodLogDays.single.localDate, '2025-06-14');
    expect(data.waterEntries.map((w) => w.amountMl), containsAll([500, 250]));

    // Import path: wipe, then write the parsed records back.
    await LocalStore.wipeContent();
    expect(LocalStore.readFoods(), isEmpty);
    for (final food in data.foods) {
      await LocalStore.writeFood(food);
    }
    for (final meal in data.meals) {
      await LocalStore.writeMeal(meal);
    }
    for (final day in data.foodLogDays) {
      await LocalStore.writeFoodLogDay(day);
    }
    for (final entry in data.waterEntries) {
      await LocalStore.writeWaterEntry(entry);
    }

    expect(LocalStore.readFoods(), hasLength(2));
    expect(LocalStore.readMeals(), hasLength(3));
    expect(LocalStore.readFoodLogDays(), hasLength(1));
    expect(LocalStore.readWaterEntries(), hasLength(2));
    final back = LocalStore.food('r1')!;
    expect(back.components!.single.quantityServings, 2);
  });

  test('a backup holding only nutrition data is not treated as empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusMeals': [_meal('m1', '2025-06-15').toMap()],
      'plusFoodLogDays': [
        const FoodLogDay(localDate: '2025-06-15', markedAt: 1).toMap(),
      ],
    });
    final data = BackupService.parse(raw);
    expect(data.meals, hasLength(1));
    expect(data.isEmpty, isFalse);
  });

  test('old payloads without nutrition keys still parse empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': [testHabit(id: 'h1', name: 'H').toMap()],
      'todos': const [],
    });
    final data = BackupService.parse(raw);
    expect(data.foods, isEmpty);
    expect(data.meals, isEmpty);
    expect(data.foodLogDays, isEmpty);
    expect(data.waterEntries, isEmpty);
    expect(data.skipped, 0);
  });

  test('malformed nutrition records are skipped, not fatal', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusFoods': [
        _food().toMap(),
        {'kind': 'bogus'},
      ],
      'plusMeals': [
        _meal('m1', '2025-06-15').toMap(),
        {'slot': 'brunch'},
      ],
      'plusWater': [
        _water('w1', '2025-06-15', 300).toMap(),
        {'amountMl': 'lots'},
      ],
    });
    final data = BackupService.parse(raw);
    expect(data.foods, hasLength(1));
    expect(data.meals, hasLength(1));
    expect(data.waterEntries, hasLength(1));
    expect(data.skipped, 3);
  });
}
