import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/fuel/data/food_item.dart';

/// Bump this whenever [seedFoods] values change; rows stamped with an
/// older [FoodItem.seedVersion] and `userModified == false` are refreshed
/// by [applySeedFoods]. See docs/plus/phase-2.md "Seeds".
const kSeedVersion = 1;

/// One seed-food definition: a stable snake_case [key] plus per-serving
/// values. `carbsG` is TOTAL carbs including fibre (label convention).
/// Values are sensible estimates — the UI labels nutrition as estimated.
class SeedFood {
  const SeedFood({
    required this.key,
    required this.name,
    required this.servingDesc,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final String key;
  final String name;
  final String servingDesc;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
}

/// The built-in food library seeded on first run. Ids are deterministic
/// (`seed_<key>`) so re-installs and sync merges stay stable.
const seedFoods = <SeedFood>[
  // --- Nepali staples ---
  SeedFood(key: 'dal', name: 'Dal (lentil soup)', servingDesc: '1 cup', kcal: 150, proteinG: 9, carbsG: 18, fatG: 4),
  SeedFood(key: 'bhat', name: 'Bhat (boiled rice)', servingDesc: '1 cup', kcal: 200, proteinG: 4, carbsG: 44, fatG: 0.4),
  SeedFood(key: 'roti', name: 'Roti (whole-wheat flatbread)', servingDesc: '1 piece', kcal: 110, proteinG: 3, carbsG: 22, fatG: 1.5),
  SeedFood(key: 'tarkari', name: 'Tarkari (vegetable curry)', servingDesc: '1 cup', kcal: 120, proteinG: 3, carbsG: 12, fatG: 5),
  SeedFood(key: 'momo', name: 'Momo (steamed dumplings)', servingDesc: '1 piece', kcal: 50, proteinG: 3, carbsG: 7, fatG: 1.5),
  SeedFood(key: 'chowmein', name: 'Chowmein (stir-fried noodles)', servingDesc: '1 plate', kcal: 350, proteinG: 8, carbsG: 60, fatG: 8),
  SeedFood(key: 'sel_roti', name: 'Sel roti (rice ring bread)', servingDesc: '1 piece', kcal: 200, proteinG: 3, carbsG: 40, fatG: 3),
  SeedFood(key: 'gundruk', name: 'Gundruk (fermented greens)', servingDesc: '1 serving', kcal: 20, proteinG: 1, carbsG: 4, fatG: 0.3),
  SeedFood(key: 'chiura', name: 'Chiura (beaten rice)', servingDesc: '1 cup', kcal: 160, proteinG: 3, carbsG: 36, fatG: 0.5),
  SeedFood(key: 'ghee', name: 'Ghee (clarified butter)', servingDesc: '1 tbsp', kcal: 115, proteinG: 0, carbsG: 0, fatG: 12.9),
  // --- Protein ---
  SeedFood(key: 'egg', name: 'Egg (boiled)', servingDesc: '1 large', kcal: 78, proteinG: 6, carbsG: 0.6, fatG: 5),
  SeedFood(key: 'chicken_breast', name: 'Chicken breast (cooked)', servingDesc: '100 g', kcal: 165, proteinG: 31, carbsG: 0, fatG: 3.6),
  SeedFood(key: 'beef_minced', name: 'Beef mince (cooked)', servingDesc: '100 g', kcal: 250, proteinG: 26, carbsG: 0, fatG: 15),
  SeedFood(key: 'tuna', name: 'Tuna (canned in water)', servingDesc: '1/2 cup', kcal: 80, proteinG: 17, carbsG: 0, fatG: 1),
  SeedFood(key: 'tofu', name: 'Tofu (firm)', servingDesc: '100 g', kcal: 76, proteinG: 8, carbsG: 2, fatG: 4.8),
  SeedFood(key: 'paneer', name: 'Paneer (cottage cheese)', servingDesc: '100 g', kcal: 265, proteinG: 18, carbsG: 3, fatG: 20),
  // --- Dairy ---
  SeedFood(key: 'milk', name: 'Milk (whole)', servingDesc: '1 cup', kcal: 150, proteinG: 8, carbsG: 12, fatG: 8),
  SeedFood(key: 'yogurt', name: 'Yogurt (plain)', servingDesc: '1 cup', kcal: 150, proteinG: 12, carbsG: 17, fatG: 4),
  SeedFood(key: 'cheese', name: 'Cheese (cheddar)', servingDesc: '1 slice', kcal: 115, proteinG: 7, carbsG: 0.4, fatG: 9.5),
  SeedFood(key: 'butter', name: 'Butter', servingDesc: '1 tbsp', kcal: 102, proteinG: 0.1, carbsG: 0, fatG: 11.5),
  // --- Grains & breads ---
  SeedFood(key: 'oats', name: 'Oats (dry)', servingDesc: '1/2 cup', kcal: 150, proteinG: 5, carbsG: 27, fatG: 3),
  SeedFood(key: 'pasta', name: 'Pasta (cooked)', servingDesc: '1 cup', kcal: 220, proteinG: 8, carbsG: 43, fatG: 1.3),
  SeedFood(key: 'bread_white', name: 'Bread (white)', servingDesc: '1 slice', kcal: 80, proteinG: 2.5, carbsG: 15, fatG: 1),
  SeedFood(key: 'bread_whole_wheat', name: 'Bread (whole wheat)', servingDesc: '1 slice', kcal: 80, proteinG: 4, carbsG: 15, fatG: 1),
  // --- Vegetables ---
  SeedFood(key: 'broccoli', name: 'Broccoli', servingDesc: '1 cup', kcal: 55, proteinG: 4, carbsG: 11, fatG: 0.6),
  SeedFood(key: 'spinach', name: 'Spinach (cooked)', servingDesc: '1 cup', kcal: 41, proteinG: 5, carbsG: 7, fatG: 0.5),
  SeedFood(key: 'cabbage', name: 'Cabbage', servingDesc: '1 cup', kcal: 22, proteinG: 1, carbsG: 5, fatG: 0.1),
  SeedFood(key: 'cauliflower', name: 'Cauliflower', servingDesc: '1 cup', kcal: 27, proteinG: 2, carbsG: 5, fatG: 0.3),
  SeedFood(key: 'carrot', name: 'Carrot', servingDesc: '1 medium', kcal: 25, proteinG: 1, carbsG: 6, fatG: 0.1),
  SeedFood(key: 'tomato', name: 'Tomato', servingDesc: '1 medium', kcal: 22, proteinG: 1, carbsG: 5, fatG: 0.2),
  SeedFood(key: 'cucumber', name: 'Cucumber', servingDesc: '1/2 cup', kcal: 8, proteinG: 0.3, carbsG: 2, fatG: 0.1),
  SeedFood(key: 'onion', name: 'Onion', servingDesc: '1 medium', kcal: 44, proteinG: 1, carbsG: 10, fatG: 0.1),
  SeedFood(key: 'potato', name: 'Potato (boiled)', servingDesc: '1 medium', kcal: 130, proteinG: 3, carbsG: 30, fatG: 0.2),
  SeedFood(key: 'bell_pepper', name: 'Bell pepper', servingDesc: '1/2 cup', kcal: 15, proteinG: 0.5, carbsG: 3, fatG: 0.2),
  SeedFood(key: 'green_peas', name: 'Green peas', servingDesc: '1/2 cup', kcal: 60, proteinG: 4, carbsG: 11, fatG: 0.4),
  SeedFood(key: 'okra', name: 'Okra', servingDesc: '1 cup', kcal: 33, proteinG: 2, carbsG: 7, fatG: 0.2),
  SeedFood(key: 'corn', name: 'Sweet corn', servingDesc: '1 cup', kcal: 96, proteinG: 3, carbsG: 21, fatG: 1.5),
  // --- Fruits ---
  SeedFood(key: 'banana', name: 'Banana', servingDesc: '1 medium', kcal: 105, proteinG: 1.3, carbsG: 27, fatG: 0.4),
  SeedFood(key: 'apple', name: 'Apple', servingDesc: '1 medium', kcal: 95, proteinG: 0.5, carbsG: 25, fatG: 0.3),
  SeedFood(key: 'orange', name: 'Orange', servingDesc: '1 medium', kcal: 62, proteinG: 1, carbsG: 15, fatG: 0.2),
  SeedFood(key: 'mango', name: 'Mango', servingDesc: '1 cup', kcal: 100, proteinG: 1, carbsG: 25, fatG: 0.6),
  SeedFood(key: 'papaya', name: 'Papaya', servingDesc: '1 cup', kcal: 55, proteinG: 0.5, carbsG: 14, fatG: 0.2),
  SeedFood(key: 'grapes', name: 'Grapes', servingDesc: '1 cup', kcal: 62, proteinG: 1, carbsG: 16, fatG: 0.2),
  SeedFood(key: 'watermelon', name: 'Watermelon', servingDesc: '1 cup', kcal: 46, proteinG: 1, carbsG: 12, fatG: 0.2),
  // --- Oils, nuts & misc ---
  SeedFood(key: 'olive_oil', name: 'Olive oil', servingDesc: '1 tbsp', kcal: 120, proteinG: 0, carbsG: 0, fatG: 13.5),
  SeedFood(key: 'vegetable_oil', name: 'Vegetable oil', servingDesc: '1 tbsp', kcal: 120, proteinG: 0, carbsG: 0, fatG: 13.5),
  SeedFood(key: 'mustard_oil', name: 'Mustard oil', servingDesc: '1 tbsp', kcal: 120, proteinG: 0, carbsG: 0, fatG: 13.5),
  SeedFood(key: 'almonds', name: 'Almonds', servingDesc: '1 oz', kcal: 164, proteinG: 6, carbsG: 6, fatG: 14),
  SeedFood(key: 'cashews', name: 'Cashews', servingDesc: '1 oz', kcal: 157, proteinG: 5, carbsG: 9, fatG: 12),
  SeedFood(key: 'peanuts', name: 'Peanuts', servingDesc: '1 oz', kcal: 161, proteinG: 7, carbsG: 7, fatG: 14),
  SeedFood(key: 'walnuts', name: 'Walnuts', servingDesc: '1 oz', kcal: 185, proteinG: 4, carbsG: 4, fatG: 18),
  SeedFood(key: 'pumpkin_seeds', name: 'Pumpkin seeds', servingDesc: '1 oz', kcal: 151, proteinG: 7, carbsG: 5, fatG: 13),
  SeedFood(key: 'sunflower_seeds', name: 'Sunflower seeds', servingDesc: '1 oz', kcal: 165, proteinG: 6, carbsG: 7, fatG: 14),
  SeedFood(key: 'peanut_butter', name: 'Peanut butter', servingDesc: '2 tbsp', kcal: 190, proteinG: 8, carbsG: 8, fatG: 16),
  SeedFood(key: 'honey', name: 'Honey', servingDesc: '1 tbsp', kcal: 64, proteinG: 0, carbsG: 17, fatG: 0),
  SeedFood(key: 'popcorn', name: 'Popcorn (air-popped)', servingDesc: '1 cup', kcal: 30, proteinG: 1, carbsG: 6, fatG: 0.3),
];

/// Inserts or refreshes seed foods in the `plus_foods` box.
///
/// Runs directly against [LocalStore] (not `NutritionController`) so it
/// can be called before the controller exists. For each [seedFoods]
/// entry:
///
/// - no food with `seedKey == def.key` → inserted as a `standard` food
///   with a deterministic id `seed_<key>`, `userModified == false`,
///   `seedVersion == kSeedVersion`;
/// - present, `!userModified`, `seedVersion < kSeedVersion` → name,
///   servingDesc and macros are refreshed and `seedVersion` bumped;
///   id, `createdAt` and `isFavourite` are preserved;
/// - `userModified` or up-to-date → untouched. Foods with
///   `seedKey == null` (user-created) are never touched.
///
/// Returns the number of foods inserted or updated — 0 means nothing
/// changed, so callers can skip `notifyListeners`.
Future<int> applySeedFoods() async {
  final bySeedKey = <String, FoodItem>{};
  for (final food in LocalStore.readFoods()) {
    final key = food.seedKey;
    if (key != null && !bySeedKey.containsKey(key)) {
      bySeedKey[key] = food;
    }
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final changed = <FoodItem>[];
  for (final seed in seedFoods) {
    final current = bySeedKey[seed.key];
    if (current == null) {
      changed.add(FoodItem(
        id: 'seed_${seed.key}',
        kind: foodKindStandard,
        name: seed.name,
        servingDesc: seed.servingDesc,
        kcal: seed.kcal,
        proteinG: seed.proteinG,
        carbsG: seed.carbsG,
        fatG: seed.fatG,
        createdAt: now,
        updatedAt: now,
        seedKey: seed.key,
        seedVersion: kSeedVersion,
        userModified: false,
      ));
    } else if (!current.userModified &&
        current.seedVersion < kSeedVersion) {
      changed.add(current.copyWith(
        name: seed.name,
        servingDesc: seed.servingDesc,
        kcal: seed.kcal,
        proteinG: seed.proteinG,
        carbsG: seed.carbsG,
        fatG: seed.fatG,
        seedVersion: kSeedVersion,
        updatedAt: now,
      ));
    }
  }

  if (changed.isNotEmpty) {
    await LocalStore.writeFoods(changed);
  }
  return changed.length;
}
