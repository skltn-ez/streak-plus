import 'package:streak/features/fuel/data/fuel_dates.dart';

/// 28-day weight trend for the AI coach context (Streak+ phase-coach §3,
/// FLIGHTDECK PLAN §2.3 deadband).
///
/// Pure Dart — no Flutter, no Hive. The caller passes the daily
/// representative weights (`FuelController.dailyWeights`,
/// 'YYYY-MM-DD' → kg) and `today`; unlogged days are simply absent and are
/// never treated as zero.

/// Direction labels for [WeightTrend.direction].
enum WeightTrendDirection {
  /// Slope within the ±0.10 kg/week maintenance deadband (PLAN §2.3).
  flat,

  /// Losing more than 0.10 kg/week.
  falling,

  /// Gaining more than 0.10 kg/week.
  rising,
}

/// Result of [analyzeWeightTrend].
class WeightTrend {
  const WeightTrend({
    required this.slopeKgPerWeek,
    required this.direction,
    required this.loggedDays,
    required this.hasEnoughData,
  });

  /// Least-squares slope over the window, expressed per week. Null-safe:
  /// only meaningful when [hasEnoughData] is true.
  final double slopeKgPerWeek;

  final WeightTrendDirection direction;

  /// Number of days inside the window that had a weigh-in.
  final int loggedDays;

  /// True when the window contains at least 2 logged days — the minimum
  /// for a slope to mean anything. With fewer points the direction is
  /// reported as [WeightTrendDirection.flat] and callers should treat the
  /// trend as "not enough data" rather than as a real plateau.
  final bool hasEnoughData;
}

/// PLAN §2.3 / phase-coach maintenance deadband: |slope| ≤ 0.10 kg/week
/// counts as maintained.
const weightTrendDeadbandKgPerWeek = 0.10;

/// Default trend window in calendar days.
const weightTrendWindowDays = 28;

/// Least-squares slope of the daily representative weights over the
/// trailing [windowDays] calendar days ending at [today] (inclusive).
///
/// x is the real day offset from the window start (not the index of
/// logged points), so gaps don't compress the timeline and bias the
/// slope. Days without a weigh-in are skipped — unlogged ≠ zero.
///
/// Enough data = ≥2 logged days in the window (documented choice: a
/// single weigh-in can never show a trend). The slope is kg/week;
/// [WeightTrendDirection] applies the ±0.10 kg/week deadband.
WeightTrend analyzeWeightTrend(
  Map<String, double> dailyWeights, {
  required DateTime today,
  int windowDays = weightTrendWindowDays,
}) {
  final base = DateTime(today.year, today.month, today.day);
  final points = <({double x, double y})>[];
  for (var offset = 0; offset < windowDays; offset++) {
    final day = DateTime(base.year, base.month, base.day - (windowDays - 1) + offset);
    final kg = dailyWeights[fuelDayKey(day)];
    if (kg == null) continue;
    points.add((x: offset.toDouble(), y: kg));
  }

  if (points.length < 2) {
    return WeightTrend(
      slopeKgPerWeek: 0,
      direction: WeightTrendDirection.flat,
      loggedDays: points.length,
      hasEnoughData: false,
    );
  }

  final n = points.length;
  var sumX = 0.0;
  var sumY = 0.0;
  var sumXY = 0.0;
  var sumXX = 0.0;
  for (final p in points) {
    sumX += p.x;
    sumY += p.y;
    sumXY += p.x * p.y;
    sumXX += p.x * p.x;
  }
  final denominator = n * sumXX - sumX * sumX;
  // All x distinct ⇒ denominator > 0, but guard anyway.
  final slopePerDay =
      denominator == 0 ? 0.0 : (n * sumXY - sumX * sumY) / denominator;
  final slopePerWeek = slopePerDay * 7;

  // |slope| ≤ deadband is "maintained" — the boundaries themselves are flat.
  final direction = slopePerWeek < -weightTrendDeadbandKgPerWeek
      ? WeightTrendDirection.falling
      : slopePerWeek > weightTrendDeadbandKgPerWeek
          ? WeightTrendDirection.rising
          : WeightTrendDirection.flat;

  return WeightTrend(
    slopeKgPerWeek: slopePerWeek,
    direction: direction,
    loggedDays: n,
    hasEnoughData: true,
  );
}
