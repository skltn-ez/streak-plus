import 'package:streak/features/fuel/data/fuel_dates.dart';

/// One weigh-in in the `plus_weights` box (Streak+ phase 1).
///
/// Several entries may share the same [localDate]; trends always use the
/// daily representative weight (the day's mean), see `weight_stats.dart`.
/// Weight is always stored in kilograms; the profile's `weightUnit` only
/// changes what the UI shows and accepts.
///
/// JSON: `{id, localDate, weightKg, note, createdAt, updatedAt}` with
/// `localDate` 'YYYY-MM-DD', `createdAt`/`updatedAt` epoch milliseconds.
class WeightEntry {
  const WeightEntry({
    required this.id,
    required this.localDate,
    required this.weightKg,
    required this.createdAt,
    required this.updatedAt,
    this.note = '',
  });

  final String id;

  /// 'YYYY-MM-DD' in the user's time zone at the moment of logging.
  final String localDate;

  /// Kilograms.
  final double weightKg;

  final String note;

  /// Epoch milliseconds.
  final int createdAt;
  final int updatedAt;

  WeightEntry copyWith({
    String? localDate,
    double? weightKg,
    String? note,
    int? updatedAt,
  }) =>
      WeightEntry(
        id: id,
        localDate: localDate ?? this.localDate,
        weightKg: weightKg ?? this.weightKg,
        note: note ?? this.note,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'localDate': localDate,
        'weightKg': weightKg,
        'note': note,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory WeightEntry.fromMap(Map<String, dynamic> map) {
    final localDate = map['localDate'] as String;
    requireFuelDayKey(localDate); // throws on malformed day keys
    final weightKg = (map['weightKg'] as num?)?.toDouble();
    if (weightKg == null) throw FormatException('weightKg missing');
    return WeightEntry(
      id: map['id'] as String,
      localDate: localDate,
      weightKg: weightKg,
      note: (map['note'] ?? '') as String,
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
