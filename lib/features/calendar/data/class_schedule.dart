// plus: phase-calendar — a weekly class in the user's timetable. One
// ClassSchedule maps to ONE recurring event (FREQ=WEEKLY with UNTIL at
// semester end) written into the chosen "Uni" device calendar.
//
// Pure Dart + pure helpers — no plugin calls, no Flutter imports — so the
// RRULE mapping, occurrence math and all-day boundaries are unit-testable.
import 'package:device_calendar_plus/device_calendar_plus.dart';

/// A weekly class. [weekdays] uses `DateTime.weekday` numbering
/// (1 = Monday … 7 = Sunday). [startMinute]/[endMinute] are minutes since
/// local midnight in the device zone; overnight classes are not supported
/// in v1 (end must be after start — validated by the editor and here).
class ClassSchedule {
  const ClassSchedule({
    required this.id,
    required this.name,
    required this.weekdays,
    required this.startMinute,
    required this.endMinute,
    this.room,
    this.teacher,
    required this.semesterStart,
    required this.semesterEnd,
    this.eventId,
    this.calendarId,
    this.eventMissing = false,
  });

  final String id;
  final String name;

  /// Sorted `DateTime.weekday` values (1..7), duplicates removed.
  final List<int> weekdays;
  final int startMinute;
  final int endMinute;
  final String? room;
  final String? teacher;

  /// Local midnights bounding the semester (inclusive both ends).
  final DateTime semesterStart;
  final DateTime semesterEnd;

  /// Device-calendar event id of the recurring series (null until created).
  final String? eventId;

  /// Calendar the event was written to (snapshot of the Uni calendar).
  final String? calendarId;

  /// True when the mapped event no longer exists in the calendar provider
  /// (deleted in Google Calendar) — the UI offers "Recreate event".
  final bool eventMissing;

  bool get hasEvent => eventId != null && !eventMissing;

  ClassSchedule copyWith({
    String? name,
    List<int>? weekdays,
    int? startMinute,
    int? endMinute,
    String? room,
    String? teacher,
    DateTime? semesterStart,
    DateTime? semesterEnd,
    String? eventId,
    String? calendarId,
    bool? eventMissing,
  }) =>
      ClassSchedule(
        id: id,
        name: name ?? this.name,
        weekdays: weekdays ?? this.weekdays,
        startMinute: startMinute ?? this.startMinute,
        endMinute: endMinute ?? this.endMinute,
        room: room ?? this.room,
        teacher: teacher ?? this.teacher,
        semesterStart: semesterStart ?? this.semesterStart,
        semesterEnd: semesterEnd ?? this.semesterEnd,
        eventId: eventId ?? this.eventId,
        calendarId: calendarId ?? this.calendarId,
        eventMissing: eventMissing ?? this.eventMissing,
      );

  // ------------------------------------------------------------------
  // Validation
  // ------------------------------------------------------------------

  /// True when the record can produce a valid event: non-empty name, at
  /// least one weekday, sane minutes, end after start, end ≥ start.
  bool get isValid =>
      name.trim().isNotEmpty &&
      weekdays.isNotEmpty &&
      startMinute >= 0 &&
      endMinute > startMinute &&
      endMinute <= 24 * 60 &&
      !semesterEnd.isBefore(semesterStart);

  // ------------------------------------------------------------------
  // Pure date/time helpers (device zone, local DateTimes)
  // ------------------------------------------------------------------

  /// `DateTime.weekday` → plugin [DayOfWeek].
  static DayOfWeek dayOfWeek(int weekday) => switch (weekday) {
        1 => DayOfWeek.monday,
        2 => DayOfWeek.tuesday,
        3 => DayOfWeek.wednesday,
        4 => DayOfWeek.thursday,
        5 => DayOfWeek.friday,
        6 => DayOfWeek.saturday,
        _ => DayOfWeek.sunday,
      };

  List<DayOfWeek> get rruleDays =>
      [for (final d in weekdays) dayOfWeek(d)];

