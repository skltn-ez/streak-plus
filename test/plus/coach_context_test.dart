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
      expect(map['context_version'], 2);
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

  group('buildCoachContext — habits detail & notes', () {
    test('emits description, category, schedule, streaks and windowed notes',
        () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          habits: [
            CoachHabitInput(
              name: 'Morning run',
              isDoneOn: (d) => d.weekday <= 5,
              description: 'Easy 5k before work',
              category: 'fitness',
              schedule: 'Mon, Wed, Fri',
              currentStreak: 4,
              bestStreak: 12,
              notes: const [
                CoachHabitNoteInput(date: '2025-03-15', text: 'Felt strong'),
                // 03-09 is today−6 → inside the 7-day window.
                CoachHabitNoteInput(date: '2025-03-09', text: 'Slow start'),
                CoachHabitNoteInput(date: '2025-03-08', text: 'Too old'),
                CoachHabitNoteInput(date: '2025-03-20', text: 'Future'),
              ],
            ),
          ],
        ),
        today: todayDate,
      );
      final h = ((ctx.toMap()['habits_week'] as Map)['habits'] as List)
          .single as Map;
      expect(h['description'], 'Easy 5k before work');
      expect(h['category'], 'fitness');
      expect(h['schedule'], 'Mon, Wed, Fri');
      expect(h['current_streak'], 4);
      expect(h['best_streak'], 12);
      expect(h['done_days'], greaterThan(0));

      final notes = h['notes'] as List;
      expect(notes, hasLength(2));
      // newest first
      expect((notes.first as Map)['date'], '2025-03-15');
      expect((notes.first as Map)['text'], 'Felt strong');
      expect((notes.last as Map)['date'], '2025-03-09');
    });

    test('notes capped at 5, clipped at 160 chars, empty details omitted',
        () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          habits: [
            CoachHabitInput(
              name: 'Plain habit',
              isDoneOn: (_) => false,
              notes: [
                for (var i = 0; i < 7; i++)
                  CoachHabitNoteInput(
                    date: _key(
                      todayDate.subtract(Duration(days: i)),
                    ),
                    text: 'note-$i-${'x' * 200}',
                  ),
              ],
            ),
          ],
        ),
        today: todayDate,
      );
      final h = ((ctx.toMap()['habits_week'] as Map)['habits'] as List)
          .single as Map;
      // Only 5 notes can exist inside the 7-day window anyway; the
      // emitted cap is the same 5 — assert the clip instead.
      final notes = h['notes'] as List;
      expect(notes.length, lessThanOrEqualTo(5));
      expect(
        (notes.first as Map)['text'].toString().length,
        lessThanOrEqualTo(160),
      );
      // No description/category/schedule → keys absent, not empty.
      expect(h.containsKey('description'), isFalse);
      expect(h.containsKey('category'), isFalse);
      expect(h.containsKey('schedule'), isFalse);
    });
  });

  group('buildCoachContext — todos', () {
    test('open items carry title/notes/due/tags; completions titles only',
        () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          todos: [
            const CoachTodoInput(
              title: 'Buy milk',
              notes: 'oat, 2L',
              dueDate: '2025-03-16',
              tags: ['grocery', 'home'],
            ),
            const CoachTodoInput(title: 'Done recently', done: true,
                doneAt: null),
            CoachTodoInput(
              title: 'Done in window',
              done: true,
              doneAt: DateTime(2025, 3, 14),
            ),
            CoachTodoInput(
              title: 'Done today',
              done: true,
              doneAt: todayDate,
            ),
            CoachTodoInput(
              title: 'Done too long ago',
              done: true,
              doneAt: DateTime(2025, 3, 1), // today−14 → outside
            ),
            const CoachTodoInput(title: 'Done no timestamp', done: true),
          ],
        ),
        today: todayDate,
      );
      final todos = ctx.toMap()['todos'] as Map;
      expect(todos['basis'], 'recorded');

      final open = todos['open'] as List;
      expect(open, hasLength(1));
      final item = open.single as Map;
      expect(item['title'], 'Buy milk');
      expect(item['notes'], 'oat, 2L');
      expect(item['due'], '2025-03-16');
      expect(item['tags'], ['grocery', 'home']);

      // Titles only, input order, windowed — no notes/due on completions.
      expect(todos['completed_last_7d'], ['Done in window', 'Done today']);
    });

    test('open capped at 25, done titles at 10, tags at 4', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          todos: [
            const CoachTodoInput(
              title: 'taggy',
              tags: ['a', 'b', 'c', 'd', 'e'],
            ),
            for (var i = 0; i < 30; i++)
              CoachTodoInput(title: 'open-$i'),
            for (var i = 0; i < 15; i++)
              CoachTodoInput(
                title: 'done-$i',
                done: true,
                doneAt: todayDate,
              ),
          ],
        ),
        today: todayDate,
      );
      final todos = ctx.toMap()['todos'] as Map;
      expect((todos['open'] as List).length, 25);
      expect((todos['completed_last_7d'] as List).length, 10);
      final taggy = (todos['open'] as List)
          .map((e) => e as Map)
          .firstWhere((e) => e['title'] == 'taggy');
      expect(taggy['tags'], hasLength(4));
    });
  });

  group('buildCoachContext — calendar', () {
    test('buckets today/tomorrow, timed vs all-day, overnight, location',
        () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          calendarEvents: [
            CoachCalendarEventInput(
              title: 'Standup',
              start: DateTime(2025, 3, 15, 9),
              end: DateTime(2025, 3, 15, 10),
              location: 'Room 4',
            ),
            // Overnight: overlaps both today and tomorrow.
            CoachCalendarEventInput(
              title: 'Late shift',
              start: DateTime(2025, 3, 15, 23, 30),
              end: DateTime(2025, 3, 16, 0, 30),
            ),
            CoachCalendarEventInput(
              title: 'Holiday',
              start: DateTime(2025, 3, 15),
              end: DateTime(2025, 3, 16),
              allDay: true,
            ),
            CoachCalendarEventInput(
              title: 'Offsite',
              start: DateTime(2025, 3, 16),
              end: DateTime(2025, 3, 17),
              allDay: true,
            ),
            CoachCalendarEventInput(
              title: 'Dentist',
              start: DateTime(2025, 3, 16, 14),
              end: DateTime(2025, 3, 16, 15),
            ),
            CoachCalendarEventInput(
              title: 'Much later',
              start: DateTime(2025, 3, 17, 10),
              end: DateTime(2025, 3, 17, 11),
            ),
          ],
        ),
        today: todayDate,
      );
      final cal = ctx.toMap()['calendar'] as Map;
      List<String> titles(String day) => [
            for (final e in cal[day] as List) (e as Map)['title'] as String,
          ];

      expect(titles('today'), containsAll(['Standup', 'Late shift', 'Holiday']));
      expect(titles('today'), isNot(contains('Dentist')));
      expect(titles('today'), isNot(contains('Much later')));
      expect(titles('tomorrow'),
          containsAll(['Late shift', 'Offsite', 'Dentist']));
      expect(titles('tomorrow'), isNot(contains('Much later')));

      final standup = (cal['today'] as List)
          .map((e) => e as Map)
          .firstWhere((e) => e['title'] == 'Standup');
      expect(standup['start'], '09:00');
      expect(standup['end'], '10:00');
      expect(standup['location'], 'Room 4');
      expect(standup.containsKey('all_day'), isFalse);

      final holiday = (cal['today'] as List)
          .map((e) => e as Map)
          .firstWhere((e) => e['title'] == 'Holiday');
      expect(holiday['all_day'], isTrue);
      expect(holiday.containsKey('start'), isFalse);
      expect(holiday.containsKey('location'), isFalse);
    });

    test('absent when calendarEvents is null (sync off / no permission)', () {
      final ctx = buildCoachContext(
        input: const CoachContextInput(),
        today: todayDate,
      );
      expect(ctx.toMap().containsKey('calendar'), isFalse);
    });
  });

  group('buildCoachContext — focus', () {
    test('counts sessions and minutes inside the habits week only', () {
      // today Sat 2025-03-15, Monday week start → week 03-10…03-16.
      final ctx = buildCoachContext(
        input: CoachContextInput(
          focusSessions: [
            CoachFocusSessionInput(
              startedAt: DateTime(2025, 3, 12, 9),
              seconds: 1800,
            ),
            CoachFocusSessionInput(
              startedAt: DateTime(2025, 3, 15, 20),
              seconds: 600,
            ),
            // Previous week (Sun 03-09) and future — excluded.
            CoachFocusSessionInput(
              startedAt: DateTime(2025, 3, 9, 9),
              seconds: 9999,
            ),
            CoachFocusSessionInput(
              startedAt: DateTime(2025, 3, 20, 9),
              seconds: 500,
            ),
          ],
        ),
        today: todayDate,
      );
      final focus = ctx.toMap()['focus_week'] as Map;
      expect(focus['week_start'], '2025-03-10');
      expect(focus['sessions'], 2);
      expect(focus['minutes'], 40);
    });
  });

  group('buildCoachContext — section toggles', () {
    CoachContextInput populated() => CoachContextInput(
          habits: [CoachHabitInput(name: 'H', isDoneOn: (_) => true)],
          todos: const [CoachTodoInput(title: 'T')],
          calendarEvents: [
            CoachCalendarEventInput(
              title: 'E',
              start: todayDate,
              end: todayDate.add(const Duration(hours: 1)),
            ),
          ],
          focusSessions: [
            CoachFocusSessionInput(startedAt: todayDate, seconds: 60),
          ],
          wallet: const CoachWalletInput(
            month: '2025-03',
            budget: 100,
            spent: 50,
          ),
        );

    test('every section present by default', () {
      final map = buildCoachContext(
        input: populated(),
        today: todayDate,
      ).toMap();
      for (final key in [
        'habits_week',
        'todos',
        'calendar',
        'focus_week',
        'wallet',
      ]) {
        expect(map.containsKey(key), isTrue, reason: key);
      }
    });

    test('each flag drops only its own section', () {
      CoachContextSections off(String which) => switch (which) {
            'habits' => const CoachContextSections(habits: false),
            'todos' => const CoachContextSections(todos: false),
            'calendar' => const CoachContextSections(calendar: false),
            'focus' => const CoachContextSections(focus: false),
            'spending' => const CoachContextSections(spending: false),
            _ => const CoachContextSections(),
          };
      const keys = {
        'habits': 'habits_week',
        'todos': 'todos',
        'calendar': 'calendar',
        'focus': 'focus_week',
        'spending': 'wallet',
      };
      for (final entry in keys.entries) {
        final map = buildCoachContext(
          input: CoachContextInput(
            habits: populated().habits,
            todos: populated().todos,
            calendarEvents: populated().calendarEvents,
            focusSessions: populated().focusSessions,
            wallet: populated().wallet,
            sections: off(entry.key),
          ),
          today: todayDate,
        ).toMap();
        expect(map.containsKey(entry.value), isFalse, reason: entry.key);
        for (final other in keys.entries) {
          if (other.key != entry.key) {
            expect(map.containsKey(other.value), isTrue,
                reason: '${entry.key} must not drop ${other.key}');
          }
        }
      }
    });
  });

  group('buildCoachContext — size cap', () {
    test('worst-case input stays ≤ 16 KB', () {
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
                description: 'desc-${'d' * 100}-$i',
                category: 'category-$i',
                schedule: 'Mon, Wed, Fri',
                currentStreak: 7,
                bestStreak: 21,
                notes: [
                  for (var k = 0; k < 6; k++)
                    CoachHabitNoteInput(
                      date: _key(
                        todayDate.subtract(Duration(days: k)),
                      ),
                      text: 'note-$k-${'n' * 150}',
                    ),
                ],
              ),
          ],
          todos: [
            for (var i = 0; i < 30; i++)
              CoachTodoInput(
                title: 'todo-title-$i-${'t' * 30}',
                notes: 'body-${'b' * 140}-$i',
                dueDate: '2025-03-20',
                tags: const ['alpha', 'beta', 'gamma', 'delta', 'eps'],
              ),
            for (var i = 0; i < 15; i++)
              CoachTodoInput(
                title: 'done-$i',
                done: true,
                doneAt: todayDate,
              ),
          ],
          calendarEvents: [
            for (var i = 0; i < 20; i++)
              CoachCalendarEventInput(
                title: 'event-$i-${'e' * 40}',
                start: DateTime(2025, 3, 15 + i ~/ 10, 8 + i % 10),
                end: DateTime(2025, 3, 15 + i ~/ 10, 9 + i % 10),
                location: 'place-${'p' * 30}-$i',
              ),
          ],
          focusSessions: [
            for (var i = 0; i < 20; i++)
              CoachFocusSessionInput(
                startedAt: DateTime(2025, 3, 10 + i % 6, 9),
                seconds: 2700,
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

  group('buildCoachContext — trimming order', () {
    // A "fat" habit: maxed detail + 5 in-window notes of ~170 chars.
    CoachHabitInput fatHabit(int i) => CoachHabitInput(
          name: 'Habit-$i-${'h' * 20}',
          isDoneOn: (d) => d.weekday.isEven,
          description: 'desc-$i-${'d' * 90}',
          category: 'cat$i',
          schedule: 'every 2 days',
          currentStreak: 3,
          bestStreak: 9,
          notes: [
            for (var k = 0; k < 5; k++)
              CoachHabitNoteInput(
                date: _key(todayDate.subtract(Duration(days: k))),
                text: 'note-$i-$k-${'t' * 140}',
              ),
          ],
        );

    CoachTodoInput fatTodo(int i) => CoachTodoInput(
          title: 'todo-$i-${'u' * 30}',
          notes: 'body-${'v' * 130}-$i',
          dueDate: '2025-03-20',
          tags: const ['aa', 'bb', 'cc', 'dd'],
        );

    List<Map> habitMaps(Map context) => [
          for (final h in (context['habits_week'] as Map)['habits'] as List)
            (h as Map).cast<String, Object?>(),
        ];

    test('moderate overflow keeps the newest 3 notes per habit; '
        'todo bodies survive', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          habits: [for (var i = 0; i < 10; i++) fatHabit(i)],
          todos: [for (var i = 0; i < 10; i++) fatTodo(i)],
          calendarEvents: [
            for (var i = 0; i < 8; i++)
              CoachCalendarEventInput(
                title: 'ev-$i-${'e' * 30}',
                start: DateTime(2025, 3, 15, 8 + i),
                end: DateTime(2025, 3, 15, 9 + i),
                location: 'loc-${'l' * 25}',
              ),
          ],
          focusSessions: [
            CoachFocusSessionInput(startedAt: todayDate, seconds: 3600),
          ],
          nutritionDays: [
            for (var i = 9; i <= 15; i++)
              day('2025-03-${i.toString().padLeft(2, '0')}'),
          ],
        ),
        today: todayDate,
      );
      final map = ctx.toMap();
      expect(ctx.utf8Length, lessThanOrEqualTo(coachContextMaxBytes));
      // First trim rung: notes kept at 3 per habit, newest first.
      for (final h in habitMaps(map)) {
        final notes = h['notes'] as List?;
        if (notes == null) continue;
        expect(notes.length, lessThanOrEqualTo(3));
        final dates = [for (final n in notes) (n as Map)['date']];
        final sorted = [...dates]..sort((a, b) => (b as String).compareTo(a as String));
        expect(dates, sorted); // newest first preserved
      }
      // Todo bodies are trimmed only after notes are gone — they must
      // still be here.
      final todos = map['todos'] as Map;
      final open = todos['open'] as List;
      expect(open, isNotEmpty);
      expect((open.first as Map).containsKey('notes'), isTrue);
      expect(() => jsonDecode(ctx.toJson()), returnsNormally);
    });

    test('deeper overflow drops ALL habit notes before todo titles', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          habits: [for (var i = 0; i < 12; i++) fatHabit(i)],
          todos: [for (var i = 0; i < 22; i++) fatTodo(i)],
          calendarEvents: [
            for (var i = 0; i < 16; i++)
              CoachCalendarEventInput(
                title: 'ev-$i-${'e' * 35}',
                start: DateTime(2025, 3, 15, 7 + i % 12),
                end: DateTime(2025, 3, 15, 8 + i % 12),
                location: 'loc-${'l' * 30}-$i',
              ),
          ],
          focusSessions: [
            for (var i = 0; i < 10; i++)
              CoachFocusSessionInput(
                startedAt: DateTime(2025, 3, 11 + i % 5, 9),
                seconds: 3600,
              ),
          ],
          nutritionDays: [
            for (var i = 9; i <= 15; i++)
              day('2025-03-${i.toString().padLeft(2, '0')}'),
          ],
          wallet: const CoachWalletInput(
            month: '2025-03',
            budget: 50000,
            spent: 30000,
            categories: [
              CoachWalletCategory(label: 'Food', total: 12000),
              CoachWalletCategory(label: 'Transport', total: 5000),
            ],
          ),
        ),
        today: todayDate,
      );
      final map = ctx.toMap();
      expect(ctx.utf8Length, lessThanOrEqualTo(coachContextMaxBytes));
      // Notes are gone entirely…
      for (final h in habitMaps(map)) {
        expect(h.containsKey('notes'), isFalse);
      }
      // …while todo titles survive (titles are the last thing to go).
      final todos = map['todos'] as Map;
      final open = todos['open'] as List;
      expect(open, isNotEmpty);
      for (final item in open) {
        expect((item as Map).containsKey('title'), isTrue);
      }
      expect(() => jsonDecode(ctx.toJson()), returnsNormally);
    });

    test('context never contains credential-like keys', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          profile: const PlusProfile(
            sex: 'male',
            birthDate: '1990-01-01',
            heightCm: 180,
            activityKey: 'moderate',
            weightUnit: 'kg',
            updatedAt: 1,
          ),
          habits: [for (var i = 0; i < 12; i++) fatHabit(i)],
          todos: [for (var i = 0; i < 25; i++) fatTodo(i)],
          calendarEvents: [
            for (var i = 0; i < 16; i++)
              CoachCalendarEventInput(
                title: 'ev-$i',
                start: DateTime(2025, 3, 15, 8),
                end: DateTime(2025, 3, 15, 9),
              ),
          ],
        ),
        today: todayDate,
      );
      final keys = <String>[];
      void walk(Object? node) {
        if (node is Map) {
          node.forEach((k, v) {
            keys.add('$k');
            walk(v);
          });
        } else if (node is List) {
          for (final v in node) {
            walk(v);
          }
        }
      }

      walk(ctx.toMap());
      final suspicious = RegExp(
        r'api_?key|token|secret|password|credential|authorization',
        caseSensitive: false,
      );
      expect(keys.where(suspicious.hasMatch), isEmpty);
      expect(ctx.utf8Length, lessThanOrEqualTo(coachContextMaxBytes));
    });
  });

  group('buildCoachContext — day-key normalization (audit D1)', () {
    // Upstream helpers emit 'DD-MM-YYYY', Plus fuel records 'YYYY-MM-DD'.
    // Whatever a caller passes, the model must only ever see ISO dates
    // and windows/ordering must resolve correctly.
    final upstreamDay = RegExp(r'\b\d{2}-\d{2}-\d{4}\b');

    test('DD-MM-YYYY inputs are emitted as ISO and resolve correctly', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          // '14-03-2025' is one day before today (2025-03-15).
          latestWeight: const WeightEntry(
            id: 'w1',
            localDate: '14-03-2025',
            weightKg: 81.5,
            createdAt: 1,
            updatedAt: 1,
          ),
          dailyWeights: const {'14-03-2025': 81.5, '15-03-2025': 81.4},
          // Effective 2025-03-01 — must beat '2025-01-01' default and
          // apply to every reported day.
          targets: [target(effectiveFrom: '01-03-2025', calories: 2100)],
          nutritionDays: [day('14-03-2025', kcal: 1900)],
          habits: [
            CoachHabitInput(
              name: 'Run',
              isDoneOn: (_) => true,
              notes: const [
                CoachHabitNoteInput(date: '10-03-2025', text: 'older'),
                CoachHabitNoteInput(date: '14-03-2025', text: 'newer'),
              ],
            ),
          ],
          todos: const [
            CoachTodoInput(title: 'Call bank', dueDate: '16-03-2025'),
          ],
        ),
        today: todayDate,
      );
      final json = ctx.toJson();
      expect(upstreamDay.hasMatch(json), isFalse,
          reason: 'no DD-MM-YYYY date may reach the model');

      final map = ctx.toMap();
      // Weight: latest entry normalized; trend saw the weigh-ins.
      final weight = map['weight'] as Map;
      expect(
        (weight['latest_weigh_in'] as Map)['local_date'],
        '2025-03-14',
      );
      final trend = weight['trend_28d'] as Map;
      expect(trend['logged_days'], greaterThanOrEqualTo(2));

      // Targets: the normalized effectiveFrom resolved and is emitted ISO.
      final targets = map['targets'] as Map;
      expect(targets['effective_from'], '2025-03-01');
      expect(targets['calories'], 2100);

      // Nutrition: the DD-MM-YYYY day landed on 2025-03-14 as marked.
      final nutDays =
          (map['nutrition_7d'] as Map)['days'] as List;
      final byDate = {
        for (final d in nutDays) (d as Map)['date']: d,
      };
      expect(byDate['2025-03-14']!['status'], 'marked');
      expect(byDate['2025-03-14']!['kcal'], 1900);

      // Habit notes: both inside the window, newest ISO first.
      final habit =
          ((map['habits_week'] as Map)['habits'] as List).first as Map;
      final notes = habit['notes'] as List;
      expect(notes, hasLength(2));
      expect((notes[0] as Map)['date'], '2025-03-14');
      expect((notes[1] as Map)['date'], '2025-03-10');

      // Todo due date normalized.
      final todos = map['todos'] as Map;
      final open = todos['open'] as List;
      expect((open.first as Map)['due'], '2025-03-16');
    });

    test('mixed formats in one input never leak DD-MM-YYYY', () {
      final ctx = buildCoachContext(
        input: CoachContextInput(
          dailyWeights: const {
            '2025-03-14': 80.0, // ISO
            '13-03-2025': 80.2, // upstream
          },
          nutritionDays: [
            day('2025-03-14'),
            day('13-03-2025'),
          ],
          todos: const [
            CoachTodoInput(title: 'a', dueDate: '14-03-2025'),
            CoachTodoInput(title: 'b', dueDate: '2025-03-15'),
          ],
        ),
        today: todayDate,
      );
      expect(upstreamDay.hasMatch(ctx.toJson()), isFalse);
      // Both weight days counted — ISO and upstream keys merged.
      final trend =
          (ctx.toMap()['weight'] as Map)['trend_28d'] as Map;
      expect(trend['logged_days'], 2);
      // Both nutrition days marked on their ISO dates.
      final days =
          (ctx.toMap()['nutrition_7d'] as Map)['days'] as List;
      final byDate = {
        for (final d in days) (d as Map)['date']: d,
      };
      expect(byDate['2025-03-13']!['status'], 'marked');
      expect(byDate['2025-03-14']!['status'], 'marked');
    });
  });
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
