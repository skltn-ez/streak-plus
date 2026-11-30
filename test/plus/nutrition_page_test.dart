import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/seed_foods.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';
import 'package:streak/features/fuel/pages/nutrition_page.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';

import '../support/app_harness.dart';

// plus: phase 2 Lane D widget tests — day view totals, mark-complete
// toggle, add-food sheet quick add, and copy-meals preview → confirm.

String _today() => fuelDayKey(AppClock.today());

String _daysAgo(int n) =>
    fuelDayKey(AppClock.today().subtract(Duration(days: n)));

MealEntry _meal({
  required String id,
  required String localDate,
  String slot = mealSlotBreakfast,
  String foodId = 'seed_dal',
  String foodName = 'Dal (lentil soup)',
  String servingDesc = '1 cup',
  double quantityServings = 1,
  double caloriesKcal = 150,
  double proteinG = 9,
  double carbsG = 18,
  double fatG = 4,
}) =>
    MealEntry(
      id: id,
      localDate: localDate,
      slot: slot,
      foodId: foodId,
      kind: foodKindStandard,
      foodName: foodName,
      servingDesc: servingDesc,
      quantityServings: quantityServings,
      caloriesKcal: caloriesKcal,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      createdAt: 1,
      updatedAt: 1,
    );

Future<void> _seedFoods(WidgetTester tester) =>
    tester.runAsync(() => applySeedFoods());

Future<void> _seedMeal(WidgetTester tester, MealEntry meal) =>
    tester.runAsync(() => LocalStore.writeMeal(meal));

