import 'package:streak/features/fuel/data/fuel_dates.dart';

/// Water bounds (phase-2 spec): 1–5000 ml per entry; a day may hold
/// several entries.
const minWaterMl = 1;
const maxWaterMl = 5000;

/// Validates a water amount in millilitres (integer, 1–[maxWaterMl]).
/// Non-integer values are rejected rather than truncated.
int requireWaterAmountMl(Object? value) {
  final n = value as num?;
  final ml = n?.toInt();
  if (n == null || ml == null || n != ml || ml < minWaterMl || ml > maxWaterMl) {
    throw const FormatException('water amount out of bounds');
  }
  return ml;
}

/// One water log entry in the `plus_water` box (Streak+ phase 2).
///
/// JSON: `{id, localDate, amountMl, createdAt, updatedAt}` with
/// `localDate` 'YYYY-MM-DD' stored at logging time and timestamps epoch
/// milliseconds.
class WaterEntry {
  const WaterEntry({
    required this.id,
    required this.localDate,
    required this.amountMl,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;

  /// 'YYYY-MM-DD' in the user's time zone at the moment of logging.
  final String localDate;

  /// Millilitres, 1–[maxWaterMl].
  final int amountMl;

  /// Epoch milliseconds.
  final int createdAt;
  final int updatedAt;

  WaterEntry copyWith({int? amountMl, int? updatedAt}) => WaterEntry(
        id: id,
        localDate: localDate,
        amountMl: amountMl ?? this.amountMl,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'localDate': localDate,
        'amountMl': amountMl,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory WaterEntry.fromMap(Map<String, dynamic> map) {
    final localDate = map['localDate'] as String;
    requireFuelDayKey(localDate); // throws on malformed day keys
    return WaterEntry(
      id: map['id'] as String,
      localDate: localDate,
      amountMl: requireWaterAmountMl(map['amountMl']),
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
