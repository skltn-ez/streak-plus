import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/coach/data/coach_weight_trend.dart';

void main() {
  final today = DateTime(2025, 3, 15);

  String key(DateTime base, int offset) {
    final d = DateTime(base.year, base.month, base.day + offset);
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  Map<String, double> series(Map<int, double> offsetToKg) => {
        for (final e in offsetToKg.entries)
          // offset 0 = today, negative = days before
          key(today, e.key): e.value,
      };

  group('analyzeWeightTrend', () {
    test('empty input → insufficient data, flat', () {
      final t = analyzeWeightTrend(const {}, today: today);
      expect(t.hasEnoughData, isFalse);
      expect(t.loggedDays, 0);
      expect(t.direction, WeightTrendDirection.flat);
    });

    test('single weigh-in → insufficient data', () {
      final t = analyzeWeightTrend(series({0: 80}), today: today);
      expect(t.hasEnoughData, isFalse);
      expect(t.loggedDays, 1);
    });

    test('two points exactly at deadband → flat', () {
      // -0.10 kg/week over 28 days ≈ -0.4 kg total; use a clear in-band
      // slope: -0.05 kg/week.
      final t = analyzeWeightTrend(
        series({-27: 80.0, 0: 79.65}),
        today: today,
      );
      expect(t.hasEnoughData, isTrue);
      expect(t.loggedDays, 2);
      expect(t.direction, WeightTrendDirection.flat);
      expect(t.slopeKgPerWeek, closeTo(-0.35 / 27 * 7, 0.001));
    });

    test('deadband boundary: -0.099 kg/week is flat, -0.11 is falling', () {
      // Two points 27 days apart; drop = slope_per_week * 27/7.
      Map<String, double> twoPoint(double kgPerWeek) => series({
            -27: 80.0,
            0: 80.0 + kgPerWeek * 27 / 7,
          });
      expect(
        analyzeWeightTrend(twoPoint(-0.099), today: today).direction,
        WeightTrendDirection.flat,
      );
      expect(
        analyzeWeightTrend(twoPoint(-0.11), today: today).direction,
        WeightTrendDirection.falling,
      );
      expect(
        analyzeWeightTrend(twoPoint(0.099), today: today).direction,
        WeightTrendDirection.flat,
      );
      expect(
        analyzeWeightTrend(twoPoint(0.11), today: today).direction,
        WeightTrendDirection.rising,
      );
    });

    test('falling beyond deadband', () {
      // -1.0 kg over the window ⇒ ≈ -0.26 kg/week.
      final t = analyzeWeightTrend(
        series({-27: 82.0, -14: 81.0, 0: 81.0}),
        today: today,
      );
      expect(t.direction, WeightTrendDirection.falling);
      expect(t.slopeKgPerWeek, lessThan(-weightTrendDeadbandKgPerWeek));
    });

    test('rising beyond deadband', () {
      final t = analyzeWeightTrend(
        series({-27: 80.0, -14: 80.5, 0: 81.0}),
        today: today,
      );
      expect(t.direction, WeightTrendDirection.rising);
      expect(t.slopeKgPerWeek, greaterThan(weightTrendDeadbandKgPerWeek));
    });

    test('unlogged days are skipped, not zeroed', () {
      // Sparse logging: weights only at window edges; middle gaps must
      // not drag the slope toward zero.
      final t = analyzeWeightTrend(
        series({-27: 90.0, 0: 80.0}),
        today: today,
      );
      expect(t.loggedDays, 2);
      expect(t.direction, WeightTrendDirection.falling);
      // Slope uses real day offsets: -10 kg / 27 days * 7 ≈ -2.59 kg/week.
      expect(t.slopeKgPerWeek, closeTo(-10 / 27 * 7, 0.01));
    });

    test('points outside the 28-day window are ignored', () {
      final weights = series({-27: 80.0, 0: 80.0})
        ..[key(today, -40)] = 200.0 // way outside, must not skew
        ..[key(today, 5)] = 200.0; // future, must not skew
      final t = analyzeWeightTrend(weights, today: today);
      expect(t.loggedDays, 2);
      expect(t.direction, WeightTrendDirection.flat);
    });

    test('window edges are inclusive (today and today-27)', () {
      final weights = {
        key(today, 0): 80.0,
        key(today, -27): 80.0,
        key(today, -28): 200.0, // one day too old
        key(today, 1): 200.0, // future
      };
      final t = analyzeWeightTrend(weights, today: today);
      expect(t.loggedDays, 2);
    });

    test('custom windowDays is honoured', () {
      final weights = series({-6: 80.0, 0: 81.0}); // 1 kg/week rise in 7d
      final t = analyzeWeightTrend(weights, today: today, windowDays: 7);
      expect(t.direction, WeightTrendDirection.rising);
      final t28 = analyzeWeightTrend(weights, today: today);
      expect(t28.loggedDays, 2);
      // Same two points → same slope regardless of window width.
      expect(t28.direction, WeightTrendDirection.rising);
    });
  });
}