  /// First class occurrence on/after [semesterStart] — used as the event's
  /// `startDate` anchor. Walks at most 7 days; an empty [weekdays] list
  /// (invalid record) falls back to semesterStart itself.
  DateTime get firstOccurrence {
    var day = semesterStart;
    for (var i = 0; i < 7 && weekdays.isNotEmpty; i++) {
      if (weekdays.contains(day.weekday)) break;
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return DateTime(
      day.year,
      day.month,
      day.day,
      startMinute ~/ 60,
      startMinute % 60,
    );
  }

  /// First instant AFTER [semesterEnd]'s local day. Passed to `UntilEnd` so
  /// every occurrence on the semester's last day is included and nothing on
  /// the next day is — the plugin emits UNTIL in UTC, and Kathmandu has no
  /// DST, so this is exact.
  DateTime get untilInstant => DateTime(
        semesterEnd.year,
        semesterEnd.month,
        semesterEnd.day + 1,
      );

  /// The weekly RRULE for this class: every listed weekday, interval 1,
  /// UNTIL just after the semester end.
  RecurrenceRule get recurrenceRule => WeeklyRecurrence(
        daysOfWeek: rruleDays,
        end: UntilEnd(untilInstant),
      );

  /// Whether the class has an occurrence on local [day] (date match only —
  /// used for "does this class meet today" checks, not event expansion).
  bool occursOn(DateTime day) =>
      !day.isBefore(semesterStart) &&
      !day.isAfter(semesterEnd) &&
      weekdays.contains(day.weekday);

  /// Event fields the timetable writes to the Uni calendar.
  String get eventTitle => name.trim();

  /// Room doubles as the event location; empty → null.
  String? get eventLocation =>
      room == null || room!.trim().isEmpty ? null : room!.trim();

  /// Notes carry the teacher (when set) so Google Calendar shows it.
  String? get eventDescription {
    final t = teacher?.trim();
    if (t == null || t.isEmpty) return null;
    return 'Teacher: $t';
  }

  /// First occurrence's end instant (same day, endMinute).
  DateTime get firstOccurrenceEnd {
    final start = firstOccurrence;
    return DateTime(
      start.year,
      start.month,
      start.day,
      endMinute ~/ 60,
      endMinute % 60,
    );
  }

  // ------------------------------------------------------------------
  // Hive map (untyped Map storage, like the other plus boxes)
  // ------------------------------------------------------------------

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'weekdays': weekdays,
        'startMinute': startMinute,
        'endMinute': endMinute,
        'room': room,
        'teacher': teacher,
        'semesterStart': _isoDate(semesterStart),
        'semesterEnd': _isoDate(semesterEnd),
        'eventId': eventId,
        'calendarId': calendarId,
        'eventMissing': eventMissing,
      };

  static ClassSchedule? tryParse(Object? raw) {
    if (raw is! Map) return null;
    try {
      final start = _parseIso(raw['semesterStart']);
      final end = _parseIso(raw['semesterEnd']);
      if (start == null || end == null) return null;
      final weekdays = [
        for (final d in (raw['weekdays'] as List?) ?? const [])
          if (d is int && d >= 1 && d <= 7) d,
      ];
      return ClassSchedule(
        id: '${raw['id']}',
        name: '${raw['name'] ?? ''}',
        weekdays: weekdays,
        startMinute: (raw['startMinute'] as num?)?.toInt() ?? -1,
        endMinute: (raw['endMinute'] as num?)?.toInt() ?? -1,
        room: raw['room'] as String?,
        teacher: raw['teacher'] as String?,
        semesterStart: start,
        semesterEnd: end,
        eventId: raw['eventId'] as String?,
        calendarId: raw['calendarId'] as String?,
        eventMissing: raw['eventMissing'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  /// ISO `yyyy-MM-dd` for a local-midnight DateTime.
  static String isoDate(DateTime day) => _isoDate(day);

  /// Parses `yyyy-MM-dd` into a local-midnight DateTime; null on garbage.
  static DateTime? parseIsoDate(String? value) => _parseIso(value);

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseIso(Object? value) {
    if (value is! String) return null;
    final parts = value.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }
}
