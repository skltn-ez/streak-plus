import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/food_log_day.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/water_entry.dart';

FoodItem _food({
  String id = 'f1',
  String kind = foodKindStandard,
  String name = 'Rice',
  String servingDesc = '1 cup',
  double kcal = 200,
  double proteinG = 4,
  double carbsG = 45,
  double fatG = 0.5,
  bool isFavourite = false,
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
      servingDesc: servingDesc,
      kcal: kcal,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      isFavourite: isFavourite,
      seedKey: seedKey,
      seedVersion: seedVersion,
      userModified: userModified,
      recipeServings: recipeServings,
      components: components,
      createdAt: 1000,
      updatedAt: 2000,
    );

MealEntry _meal({
  String id = 'm1',
  String localDate = '2025-06-15',
  String slot = mealSlotLunch,
  String foodId = 'f1',
  String kind = foodKindStandard,
  String foodName = 'Rice',
  double quantityServings = 1.5,
}) =>
    MealEntry(
      id: id,
      localDate: localDate,
      slot: slot,
      foodId: foodId,
      kind: kind,
      foodName: foodName,
      servingDesc: '1 cup',
      quantityServings: quantityServings,
      caloriesKcal: 300,
      proteinG: 6,
      carbsG: 67.5,
      fatG: 0.75,
      createdAt: 1000,
      updatedAt: 2000,
    );

void main() {
  group('FoodItem', () {
    test('standard food round-trips every field', () {
      final food = _food(
        isFavourite: true,
        seedKey: 'rice',
        seedVersion: 3,
      );
      final back = FoodItem.fromMap(food.toMap());
      expect(back.id, food.id);
      expect(back.kind, foodKindStandard);
      expect(back.name, food.name);
      expect(back.servingDesc, food.servingDesc);
      expect(back.kcal, food.kcal);
      expect(back.isFavourite, isTrue);
      expect(back.seedKey, 'rice');
      expect(back.seedVersion, 3);
      expect(back.userModified, isFalse);
      expect(back.createdAt, 1000);
      expect(back.updatedAt, 2000);
    });

    test('recipe round-trips servings + ordered components', () {
      final food = _food(
        kind: foodKindRecipe,
        name: 'Dal bhat',
        recipeServings: 4,
        components: const [
          RecipeComponent(foodId: 'dal', quantityServings: 2, position: 1),
          RecipeComponent(foodId: 'rice', quantityServings: 3, position: 0),
        ],
      );
      final back = FoodItem.fromMap(food.toMap());
      expect(back.isRecipe, isTrue);
      expect(back.recipeServings, 4);
      // fromMap sorts components by position.
      expect(back.components!.map((c) => c.foodId), ['rice', 'dal']);
      expect(back.components!.first.quantityServings, 3);
    });

    test('quick food round-trips', () {
      final food = _food(kind: foodKindQuick, name: 'Quick add');
      final back = FoodItem.fromMap(food.toMap());
      expect(back.kind, foodKindQuick);
      expect(back.isPickable, isFalse);
    });

    test('malformed records throw so readers skip them', () {
      expect(() => FoodItem.fromMap({'kind': 'snack'}), throwsA(anything));
      expect(
        () => FoodItem.fromMap(_food(name: '').toMap()),
        throwsA(anything),
      );
      expect(
        () => FoodItem.fromMap(_food(kcal: 99999).toMap()),
        throwsA(anything),
      );
      expect(
        () => FoodItem.fromMap(
          _food(kind: foodKindRecipe, name: 'R').toMap(),
        ),
        throwsA(anything), // recipe without components/servings
      );
      expect(
        () => FoodItem.fromMap(
          _food(components: const [
            RecipeComponent(foodId: 'x', quantityServings: 1, position: 0),
          ]).toMap(),
        ),
        throwsA(anything), // components on a non-recipe
      );
    });
  });

  group('MealEntry', () {
    test('toMap → fromMap round-trips the snapshot', () {
      final back = MealEntry.fromMap(_meal().toMap());
      expect(back.id, 'm1');
      expect(back.localDate, '2025-06-15');
      expect(back.slot, mealSlotLunch);
      expect(back.foodId, 'f1');
      expect(back.quantityServings, 1.5);
      expect(back.caloriesKcal, 300);
      expect(back.carbsG, 67.5);
      expect(back.createdAt, 1000);
    });

    test('bad slot, day key or bounds throw', () {
      expect(
        () => MealEntry.fromMap(_meal(slot: 'brunch').toMap()),
        throwsA(anything),
      );
      expect(
        () => MealEntry.fromMap(_meal(localDate: '15-06-2025').toMap()),
        throwsA(anything),
      );
      expect(
        () => MealEntry.fromMap(_meal(quantityServings: 0).toMap()),
        throwsA(anything),
      );
      expect(
        () => MealEntry.fromMap(_meal(quantityServings: 101).toMap()),
        throwsA(anything),
      );
    });
  });

  group('FoodLogDay + WaterEntry', () {
    test('log day round-trips keyed by localDate', () {
      const day = FoodLogDay(localDate: '2025-06-15', markedAt: 777);
      final back = FoodLogDay.fromMap(day.toMap());
      expect(back.localDate, '2025-06-15');
      expect(back.markedAt, 777);
      expect(() => FoodLogDay.fromMap({'localDate': 'junk'}), throwsA(anything));
    });

    test('water entry round-trips and bounds ml', () {
      const entry = WaterEntry(
        id: 'w1',
        localDate: '2025-06-15',
        amountMl: 500,
        createdAt: 1,
        updatedAt: 2,
      );
      final back = WaterEntry.fromMap(entry.toMap());
      expect(back.amountMl, 500);
      expect(
        () => WaterEntry.fromMap(
          const WaterEntry(
            id: 'w',
            localDate: '2025-06-15',
            amountMl: 0,
            createdAt: 1,
            updatedAt: 1,
          ).toMap(),
        ),
        throwsA(anything),
      );
      expect(
        () => WaterEntry.fromMap(
          const WaterEntry(
            id: 'w',
            localDate: '2025-06-15',
            amountMl: 5001,
            createdAt: 1,
            updatedAt: 1,
          ).toMap(),
        ),
        throwsA(anything),
      );
    });
  });
}
