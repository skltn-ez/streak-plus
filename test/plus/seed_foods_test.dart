import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/seed_foods.dart';

import '../support/app_harness.dart';

FoodItem _food({
  required String id,
  String? seedKey,
  int seedVersion = 0,
  bool userModified = false,
  String name = 'Custom food',
  double kcal = 100,
}) =>
    FoodItem(
      id: id,
      kind: foodKindStandard,
      name: name,
      servingDesc: '1 serving',
      kcal: kcal,
      proteinG: 5,
      carbsG: 10,
      fatG: 3,
      createdAt: 1000,
      updatedAt: 2000,
      seedKey: seedKey,
      seedVersion: seedVersion,
      userModified: userModified,
    );

void main() {
  useEmptyStore();

  test('every seed def stays within the model bounds', () {
    expect(seedFoods.length, greaterThanOrEqualTo(50));
    for (final seed in seedFoods) {
      expect(seed.key, matches(RegExp(r'^[a-z0-9_]+$')), reason: seed.key);
      expect(seed.name.trim(), isNotEmpty, reason: seed.key);
      expect(seed.name.length, lessThanOrEqualTo(maxFoodNameLength),
          reason: seed.key);
      expect(seed.servingDesc.length,
          lessThanOrEqualTo(maxServingDescLength), reason: seed.key);
      expect(seed.kcal, inInclusiveRange(0, maxKcalPerServing),
          reason: seed.key);
      expect(seed.proteinG, inInclusiveRange(0, maxMacroGrams), reason: seed.key);
      expect(seed.carbsG, inInclusiveRange(0, maxMacroGrams), reason: seed.key);
      expect(seed.fatG, inInclusiveRange(0, maxMacroGrams), reason: seed.key);
    }
    // No duplicate keys — they are the dedupe key of the whole mechanism.
    expect(seedFoods.map((s) => s.key).toSet(), hasLength(seedFoods.length));
  });

  test('fresh store inserts every seed once', () async {
    final inserted = await applySeedFoods();
    expect(inserted, seedFoods.length);

    final foods = LocalStore.readFoods();
    expect(foods, hasLength(seedFoods.length));
    for (final food in foods) {
      expect(food.kind, foodKindStandard);
      expect(food.seedKey, isNotNull);
      expect(food.seedVersion, kSeedVersion);
      expect(food.userModified, isFalse);
      expect(food.id, 'seed_${food.seedKey}');
    }
    // Nepali staples are present.
    final keys = foods.map((f) => f.seedKey).toSet();
    for (final key in ['dal', 'bhat', 'roti', 'tarkari', 'momo', 'chowmein',
        'sel_roti', 'gundruk']) {
      expect(keys, contains(key));
    }
  });

  test('a second run changes nothing and returns 0', () async {
    await applySeedFoods();
    expect(await applySeedFoods(), 0);
    expect(LocalStore.readFoods(), hasLength(seedFoods.length));
  });

  test('user-modified seed food keeps user values', () async {
    await applySeedFoods();
    final dal = LocalStore.food('seed_dal')!;
    await LocalStore.writeFood(dal.copyWith(
      userModified: true,
      kcal: 999,
      updatedAt: 5000,
    ));

    expect(await applySeedFoods(), 0);
    final after = LocalStore.food('seed_dal')!;
    expect(after.kcal, 999);
    expect(after.userModified, isTrue);
    expect(after.seedVersion, kSeedVersion);
  });

  test('out-of-date seed rows refresh to current values', () async {
    // Simulate a row written by an older seed version.
    final dal = seedFoods.firstWhere((s) => s.key == 'dal');
    await LocalStore.writeFood(_food(
      id: 'seed_dal',
      seedKey: 'dal',
      seedVersion: 0,
      name: 'Old Dal Name',
      kcal: 1,
    ).copyWith(
      proteinG: 1,
      carbsG: 1,
      fatG: 1,
      servingDesc: 'old',
      isFavourite: true,
    ));

    expect(await applySeedFoods(), seedFoods.length);
    final refreshed = LocalStore.food('seed_dal')!;
    expect(refreshed.name, dal.name);
    expect(refreshed.kcal, dal.kcal);
    expect(refreshed.proteinG, dal.proteinG);
    expect(refreshed.carbsG, dal.carbsG);
    expect(refreshed.fatG, dal.fatG);
    expect(refreshed.seedVersion, kSeedVersion);
    // Preserved fields.
    expect(refreshed.isFavourite, isTrue);
    expect(refreshed.createdAt, 1000);
    expect(refreshed.userModified, isFalse);

    // Now everything is up to date — nothing left to do.
    expect(await applySeedFoods(), 0);
  });

  test('a user food sharing a seed name is never touched', () async {
    final dal = seedFoods.firstWhere((s) => s.key == 'dal');
    await LocalStore.writeFood(_food(
      id: 'user_dal_copy',
      name: dal.name,
      kcal: 42,
    ));

    await applySeedFoods();
    final userFood = LocalStore.food('user_dal_copy')!;
    expect(userFood.seedKey, isNull);
    expect(userFood.kcal, 42);
    expect(LocalStore.readFoods(), hasLength(seedFoods.length + 1));
    expect(await applySeedFoods(), 0);
  });
}
