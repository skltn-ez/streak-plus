// plus: phase-calendar — discovers "classes" in the chosen timetable
// calendar so the timetable shows events that already exist on the phone
// (e.g. a college-managed "Herald" calendar), not only classes Streak+
// created itself.
//
// Pure Dart over the plugin's Event model — no Flutter, no I/O — so the
// grouping rules are unit-testable with FakeCalendarRepository seeds.
//
// Grouping rules (phase spec):
//  * recurring series (expanded occurrences share `eventId`) group by
//    eventId; weekdays come from the RRULE when it is WEEKLY/DAILY, else
//    from the weekdays actually seen in the window;
//  * non-recurring repeats group by same title + weekday + start/end
//    time, then merge across weekdays when title + time + location match
//    (one class meeting Mon and Wed is one entry);
//  * all-day events and cancelled events are not classes;
//  * entries matching a managed ClassSchedule.eventId are marked managed
//    (fully editable); the rest are foreign — shown, hideable, never
//    modified by Streak+.
import 'package:device_calendar_plus/device_calendar_plus.dart';

import 'class_schedule.dart';

/// One row on the timetable: either a Streak+-managed class or a
/// calendar-discovered class.
class TimetableEntry {
  const TimetableEntry({
    required this.key,
    required this.title,
    required this.weekdays,
    required this.startMinute,
    required this.endMinute,
    this.location,
    this.description,
    this.eventId,
    this.representative,
    this.managed,
    this.readOnly = false,
    this.hidden = false,
  });

  /// Stable identity for the hide/unhide feature: `evt:<eventId>` for
  /// recurring series, `rep:<fingerprint>` for discovered repeats.
  final String key;
  final String title;

  /// Sorted `DateTime.weekday` values (1 = Monday … 7 = Sunday).
  final List<int> weekdays;

  /// Minutes since local midnight; [endMinute] may exceed 1440 for
  /// overnight events.
  final int startMinute;
  final int endMinute;
  final String? location;
  final String? description;

  /// Series/event id in the calendar provider (null for merged repeats
  /// that have no single series).
  final String? eventId;

  /// An occurrence used for "Open in Calendar" and display fallbacks.
  final Event? representative;

  /// The Streak+ class this entry maps to — non-null means fully
  /// editable through the class editor.
  final ClassSchedule? managed;

  /// The timetable calendar is read-only (subscribed/shared).
  final bool readOnly;

  /// User hid this foreign entry from the timetable.
  final bool hidden;

  bool get isManaged => managed != null;

  TimetableEntry copyWith({bool? hidden}) => TimetableEntry(
        key: key,
        title: title,
        weekdays: weekdays,
        startMinute: startMinute,
        endMinute: endMinute,
        location: location,
        description: description,
        eventId: eventId,
        representative: representative,
        managed: managed,
        readOnly: readOnly,
        hidden: hidden ?? this.hidden,
      );
}

/// The window the timetable scans: from [today] forward ~5 months
/// ("current semester"), extended to cover managed classes' semester end
/// when it is later.
({DateTime start, DateTime end}) timetableWindow({
  required DateTime today,
  required List<ClassSchedule> managed,
}) {
  final start = DateTime(today.year, today.month, today.day);
  var end = start.add(const Duration(days: 150));
  for (final cls in managed) {
    final clsEnd = DateTime(
      cls.semesterEnd.year,
      cls.semesterEnd.month,
      cls.semesterEnd.day + 1,
    );
    if (clsEnd.isAfter(end)) end = clsEnd;
  }
  return (start: start, end: end);
}

int _minuteOf(DateTime local) => local.hour * 60 + local.minute;

/// End minute since the representative's start day — overnight events
/// (end on a later day) roll past 1440.
int _endMinuteOf(Event event) {
  final start = event.startDate;
  final end = event.endDate;
  var minute = _minuteOf(end);
  final days = DateTime(end.year, end.month, end.day)
      .difference(DateTime(start.year, start.month, start.day))
      .inDays;
  if (days > 0) minute += days * 24 * 60;
  return minute;
}

int _dayOfWeekToIndex(DayOfWeek day) => switch (day) {
      DayOfWeek.monday => 1,
      DayOfWeek.tuesday => 2,
      DayOfWeek.wednesday => 3,
      DayOfWeek.thursday => 4,
      DayOfWeek.friday => 5,
      DayOfWeek.saturday => 6,
      DayOfWeek.sunday => 7,
    };

/// Weekdays a recurring group meets, best source first: WEEKLY BYDAY →
/// DAILY → weekdays actually observed in the window.
List<int> _recurringWeekdays(List<Event> group) {
  final rule = group.first.recurrenceRule;
  if (rule is WeeklyRecurrence) {
    final days = rule.daysOfWeek;
    if (days != null && days.isNotEmpty) {
      return [
        for (final d in days.map(_dayOfWeekToIndex)) d,
      ]..sort();
    }
    return [group.first.startDate.weekday];
  }
  if (rule is DailyRecurrence) return const [1, 2, 3, 4, 5, 6, 7];
  return [
    for (final d in {for (final e in group) e.startDate.weekday}) d,
  ]..sort();
}

