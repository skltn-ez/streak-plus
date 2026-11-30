import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/widgets/calories_left_card.dart';
import 'package:streak/features/habits/pages/day_timeline_page.dart';
import 'package:streak/features/habits/pages/home_page.dart';

import '../support/app_harness.dart';

// plus: Lane T integration tests — the Today calories-left card and the
// Plan timeline meals section.

NutritionTarget _target({int calories = 2200, String? effectiveFrom}) =>
    NutritionTarget(
      id: 't1',
      effectiveFrom: effectiveFrom ?? fuelDayKey(AppClock.today()),
      calories: calories,
      proteinG: 150,
      carbsG: 220,
      fatG: 70,
      createdAt: 1,
    );

MealEntry _meal({
  required String id,
  required String foodName,
  double caloriesKcal = 400,
  String? localDate,
  String slot = mealSlotLunch,
}) =>
    MealEntry(
      id: id,
      localDate: localDate ?? fuelDayKey(AppClock.today()),
      slot: slot,
      foodId: 'food-$id',
      kind: 'standard',
      foodName: foodName,
      servingDesc: '1 bowl',
      quantityServings: 1,
      caloriesKcal: caloriesKcal,
      proteinG: 8,
      carbsG: 80,
      fatG: 2,
      createdAt: 1,
      updatedAt: 1,
    );

Future<void> _seedTargets(WidgetTester tester, List<NutritionTarget> rows) =>
    tester.runAsync(() async {
      for (final row in rows) {
        await LocalStore.writeNutritionTarget(row);
      }
    });

Future<void> _seedMeals(WidgetTester tester, List<MealEntry> meals) =>
    tester.runAsync(() async {
      for (final meal in meals) {
        await LocalStore.writeMeal(meal);
      }
    });

void main() {
  useEmptyStore();

  group('CaloriesLeftCard', () {
    testWidgets('no target shows the set-targets hint', (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(body: CaloriesLeftCard()),
      );

      expect(find.text('Calories left'), findsOneWidget);
      expect(
        find.text('Set targets in Fuel to track calories.'),
        findsOneWidget,
      );
    });

    testWidgets('target with nothing logged shows the full target',
        (tester) async {
      await _seedTargets(tester, [_target()]);
      await pumpScreen(
        tester,
        const Scaffold(body: CaloriesLeftCard()),
      );

      expect(find.text('2200 kcal'), findsOneWidget);
      expect(find.text('0 / 2200 kcal'), findsOneWidget);
    });

    testWidgets('logged meal shows the remaining kcal', (tester) async {
      await _seedTargets(tester, [_target()]);
      await _seedMeals(tester, [
        _meal(id: 'm1', foodName: 'Rice', caloriesKcal: 400),
      ]);
      await pumpScreen(
        tester,
        const Scaffold(body: CaloriesLeftCard()),
      );

      expect(find.text('1800 kcal'), findsOneWidget);
      expect(find.text('400 / 2200 kcal'), findsOneWidget);
    });

    testWidgets('over-target day shows the honest negative remaining',
        (tester) async {
      await _seedTargets(tester, [_target()]);
      await _seedMeals(tester, [
        _meal(id: 'm1', foodName: 'Feast', caloriesKcal: 2500),
      ]);
      await pumpScreen(
        tester,
        const Scaffold(body: CaloriesLeftCard()),
      );

      expect(find.text('-300 kcal'), findsOneWidget);
      expect(find.text('2500 / 2200 kcal'), findsOneWidget);
    });

    testWidgets('a future-dated target does not apply today', (tester) async {
      final tomorrow = AppClock.today().addDays(1);
      await _seedTargets(tester, [
        _target(effectiveFrom: fuelDayKey(tomorrow)),
      ]);
      await pumpScreen(
        tester,
        const Scaffold(body: CaloriesLeftCard()),
      );

      expect(
        find.text('Set targets in Fuel to track calories.'),
        findsOneWidget,
      );
    });
  });

  group('Plan timeline meals', () {
    testWidgets('a logged meal appears in the day timeline', (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await _seedMeals(tester, [
        _meal(id: 'm1', foodName: 'Dal bhat', caloriesKcal: 550),
      ]);
      await pumpScreen(tester, const DayTimelinePage());

      expect(find.text('Dal bhat'), findsOneWidget);
      expect(find.text('550 kcal'), findsOneWidget);
      expect(find.textContaining('Lunch'), findsWidgets);
    });

    testWidgets('meals on another day do not leak into today',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await _seedMeals(tester, [
        _meal(
          id: 'm1',
          foodName: 'Yesterday oats',
          localDate: fuelDayKey(AppClock.today().subtract(const Duration(days: 1))),
        ),
      ]);
      await pumpScreen(tester, const DayTimelinePage());

      expect(find.text('Yesterday oats'), findsNothing);
      expect(find.text('Nothing planned for this day'), findsNothing);
    });

    testWidgets('empty day still shows the empty state without meals',
        (tester) async {
      await pumpScreen(tester, const DayTimelinePage());

      expect(find.text('Nothing planned for this day'), findsOneWidget);
      expect(find.text('Meals'), findsNothing);
    });
  });

  group('HomePage placement', () {
    testWidgets('the calories-left card renders in the Today header',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await _seedTargets(tester, [_target()]);
      await pumpScreen(tester, const HomePage());

      expect(find.text('Calories left'), findsOneWidget);
      expect(find.text('2200 kcal'), findsOneWidget);
    });
  });
}
