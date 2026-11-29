import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';

/// Weight statistics over logged weigh-ins (FLIGHTDECK PLAN §2.3).
///
/// Pure functions — no Flutter imports.
///
/// Rules carried from AGENTS.md: unlogged days are *skipped*, never
/// treated as zero, so averages only reflect days the user actually
/// weighed in.

/// Mean weight per `localDate` ('YYYY-MM-DD') across all entries of that
/// day. Days without entries are absent from the map.
Map<String, double> dailyRepresentativeWeights(Iterable<WeightEntry> entries) {
  final sums = <String, double>{};
  final counts = <String, int>{};
  for (final entry in entries) {
    sums[entry.localDate] = (sums[entry.localDate] ?? 0) + entry.weightKg;
    counts[entry.localDate] = (counts[entry.localDate] ?? 0) + 1;
  }
  return {
    for (final entry in sums.entries) entry.key: entry.value / counts[entry.key]!,
  };
}

/// 'YYYY-MM-DD' keys of the trailing [days] calendar days ending at [today]
/// (inclusive), oldest → newest. Date math uses calendar days, not epochs,
/// so DST shifts can't drop or duplicate a day.
List<String> _windowDays(int days, DateTime today) {
  final base = DateTime(today.year, today.month, today.day);
  return [
    for (var offset = days - 1; offset >= 0; offset--)
      fuelDayKey(DateTime(base.year, base.month, base.day - offset)),
  ];
}

/// Mean of the daily representative weights over the trailing [days]-day
/// window ending today, counting only days that have data. Returns null
/// when no day in the window was logged — never zero for missing days.
double? averageForLastDays(
  Map<String, double> dailyReps,
  int days, {
  DateTime? today,
}) {
  final window = _windowDays(days, today ?? DateTime.now());
  var sum = 0.0;
  var count = 0;
  for (final day in window) {
    final kg = dailyReps[day];
    if (kg == null) continue;
    sum += kg;
    count++;
  }
  return count == 0 ? null : sum / count;
}

/// `(day, kg)` spots for the last [days] days, ascending by day, including
/// only days that have a representative weight. fl_chart gets no zero-filled
/// gaps; the UI may connect the spots with a line.
List<({String day, double kg})> chartSeries(
  Map<String, double> dailyReps, {
  int days = 90,
  DateTime? today,
}) {
  return [
    for (final day in _windowDays(days, today ?? DateTime.now()))
      if (dailyReps[day] case final kg?) (day: day, kg: kg),
  ];
}

// kg ↔ lb (1 kg = 2.20462 lb); weights are stored in kg, lb is display only.
const _poundsPerKilo = 2.20462;

double kgToLb(double kg) => kg * _poundsPerKilo;

double lbToKg(double lb) => lb / _poundsPerKilo;

/// Rounds to one decimal for display (spec: 0.1 precision in lb).
double roundForDisplay(double value) => (value * 10).round() / 10;
