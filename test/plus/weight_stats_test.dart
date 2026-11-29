import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/features/fuel/data/weight_stats.dart';

WeightEntry _entry(String day, double kg, {String id = 'x', int at = 0}) =>
    WeightEntry(
      id: id,
      localDate: day,
      weightKg: kg,
      createdAt: at,
      updatedAt: at,
    );

void main() {
  final today = DateTime(2025, 6, 15); // a Sunday

  group('dailyRepresentativeWeights', () {
    test('means all entries of a day', () {
      final reps = dailyRepresentativeWeights([
        _entry('2025-06-10', 80, id: 'a'),
        _entry('2025-06-10', 82, id: 'b'),
        _entry('2025-06-11', 81, id: 'c'),
      ]);
      expect(reps['2025-06-10'], 81);
      expect(reps['2025-06-11'], 81);
      expect(reps.length, 2);
    });
  });

  group('averageForLastDays', () {
    test('means logged days in the trailing 7-day window', () {
      final reps = {
        '2025-06-15': 80.0, // today
        '2025-06-12': 82.0, // 3 days ago
        '2025-06-09': 84.0, // 6 days ago — still inside 7 days
      };
      expect(averageForLastDays(reps, 7, today: today), closeTo(82, 0.001));
    });

    test('unlogged days are skipped, not counted as zero', () {
      final reps = {'2025-06-15': 80.0};
      // Only one logged day in the window: average is 80, not 80/7.
      expect(averageForLastDays(reps, 7, today: today), 80);
    });

    test('days outside the window are excluded', () {
      final reps = {
        '2025-06-15': 80.0,
        '2025-06-08': 200.0, // 7 days ago — outside a 7-day window
      };
      expect(averageForLastDays(reps, 7, today: today), 80);
    });

    test('returns null when nothing in the window was logged', () {
      final reps = {'2025-01-01': 80.0};
      expect(averageForLastDays(reps, 7, today: today), isNull);
    });
  });

  group('chartSeries', () {
    test('returns ascending spots for logged days only', () {
      final reps = {
        '2025-06-15': 80.0,
        '2025-06-13': 81.5,
        '2025-06-01': 79.0,
      };
      final series = chartSeries(reps, days: 90, today: today);
      expect(series.map((s) => s.day),
          ['2025-06-01', '2025-06-13', '2025-06-15']);
      expect(series.last.kg, 80);
    });

    test('respects the day window', () {
      final reps = {
        '2025-06-15': 80.0,
        '2025-03-20': 90.0, // ~87 days before — outside 90? inside; use days:10
      };
      final series = chartSeries(reps, days: 10, today: today);
      expect(series.map((s) => s.day), ['2025-06-15']);
    });
  });

  group('unit conversion', () {
    test('kg ↔ lb round-trips', () {
      expect(lbToKg(kgToLb(80)), closeTo(80, 0.0001));
      expect(kgToLb(1), closeTo(2.20462, 0.00001));
    });

    test('roundForDisplay keeps one decimal', () {
      expect(roundForDisplay(80.04), 80.0);
      expect(roundForDisplay(80.06), 80.1);
      expect(roundForDisplay(kgToLb(80)), 176.4);
    });
  });
}
