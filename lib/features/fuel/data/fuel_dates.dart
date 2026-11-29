/// Day-key helpers for Streak+ fuel records.
///
/// Upstream's `dayKey` extension is 'DD-MM-YYYY'; the phase-1 spec fixes
/// fuel `localDate`/`effectiveFrom`/`birthDate` as 'YYYY-MM-DD' instead
/// (it sorts lexicographically, which the target resolution relies on).
/// These helpers own that format — do not mix them with `dayKey`.
library;

final _dayKeyPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// 'YYYY-MM-DD' for [day] in its own (local) calendar.
String fuelDayKey(DateTime day) {
  final y = day.year.toString().padLeft(4, '0');
  final m = day.month.toString().padLeft(2, '0');
  final d = day.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// True for a well-formed 'YYYY-MM-DD' that is also a real calendar date.
bool isFuelDayKey(String value) {
  if (!_dayKeyPattern.hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null && fuelDayKey(parsed) == value;
}

/// Parses a 'YYYY-MM-DD' key into a local midnight [DateTime].
/// Throws [FormatException] on malformed input.
DateTime fuelDayDate(String key) {
  if (!isFuelDayKey(key)) throw FormatException('bad day key: $key');
  return DateTime(
    int.parse(key.substring(0, 4)),
    int.parse(key.substring(5, 7)),
    int.parse(key.substring(8, 10)),
  );
}

/// Throws [FormatException] unless [key] is a valid 'YYYY-MM-DD' — used by
/// model `fromMap`s so unreadable records are skipped by the store readers.
void requireFuelDayKey(String key) => fuelDayDate(key);
