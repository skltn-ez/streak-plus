import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/food_log_day.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';
import 'package:streak/features/fuel/data/recipe_math.dart' as math;
import 'package:streak/features/fuel/data/water_entry.dart';
import 'package:uuid/uuid.dart';

/// Owns the Streak+ nutrition data (docs/plus/phase-2.md): the food library
/// (standard foods, recipes, quick-add rows), logged meals with their
/// immutable snapshots, day-complete marks and water entries.
///
/// Loads all four `plus_*` stores once, exposes them sorted plus derived
/// getters, and writes mutations through [LocalStore] so folder sync and
/// backups see the change stamps. Nutrition targets are NOT duplicated
/// here — callers resolve them through `FuelController.currentTargetFor`.
class NutritionController extends ChangeNotifier {
  NutritionController() {
    _foods = LocalStore.readFoods()..sort(_foodOrder);
    _meals = LocalStore.readMeals()..sort(_mealOrder);
    _logDays = {
      for (final day in LocalStore.readFoodLogDays()) day.localDate: day,
    };
    _water = LocalStore.readWaterEntries()..sort(_waterOrder);
    _rebuildIndex();
  }

  static const _ids = Uuid();

  late List<FoodItem> _foods;
  late List<MealEntry> _meals;
  late Map<String, FoodLogDay> _logDays;
  late List<WaterEntry> _water;
  late Map<String, FoodItem> _foodsById;

  // ---- raw state ------------------------------------------------------

  /// Every food row (standard, recipe and quick), name-sorted.
  List<FoodItem> get foods => List.unmodifiable(_foods);

  /// Foods the picker may offer: `standard` + `recipe`; `quick` rows are
  /// never pickable (FEATURES-v1.1).
  List<FoodItem> get pickableFoods =>
      List.unmodifiable(_foods.where((f) => f.isPickable));

  /// All logged meals, ordered by localDate, slot order, createdAt.
  List<MealEntry> get meals => List.unmodifiable(_meals);

  /// Day-complete marks keyed by 'YYYY-MM-DD'.
  Map<String, FoodLogDay> get logDays => Map.unmodifiable(_logDays);

  /// All water entries, ordered by localDate then createdAt.
  List<WaterEntry> get waterEntries => List.unmodifiable(_water);

  /// Direct lookup for recipe math and the food library.
  Map<String, FoodItem> get foodsById => Map.unmodifiable(_foodsById);

  FoodItem? foodById(String id) => _foodsById[id];

  // ---- derived ---------------------------------------------------------

  /// Meals logged on [localDate], in slot order then log order.
  List<MealEntry> mealsOn(String localDate) => List.unmodifiable(
        _meals.where((m) => m.localDate == localDate),
      );

  /// kcal/protein/carbs/fat totals of [localDate]'s meals. An unlogged
  /// day totals zero here — whether it *counts* is decided by
  /// [completeDayAverages], not by this getter.
  MacroTotals dayTotals(String localDate) =>
      mealTotals(_meals.where((m) => m.localDate == localDate));

  /// Total millilitres logged on [localDate].
  int waterMlOn(String localDate) => _water
      .where((w) => w.localDate == localDate)
      .fold(0, (sum, w) => sum + w.amountMl);

  /// Water entries of [localDate], oldest first.
  List<WaterEntry> waterOn(String localDate) => List.unmodifiable(
        _water.where((w) => w.localDate == localDate),
      );

  /// True when the user marked [localDate] fully logged. Only marked days
  /// count toward averages — unmarked ≠ zero.
  bool isDayComplete(String localDate) => _logDays.containsKey(localDate);

  /// Mean kcal/macros over the trailing [days]-day window counting only
  /// marked-complete days; null when none are marked.
  DayMacroAverages? completeDayAverages({int days = 7}) =>
      math.completeDayAverages(_meals, _logDays.values, days: days);

  /// Up to [limit] distinct recently-used foods, most-recent first.
  List<FoodItem> recentFoods({int limit = 8}) => [
        for (final id in recentFoodIds(_meals, limit: limit))
          if (_foodsById[id] case final food?) food,
      ];

  /// Favourited pickable foods, name-sorted.
  List<FoodItem> get favouriteFoods => List.unmodifiable(_foods.where(
        (f) => f.isFavourite && f.isPickable,
      ));

  /// Distinct 'YYYY-MM-DD' keys that have meals, newest first — feeds the
  /// copy-meals day picker.
  List<String> daysWithMeals() {
    final days = _meals.map((m) => m.localDate).toSet().toList()..sort();
    return days.reversed.toList();
  }