/// Unit-separator for grouping keys — cannot appear in titles.
final _keySep = String.fromCharCode(0x1f);

String _norm(String? value) => value?.trim().toLowerCase() ?? '';

/// Discovers timetable entries from [events] (already filtered to the
/// timetable calendar + window by the caller). [managed] are the stored
/// ClassSchedules; [hiddenKeys] the persisted hide set; [readOnly] the
/// calendar's writability.
///
/// Entries come back sorted by first weekday, then start time, then
/// title — the order the timetable renders.
List<TimetableEntry> discoverTimetableClasses({
  required List<Event> events,
  required List<ClassSchedule> managed,
  required Set<String> hiddenKeys,
  required bool readOnly,
}) {
  // Partition occurrences by series id; cancelled/all-day/untitled events
  // are not classes.
  final byEvent = <String, List<Event>>{};
  for (final event in events) {
    if (event.isAllDay ||
        event.status == EventStatus.canceled ||
        event.title.trim().isEmpty) {
      continue;
    }
    byEvent.putIfAbsent(event.eventId, () => []).add(event);
  }
  for (final group in byEvent.values) {
    group.sort((a, b) => a.startDate.compareTo(b.startDate));
  }

  final managedByEventId = <String, ClassSchedule>{
    for (final cls in managed)
      if (cls.eventId != null) cls.eventId!: cls,
  };

  final recurring = <TimetableEntry>[];
  // Non-recurring repeat groups: spec key title+weekday+start/end.
  final singles = <String, List<Event>>{};
  for (final group in byEvent.values) {
    final rep = group.first;
    final isRecurring =
        group.length > 1 || rep.isRecurring || rep.recurrenceRule != null;
    if (isRecurring) {
      recurring.add(_entryForSeries(group, managedByEventId, readOnly,
          hiddenKeys));
    } else {
      final key = [
        _norm(rep.title),
        rep.startDate.weekday,
        _minuteOf(rep.startDate),
        _endMinuteOf(rep),
      ].join(_keySep);
      singles.putIfAbsent(key, () => []).add(rep);
    }
  }

  // Merge repeat groups that share title + time + location across
  // weekdays into one multi-weekday entry.
  final merged = <String, _RepeatBucket>{};
  for (final group in singles.values) {
    final rep = group.first;
    final mergeKey = [
      _norm(rep.title),
      _minuteOf(rep.startDate),
      _endMinuteOf(rep),
      _norm(rep.location),
    ].join(_keySep);
    final bucket = merged.putIfAbsent(
      mergeKey,
      () => _RepeatBucket(rep: rep, weekdays: {}),
    );
    bucket.weekdays.add(rep.startDate.weekday);
    bucket.events.addAll(group);
  }
  for (final bucket in merged.values) {
    recurring.add(_entryForRepeats(bucket, readOnly, hiddenKeys));
  }

  recurring.sort((a, b) {
    final byDay = a.weekdays.first.compareTo(b.weekdays.first);
    if (byDay != 0) return byDay;
    final byTime = a.startMinute.compareTo(b.startMinute);
    if (byTime != 0) return byTime;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return recurring;
}

TimetableEntry _entryForSeries(
  List<Event> group,
  Map<String, ClassSchedule> managedByEventId,
  bool readOnly,
  Set<String> hiddenKeys,
) {
  final rep = group.first;
  final weekdays = _recurringWeekdays(group);
  final managed = managedByEventId[rep.eventId];
  final key = 'evt:${rep.eventId}';
  return TimetableEntry(
    key: key,
    title: rep.title.trim(),
    weekdays: weekdays,
    startMinute: _minuteOf(rep.startDate),
    endMinute: _endMinuteOf(rep),
    location: rep.location,
    description: rep.description,
    eventId: rep.eventId,
    representative: rep,
    managed: managed,
    readOnly: readOnly,
    // Managed entries are never hidden — they are deleted, not hidden.
    hidden: managed == null && hiddenKeys.contains(key),
  );
}

class _RepeatBucket {
  _RepeatBucket({required this.rep, required this.weekdays});

  final Event rep;
  final Set<int> weekdays;
  final List<Event> events = [];
}

TimetableEntry _entryForRepeats(
  _RepeatBucket bucket,
  bool readOnly,
  Set<String> hiddenKeys,
) {
  final rep = bucket.rep;
  final weekdays = bucket.weekdays.toList()..sort();
  final location = rep.location?.trim();
  final key = 'rep:${rep.title.trim()}|'
      '${_minuteOf(rep.startDate)}|${_endMinuteOf(rep)}|'
      '${location ?? ''}|${weekdays.join(',')}';
  return TimetableEntry(
    key: key,
    title: rep.title.trim(),
    weekdays: weekdays,
    startMinute: _minuteOf(rep.startDate),
    endMinute: _endMinuteOf(rep),
    location: rep.location,
    description: rep.description,
    representative: bucket.events.reduce(
      (a, b) => a.startDate.isBefore(b.startDate) ? a : b,
    ),
    readOnly: readOnly,
    hidden: hiddenKeys.contains(key),
  );
}