void main() {
  useEmptyStore();

  testWidgets('Fuel page opens on the Nutrition segment', (tester) async {
    await _seedFoods(tester);
    await pumpScreen(tester, const FuelPage());

    // Segment order: Nutrition · Weight · Goals.
    expect(find.text('Nutrition'), findsWidgets);
    expect(find.text('Weight'), findsWidgets);
    expect(find.text('Goals'), findsWidgets);
    // Nutrition body is the default segment.
    expect(find.text('No meals logged'), findsOneWidget);
  });

  testWidgets('day view shows the logged meal and day totals',
      (tester) async {
    await _seedFoods(tester);
    await _seedMeal(tester, _meal(id: 'm1', localDate: _today()));
    await pumpScreen(tester, const Scaffold(body: NutritionPage()));

    expect(find.text('Dal (lentil soup)'), findsOneWidget);
    expect(find.text('BREAKFAST'), findsOneWidget);
    // Totals card figure + meal row both surface the 150 kcal.
    expect(find.text('150 kcal'), findsWidgets);
    // No target seeded → honest hint instead of progress bars.
    expect(
      find.text('Set daily targets to see your progress.'),
      findsOneWidget,
    );
    expect(find.text('Open goals'), findsOneWidget);
    // Estimate disclosure is always visible.
    expect(find.text('Nutrition values are estimates.'), findsOneWidget);
  });

  testWidgets('mark-day-complete toggle flips state', (tester) async {
    await _seedFoods(tester);
    await pumpScreen(tester, const Scaffold(body: NutritionPage()));

    expect(find.text('Not marked complete'), findsOneWidget);
    await tester.tap(find.text('Mark day complete'));
    await tester.pumpAndSettle();

    // plus: an empty day asks for confirmation before completing as 0 kcal.
    expect(
      find.text('Nothing logged for this day. Mark it complete as 0 kcal?'),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Day complete'), findsOneWidget);
    expect(find.text('Unmark day'), findsOneWidget);

    // Unmarking never asks — the day already counted or not is explicit.
    await tester.tap(find.text('Unmark day'));
    await tester.pumpAndSettle();

    expect(find.text('Not marked complete'), findsOneWidget);
  });

  testWidgets('empty day mark-complete cancel keeps the day open',
      (tester) async {
    await _seedFoods(tester);
    await pumpScreen(tester, const Scaffold(body: NutritionPage()));

    await tester.tap(find.text('Mark day complete'));
    await tester.pumpAndSettle();
    expect(
      find.text('Nothing logged for this day. Mark it complete as 0 kcal?'),
      findsOneWidget,
    );

    // Cancel path: nothing is written, the card stays "not complete".
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Not marked complete'), findsOneWidget);
    expect(find.text('Day complete'), findsNothing);

    // Confirm path on the same empty day completes it.
    await tester.tap(find.text('Mark day complete'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Day complete'), findsOneWidget);
  });

  testWidgets('a day with meals marks complete without asking',
      (tester) async {
    await _seedFoods(tester);
    await _seedMeal(tester, _meal(id: 'm1', localDate: _today()));
    await pumpScreen(tester, const Scaffold(body: NutritionPage()));

    await tester.tap(find.text('Mark day complete'));
    await tester.pumpAndSettle();

    expect(
      find.text('Nothing logged for this day. Mark it complete as 0 kcal?'),
      findsNothing,
    );
    expect(find.text('Day complete'), findsOneWidget);
  });

  testWidgets('add-food sheet quick add logs a meal', (tester) async {
    await _seedFoods(tester);
    await pumpScreen(tester, const Scaffold(body: NutritionPage()));

    // plus: add-food moved to the shared bottom-right AddFab.
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('All foods'), findsWidgets);
    expect(find.byType(TextField), findsWidgets);

    await tester.tap(find.text('Quick add'));
    await tester.pumpAndSettle();
    expect(find.text('Quick add'), findsWidgets);

    final kcalField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'kcal',
    );
    expect(kcalField, findsOneWidget);
    await tester.enterText(kcalField, '500');
    await tester.pumpAndSettle();
    final saveButton = find.ancestor(
      of: find.text('Save'),
      matching: find.byType(FilledButton),
    );
    expect(saveButton, findsOneWidget);
    await tester.tap(saveButton);
    // Hive writes are real async — flush them outside the fake-async zone.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    final meals = await tester.runAsync(() async => LocalStore.readMeals());
    expect(meals, isNotNull);
    expect(
      meals!.any(
        (m) => m.localDate == _today() && m.caloriesKcal == 500,
      ),
      isTrue,
    );
    // Quick add created a hidden kind='quick' food row.
    final foods = await tester.runAsync(() async => LocalStore.readFoods());
    expect(
      foods!.any((f) => f.kind == foodKindQuick && f.kcal == 500),
      isTrue,
    );
  });

  testWidgets('copy meals previews then duplicates onto the viewed day',
      (tester) async {
    await _seedFoods(tester);
    await _seedMeal(
      tester,
      _meal(id: 'yesterday', localDate: _daysAgo(1)),
    );
    await pumpScreen(tester, const Scaffold(body: NutritionPage()));

    // plus: add-food moved to the shared bottom-right AddFab.
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy meals from another day'));
    await tester.pumpAndSettle();

    // One source day with meals → one picker row.
    expect(find.byType(FuelPickField), findsOneWidget);
    await tester.tap(find.byType(FuelPickField));
    await tester.pumpAndSettle();

    // Preview line: "1 items · 150 kcal".
    expect(find.textContaining('1 items'), findsOneWidget);
    expect(find.textContaining('150 kcal'), findsWidgets);

    await tester.tap(find.text('Copy'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    final meals = await tester.runAsync(() async => LocalStore.readMeals());
    expect(meals!.where((m) => m.localDate == _today()).length, 1);
    expect(meals.where((m) => m.localDate == _daysAgo(1)).length, 1);
    // Snapshot preserved on the copy.
    final copy = meals.firstWhere((m) => m.localDate == _today());
    expect(copy.foodName, 'Dal (lentil soup)');
    expect(copy.caloriesKcal, 150);
    expect(copy.id, isNot('yesterday'));
  });
}
