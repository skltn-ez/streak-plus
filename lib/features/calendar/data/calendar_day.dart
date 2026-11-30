// plus: phase-calendar — pure day-filter for cached device events, kept
// out of the controller so it is unit-testable without Hive or plugins.
import 'package:device_calendar_plus/device_calendar_plus.dart';

/// Events overlapping local [day]'s midnight-to-midnight window.
///
/// Timed events overlap the half-open range [day start, next day start).
/// All-day events match when their `startDate` falls on [day]'s local
/// date — the plugin keeps all-day dates floating, so no UTC shifting.
/// (A multi-day all-day event therefore only lists on its start date;
/// acceptable for v1 — Google expands those rarely used spans.)
List<Event> eventsForDay(List<Event> events, DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  final end = DateTime(day.year, day.month, day.day + 1);
  return [
    for (final e in events)
      if (e.isAllDay
          ? e.startDate.year == start.year &&
              e.startDate.month == start.month &&
              e.startDate.day == start.day
          : e.startDate.isBefore(end) && e.endDate.isAfter(start))
        e,
  ];
}
