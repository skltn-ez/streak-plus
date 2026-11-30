import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/coach/data/coach_context.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';

const today = '2025-03-15'; // a Saturday
final todayDate = DateTime(2025, 3, 15);

NutritionTarget target({
  String effectiveFrom = '2025-01-01',
  int calories = 2000,
  int proteinG = 120,
  int carbsG = 220,
  int fatG = 70,
}) =>
    NutritionTarget(
      id: 't1',
      effectiveFrom: effectiveFrom,
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      createdAt: 1,
    );

CoachDayNutrition day(
  String localDate, {
  bool marked = true,
  double kcal = 2000,
  double proteinG = 120,
  double carbsG = 220,
  double fatG = 70,
  int waterMl = 1500,
}) =>
    CoachDayNutrition(
      localDate: localDate,
      marked: marked,
      kcal: kcal,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      waterMl: waterMl,
    );

void main() {
  group('buildCoachContext — empty / missing data', () {
    test('bare input still produces a valid bounded context', () {
      final ctx = buildCoachContext(
        input: const CoachContextInput(),
        today: todayDate,
      );
      final map = ctx.toMap();
      expect(map['context_version'], 1);
      expect(map['generated_for_local_date'], today);
      expect(map.containsKey('profile'), isFalse);
      expect(map.containsKey('targets'), isFalse);
      expect(map.containsKey('wallet'), isFalse);

      final weight = map['weight'] as Map;
      final trend = weight['trend_28d'] as Map;
      expect(trend['has_enough_data'], isFalse);
      expect(trend['logged_days'], 0);
      expect(weight.containsKey('latest_weigh_in'), isFalse);

      final nut = map['nutrition_7d'] as Map;
      expect(nut['days_marked'], 0);
      expect(nut['averages'], isNull);
      expect(nut['low_intake_flag'], isFalse);
      final days = nut['days'] as List;
      expect(days, hasLength(7));
      for (final d in days) {
        expect((d as Map)['status'], 'not_marked');
        expect(d.containsKey('kcal'), isFalse); // never zero
      }

      expect((map['habits_week'] as Map)['habits'], isEmpty);
      expect(ctx.utf8Length, lessThanOrEqualTo(coachContextMaxBytes));
    });
  });

  group('buildCoachContext — nutrition', () {
    test('unmarked days are "not_marked", never zero', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          nutritionDays: [
            day('2025-03-14', marked: false, kcal: 9999), // ignored
            day('2025-03-15', marked: true, kcal: 1800),
          ],
        ),
        today: todayDate,
      );
      final days =
          (ctx.toMap()['nutrition_7d'] as Map)['days'] as List;
      final byDate = {for (final d in days) (d as Map)['date']: d};
      expect(byDate['2025-03-14']!['status'], 'not_marked');
      expect(byDate['2025-03-14']!.containsKey('kcal'), isFalse);
      expect(byDate['2025-03-15']!['status'], 'marked');
      expect(byDate['2025-03-15']!['kcal'], 1800);
      // days missing entirely are also not_marked
      expect(byDate['2025-03-09']!['status'], 'not_marked');
      final nut = ctx.toMap()['nutrition_7d'] as Map;
      expect(nut['days_marked'], 1);
      final avg = nut['averages'] as Map;
      expect(avg['kcal'], 1800);
      expect(avg['over_marked_days'], 1);
    });

    test('marked day with no meals is a real zero', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          nutritionDays: [day('2025-03-15', kcal: 0)],
        ),
        today: todayDate,
      );
      final nut = ctx.toMap()['nutrition_7d'] as Map;
      expect((nut['averages'] as Map)['kcal'], 0);
    });

    test('low_intake flag: ≥3 marked days under 75% of that day\'s target',
        () {
      // Target changes mid-window: days before 03-12 have no target and
      // cannot count toward low intake.
      final ctx = buildCoachContext(
        input: CoachContextInput(
          targets: [
            target(effectiveFrom: '2025-03-12', calories: 2000),
          ],
          nutritionDays: [
            day('2025-03-09', kcal: 100), // no target → not counted
            day('2025-03-10', kcal: 100), // no target → not counted
            day('2025-03-11', kcal: 100), // no target → not counted
            day('2025-03-12', kcal: 1000), // 50% of 2000 → low
            day('2025-03-13', kcal: 1400), // 70% → low
            day('2025-03-14', kcal: 1600), // 80% → not low
            day('2025-03-15', kcal: 1400), // 70% → low (3rd low day)
          ],
        ),
        today: todayDate,
      );
      final nut = ctx.toMap()['nutrition_7d'] as Map;
      expect(nut['low_intake_flag'], isTrue);
      expect((ctx.toMap()['flags'] as Map)['low_intake'], isTrue);
      final days = nut['days'] as List;
      final byDate = {for (final d in days) (d as Map)['date']: d};
      // per-day target only where one was in effect
      expect(byDate['2025-03-09']!.containsKey('target_kcal'), isFalse);
      expect(byDate['2025-03-12']!['target_kcal'], 2000);
    });

    test('low_intake flag stays false with fewer than 3 low days', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          targets: [target()],
          nutritionDays: [
            for (var i = 9; i <= 15; i++)
              day('2025-03-${i.toString().padLeft(2, '0')}', kcal: i <= 10 ? 1000 : 1900),
          ],
        ),
        today: todayDate,
      );
      expect(
        (ctx.toMap()['nutrition_7d'] as Map)['low_intake_flag'],
        isFalse,
      );
    });
  });

  group('buildCoachContext — profile / targets / weight', () {
    test('profile and current target sections', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          profile: const PlusProfile(
            sex: 'female',
            birthDate: '1990-06-15',
            heightCm: 165,
            activityKey: 'moderate',
            targetWeightKg: 60,
            weightUnit: 'kg',
            updatedAt: 1,
          ),
          targets: [
            target(effectiveFrom: '2025-03-20', calories: 9999), // future
            target(effectiveFrom: '2025-02-01', calories: 1900),
          ],
          latestWeight: const WeightEntry(
            id: 'w1',
            localDate: '2025-03-14',
            weightKg: 61.5,
            createdAt: 1,
            updatedAt: 1,
          ),
          average7dKg: 61.8,
          dailyWeights: const {'2025-03-14': 61.5, '2025-03-01': 62.0},
        ),
        today: todayDate,
      );
      final map = ctx.toMap();

      final profile = map['profile'] as Map;
      expect(profile['sex'], 'female');
      expect(profile['age_years'], 34); // birthday not yet reached in 2025
      expect(profile['height_cm'], 165);
      expect(profile['activity_key'], 'moderate');
      expect(profile['target_weight_kg'], 60);
      expect(profile['weight_unit'], 'kg');
      expect(profile['basis'], 'recorded');
      expect(jsonEncode(profile), isNot(contains('name')));

      // future target invisible; 02-01 row wins
      final t = map['targets'] as Map;
      expect(t['calories'], 1900);
      expect(t['effective_from'], '2025-02-01');

      final weight = map['weight'] as Map;
      final latest = weight['latest_weigh_in'] as Map;
      expect(latest['kg'], 61.5);
      expect(latest['local_date'], '2025-03-14');
      expect((weight['average_7d_kg'] as Map)['value'], 61.8);
      final trend = weight['trend_28d'] as Map;
      expect(trend['basis'], 'estimate');
      expect(trend['logged_days'], 2);
      expect(trend['has_enough_data'], isTrue);
      expect(trend['direction'], isIn(['flat', 'falling', 'rising']));
      expect((map['flags'] as Map)['weight_falling'], isA<bool>());
    });
  });

  group('buildCoachContext — habits week', () {
    test('week conversion across a month boundary (DD-MM-YYYY)', () {
      // today = Sat 2025-03-01 → week Mon 2025-02-24 … Sun 2025-03-02.
      final seenKeys = <String>[];
      final ctx = buildCoachContext(
        input: CoachContextInput(
          habits: [
            CoachHabitInput(
              name: 'Stretch',
              isDoneOn: (date) {
                seenKeys.add(date.dayKey); // 'DD-MM-YYYY'
                return date.dayKey == '27-02-2025';
              },
            ),
          ],
        ),
        today: DateTime(2025, 3, 1),
      );
      final habits = ctx.toMap()['habits_week'] as Map;
      expect(habits['week_start'], '2025-02-24');
      expect(habits['week_end'], '2025-03-02');
      // predicate saw exactly the 7 local dates, correct format
      expect(seenKeys, hasLength(7));
      expect(seenKeys.first, '24-02-2025');
      expect(seenKeys.last, '02-03-2025');
      expect(seenKeys, containsAll([
        '24-02-2025', '25-02-2025', '26-02-2025', '27-02-2025',
        '28-02-2025', '01-03-2025', '02-03-2025',
      ]));
      final h = (habits['habits'] as List).single as Map;
      expect(h['done_days'], 1);
      expect(h['days'], [
        false, false, false, true, false, false, false,
      ]);
    });

    test('habit names are clipped and list capped', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          habits: [
            for (var i = 0; i < 20; i++)
              CoachHabitInput(
                name: 'Habit-$i-${'x' * 60}',
                isDoneOn: (_) => i.isEven,
              ),
          ],
        ),
        today: todayDate,
      );
      final habits = (ctx.toMap()['habits_week'] as Map)['habits'] as List;
      expect(habits.length, lessThanOrEqualTo(12));
      expect((habits.first as Map)['name'].toString().length, lessThanOrEqualTo(40));
    });
  });

  group('buildCoachContext — wallet', () {
    test('absent when not shared', () {
      final ctx = buildCoachContext(
        input: const CoachContextInput(),
        today: todayDate,
      );
      expect(ctx.toMap().containsKey('wallet'), isFalse);
    });

    test('present with spent vs budget and top categories', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          wallet: const CoachWalletInput(
            month: '2025-03',
            budget: 50000,
            spent: 32000,
            categories: [
              CoachWalletCategory(label: 'Food', total: 20000),
              CoachWalletCategory(label: 'Transport', total: 8000),
              CoachWalletCategory(label: 'Fun', total: 4000),
            ],
          ),
        ),
        today: todayDate,
      );
      final w = ctx.toMap()['wallet'] as Map;
      expect(w['month'], '2025-03');
      expect(w['budget'], 50000);
      expect(w['spent'], 32000);
      expect(w['left'], 18000);
      final cats = w['top_categories'] as List;
      expect(cats, hasLength(3));
      expect((cats.first as Map)['label'], 'Food');
      expect((cats.first as Map)['total'], 20000);
    });

    test('budget 0 → left is null (unset, not zero-spent)', () {
      final ctx = buildCoachContext(
        input: const CoachContextInput(
          wallet: CoachWalletInput(month: '2025-03', budget: 0, spent: 5000),
        ),
        today: todayDate,
      );
      expect((ctx.toMap()['wallet'] as Map)['left'], isNull);
    });
  });

  group('buildCoachContext — size cap', () {
    test('worst-case input stays ≤ 8 KB', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          profile: const PlusProfile(
            sex: 'male',
            birthDate: '1985-01-01',
            heightCm: 180.5,
            activityKey: 'extra',
            targetWeightKg: 75,
            weightUnit: 'lb',
            updatedAt: 1,
          ),
          latestWeight: const WeightEntry(
            id: 'w',
            localDate: '2025-03-15',
            weightKg: 80.123456,
            createdAt: 1,
            updatedAt: 1,
          ),
          average7dKg: 80.1,
          dailyWeights: {
            for (var i = 0; i < 28; i++)
              // spread weights across the whole window
              _key(DateTime(2025, 3, 15).subtract(Duration(days: i))):
                  80.0 + i * 0.01,
          },
          targets: [target()],
          nutritionDays: [
            for (var i = 9; i <= 15; i++)
              day('2025-03-${i.toString().padLeft(2, '0')}', kcal: 2100, waterMl: 3000),
          ],
          habits: [
            for (var i = 0; i < 30; i++)
              CoachHabitInput(
                name: 'A-very-long-habit-name-that-keeps-going-$i',
                isDoneOn: (d) => d.weekday.isEven,
              ),
          ],
          wallet: CoachWalletInput(
            month: '2025-03',
            budget: 999999,
            spent: 888888,
            categories: [
              for (var i = 0; i < 20; i++)
                CoachWalletCategory(
                  label: 'Category-with-a-rather-long-label-$i',
                  total: 100000 - i,
                ),
            ],
          ),
        ),
        today: todayDate,
      );
      expect(ctx.utf8Length, lessThanOrEqualTo(coachContextMaxBytes));
      // and it still parses as JSON
      expect(() => jsonDecode(ctx.toJson()), returnsNormally);
    });
  });
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
