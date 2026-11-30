import 'package:streak/features/fuel/data/fuel_dates.dart';

/// A "day marked complete" row in the `plus_food_log_days` box, keyed by
/// `localDate` ('YYYY-MM-DD').
///
/// Presence of the row means the user marked that day fully logged;
/// **only marked days count toward nutrition averages** — unmarked days
/// are skipped, never treated as zero (AGENTS data rule). Unmarking
/// deletes the row through `LocalStore`'s `_removed` stamp so folder
/// sync propagates the removal.
///
/// JSON: `{localDate, markedAt}` with `markedAt` epoch milliseconds.
class FoodLogDay {
  const FoodLogDay({required this.localDate, required this.markedAt});

  /// 'YYYY-MM-DD' — also the Hive key.
  final String localDate;

  /// Epoch milliseconds of when the day was marked complete.
  final int markedAt;

  Map<String, dynamic> toMap() => {
        'localDate': localDate,
        'markedAt': markedAt,
      };

  factory FoodLogDay.fromMap(Map<String, dynamic> map) {
    final localDate = map['localDate'] as String;
    requireFuelDayKey(localDate); // throws on malformed day keys
    return FoodLogDay(
      localDate: localDate,
      markedAt: (map['markedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