  /// Count + kcal/macro totals of [localDate]'s meals for the copy-meals
  /// preview. Null-safe: returns zero totals for a day without meals.
  ({int count, MacroTotals totals}) copyMealsPreview(String localDate) {
    final day = mealsOn(localDate);
    return (count: day.length, totals: mealTotals(day));
  }

  /// How many records would block deleting [foodId]: logged meals plus
  /// recipe components that reference it. UI shows this count when a
  /// delete is refused.
  int foodReferenceCount(String foodId) {
    var count = 0;
    for (final meal in _meals) {
      if (meal.foodId == foodId) count++;
    }
    for (final food in _foods) {
      if (food.components?.any((c) => c.foodId == foodId) ?? false) count++;
    }
    return count;
  }

  // ---- mutations: foods -------------------------------------------------

  /// Reloads all four stores (e.g. after a folder-sync pull).
  void reload() {
    _foods = LocalStore.readFoods()..sort(_foodOrder);
    _meals = LocalStore.readMeals()..sort(_mealOrder);
    _logDays = {
      for (final day in LocalStore.readFoodLogDays()) day.localDate: day,
    };
    _water = LocalStore.readWaterEntries()..sort(_waterOrder);
    _rebuildIndex();
    notifyListeners();
  }

  /// Creates a food. [kind] is 'standard' (default) or 'recipe'; quick
  /// rows are only created by [quickAdd]. Recipe foods must carry
  /// `recipeServings` + `components` referencing existing standard foods.
  /// Throws [ArgumentError] on invalid input; returns the saved food.
  Future<FoodItem> addFood({
    String kind = foodKindStandard,
    required String name,
    String servingDesc = '',
    double kcal = 0,
    double proteinG = 0,
    double carbsG = 0,
    double fatG = 0,
    int? recipeServings,
    List<RecipeComponent>? components,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final food = FoodItem(
      id: _ids.v4(),
      kind: kind,
      name: name,
      servingDesc: servingDesc,
      kcal: kcal,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      recipeServings: recipeServings,
      components: components,
      createdAt: now,
      updatedAt: now,
    );
    _validateFood(food);
    _foods.add(food);
    _foods.sort(_foodOrder);
    _rebuildIndex();
    notifyListeners();
    await LocalStore.writeFood(food);
    return food;
  }

  /// Replaces an existing food (same id; bumps `updatedAt`). Editing a
  /// seed food's name/serving/macros/recipe (`seedKey != null`) sets
  /// `userModified` so seed refreshes never overwrite it — favouriting
  /// alone does not count as a user edit. Recipe foods are re-validated.
  Future<void> updateFood(FoodItem food) async {
    _validateFood(food);
    final existing = _foodsById[food.id];
    final nutritionChanged = existing != null &&
        (existing.name != food.name ||
            existing.servingDesc != food.servingDesc ||
            existing.kcal != food.kcal ||
            existing.proteinG != food.proteinG ||
            existing.carbsG != food.carbsG ||
            existing.fatG != food.fatG ||
            existing.recipeServings != food.recipeServings ||
            _componentsKey(existing.components) !=
                _componentsKey(food.components));
    final updated = FoodItem(
      id: food.id,
      kind: food.kind,
      name: food.name,
      servingDesc: food.servingDesc,
      kcal: food.kcal,
      proteinG: food.proteinG,
      carbsG: food.carbsG,
      fatG: food.fatG,
      isFavourite: food.isFavourite,
      seedKey: food.seedKey,
      seedVersion: food.seedVersion,
      userModified:
          food.userModified || (food.seedKey != null && nutritionChanged),
      recipeServings: food.recipeServings,
      components: food.components,
      createdAt: food.createdAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final index = _foods.indexWhere((f) => f.id == food.id);
    if (index < 0) {
      _foods.add(updated);
    } else {
      _foods[index] = updated;
    }
    _foods.sort(_foodOrder);
    _rebuildIndex();
    notifyListeners();
    await LocalStore.writeFood(updated);
  }

  /// Deletes a food — refused (returns false) while meals reference it or
  /// recipes use it as a component; the UI shows [foodReferenceCount]
  /// first. Past meals keep their snapshots regardless.
  Future<bool> removeFood(String id) async {
    if (foodReferenceCount(id) > 0) return false;
    final before = _foods.length;
    _foods.removeWhere((f) => f.id == id);
    if (_foods.length == before) return false;
    _rebuildIndex();
    notifyListeners();
    await LocalStore.removeFood(id);
    return true;
  }

  /// Star toggle for the picker; works on any food.
  Future<void> toggleFavourite(String foodId) async {
    final food = _foodsById[foodId];
    if (food == null) return;
    await updateFood(food.copyWith(isFavourite: !food.isFavourite));
  }

  // ---- mutations: meals -------------------------------------------------

  /// Logs [quantityServings] of [food] into [slot] on [localDate]
  /// (defaults to today). The meal stores a snapshot of the food's
  /// per-serving values × quantity at log time — later food edits never
  /// change it. Throws [StateError] when a recipe's macros cannot be
  /// resolved, [ArgumentError] on bad input.
  Future<MealEntry> addMeal({
    required FoodItem food,
    required String slot,
    required double quantityServings,
    String? localDate,
  }) async {
    final day = _requireLoggableDay(localDate);
    requireMealSlot(slot);
    final qty = requireQuantityServings(quantityServings);
    final per = foodPerServing(food, _foodsById);
    if (per == null) {
      throw StateError('cannot resolve macros for ${food.name}');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final meal = MealEntry(
      id: _ids.v4(),
      localDate: day,
      slot: slot,
      foodId: food.id,
      kind: food.kind,
      foodName: food.name,
      servingDesc: food.servingDesc,
      quantityServings: qty,
      caloriesKcal: per.kcal * qty,
      proteinG: per.proteinG * qty,
      carbsG: per.carbsG * qty,
      fatG: per.fatG * qty,
      createdAt: now,
      updatedAt: now,
    );
    _meals.add(meal);
    _meals.sort(_mealOrder);
    notifyListeners();
    await LocalStore.writeMeal(meal);
    return meal;
  }

  /// Quick add (FEATURES-v1.1): kcal + optional macros, no food picker.
  /// Creates a `kind='quick'` food row behind the scenes and logs one
  /// serving; history labels it "Quick add".
  Future<MealEntry> quickAdd({
    required double kcal,
    double proteinG = 0,
    double carbsG = 0,
    double fatG = 0,
    required String slot,
    String? localDate,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final food = FoodItem(
      id: _ids.v4(),
      kind: foodKindQuick,
      name: 'Quick add',
      servingDesc: '1 serving',
      kcal: kcal,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      createdAt: now,
      updatedAt: now,
    );
    _validateFood(food);
    _foods.add(food);
    _foods.sort(_foodOrder);
    _rebuildIndex();
    await LocalStore.writeFood(food);
    final meal = await addMeal(
      food: food,
      slot: slot,
      quantityServings: 1,
      localDate: localDate,
    );
    notifyListeners();
    return meal;
  }

  /// Replaces a logged meal (same id; bumps `updatedAt`). The caller
  /// builds the updated snapshot — e.g. `copyWith(slot: ...)`; quantity
  /// changes that need new totals should delete + re-log instead.
  Future<void> updateMeal(MealEntry meal) async {
    _requireLoggableDay(meal.localDate);
    final index = _meals.indexWhere((m) => m.id == meal.id);
    final updated = MealEntry(
      id: meal.id,
      localDate: meal.localDate,
      slot: meal.slot,
      foodId: meal.foodId,
      kind: meal.kind,
      foodName: meal.foodName,
      servingDesc: meal.servingDesc,
      quantityServings: meal.quantityServings,
      caloriesKcal: meal.caloriesKcal,
      proteinG: meal.proteinG,
      carbsG: meal.carbsG,
      fatG: meal.fatG,
      createdAt: meal.createdAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (index < 0) {
      _meals.add(updated);
    } else {
      _meals[index] = updated;
    }
    _meals.sort(_mealOrder);
    notifyListeners();
    await LocalStore.writeMeal(updated);
  }

  Future<void> removeMeal(String id) async {
    final before = _meals.length;
    _meals.removeWhere((m) => m.id == id);
    if (_meals.length == before) return;
    notifyListeners();
    await LocalStore.removeMeal(id);
  }

  /// Duplicates every meal of [fromDay] onto [toDay]: new ids, the
  /// target `localDate`, identical `foodId` and snapshot values (FEATURES-
  /// v1.1 copy-meals). Merges — existing meals on [toDay] are kept.
  /// Returns the number of copied rows (0 when the source day is empty).
  Future<int> copyMeals(String fromDay, String toDay) async {
    final source = _requireLoggableDay(fromDay, allowFuture: true);
    final target = _requireLoggableDay(toDay);
    if (source == target) return 0;
    final rows = _meals.where((m) => m.localDate == source).toList();
    if (rows.isEmpty) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final copies = [
      for (final meal in rows)
        MealEntry(
          id: _ids.v4(),
          localDate: target,
          slot: meal.slot,
          foodId: meal.foodId,
          kind: meal.kind,
          foodName: meal.foodName,
          servingDesc: meal.servingDesc,
          quantityServings: meal.quantityServings,
          caloriesKcal: meal.caloriesKcal,
          proteinG: meal.proteinG,
          carbsG: meal.carbsG,
          fatG: meal.fatG,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    _meals.addAll(copies);
    _meals.sort(_mealOrder);
    notifyListeners();
    await LocalStore.writeMeals(copies);
    return copies.length;
  }

  // ---- mutations: day-complete + water ---------------------------------

  /// Marks [localDate] fully logged (or unmarks when [complete] is false —
  /// the row is deleted so the removal syncs). Past days and today only.
  Future<void> setDayComplete(String localDate, bool complete) async {
    final day = _requireLoggableDay(localDate);
    if (complete) {
      final mark = FoodLogDay(localDate: day, markedAt: DateTime.now().millisecondsSinceEpoch);
      _logDays[day] = mark;
      notifyListeners();
      await LocalStore.writeFoodLogDay(mark);
    } else {
      if (_logDays.remove(day) == null) return;
      notifyListeners();
      await LocalStore.removeFoodLogDay(day);
    }
  }

  /// Logs [amountMl] millilitres of water on [localDate] (today by
  /// default). 1–5000 ml per entry.
  Future<WaterEntry> addWater({
    required int amountMl,
    String? localDate,
  }) async {
    final day = _requireLoggableDay(localDate);
    final ml = requireWaterAmountMl(amountMl);
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = WaterEntry(
      id: _ids.v4(),
      localDate: day,
      amountMl: ml,
      createdAt: now,
      updatedAt: now,
    );
    _water.add(entry);
    _water.sort(_waterOrder);
    notifyListeners();
    await LocalStore.writeWaterEntry(entry);
    return entry;
  }

  Future<void> removeWater(String id) async {
    final before = _water.length;
    _water.removeWhere((w) => w.id == id);
    if (_water.length == before) return;
    notifyListeners();
    await LocalStore.removeWaterEntry(id);
  }

  // ---- validation + ordering ---------------------------------------------

  /// Validates and normalises a 'YYYY-MM-DD' key for logging: must be a
  /// real day key; [allowFuture] permits days after today (copy source);
  /// otherwise the day must be today or earlier — no future logging.
  String _requireLoggableDay(String? localDate, {bool allowFuture = false}) {
    final day = localDate ?? fuelDayKey(AppClock.today());
    requireFuelDayKey(day);
    if (!allowFuture && day.compareTo(fuelDayKey(AppClock.today())) > 0) {
      throw ArgumentError.value(localDate, 'localDate', 'future day');
    }
    return day;
  }

  void _validateFood(FoodItem food) {
    // Model-level bounds already ran in fromMap-style constructors; these
    // calls re-run the same validators so controller-made records are held
    // to the same rules (cheap, and catches hand-built FoodItems).
    requireFoodName(food.name);
    requireServingDesc(food.servingDesc);
    requireKcalPerServing(food.kcal);
    requireMacroGrams(food.proteinG);
    requireMacroGrams(food.carbsG);
    requireMacroGrams(food.fatG);
    if (food.isRecipe) {
      final servings = food.recipeServings;
      final components = food.components;
      if (servings == null ||
          servings < minRecipeServings ||
          servings > maxRecipeServings ||
          components == null ||
          components.isEmpty) {
        throw ArgumentError.value(food.name, 'components', 'incomplete recipe');
      }
      for (final component in components) {
        requireQuantityServings(component.quantityServings);
        final target = _foodsById[component.foodId];
        if (target == null || target.kind != foodKindStandard) {
          throw ArgumentError.value(
            component.foodId,
            'components',
            'recipe component must be an existing standard food',
          );
        }
      }
    } else if (food.recipeServings != null || food.components != null) {
      throw ArgumentError.value(food.kind, 'kind', 'recipe fields on non-recipe');
    }
  }

  static String _componentsKey(List<RecipeComponent>? components) =>
      components == null
          ? ''
          : [
              for (final c in components)
                '${c.foodId}:${c.quantityServings}:${c.position}',
            ].join('|');

  void _rebuildIndex() {
    _foodsById = {for (final food in _foods) food.id: food};
  }

  // 'YYYY-MM-DD' keys sort chronologically as plain strings.
  static int _foodOrder(FoodItem a, FoodItem b) {
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  }

  static int _mealOrder(MealEntry a, MealEntry b) {
    final byDay = a.localDate.compareTo(b.localDate);
    if (byDay != 0) return byDay;
    final bySlot = mealSlots.indexOf(a.slot).compareTo(mealSlots.indexOf(b.slot));
    if (bySlot != 0) return bySlot;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }

  static int _waterOrder(WaterEntry a, WaterEntry b) {
    final byDay = a.localDate.compareTo(b.localDate);
    if (byDay != 0) return byDay;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }
}
