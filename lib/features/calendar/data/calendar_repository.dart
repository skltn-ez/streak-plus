// plus: phase-calendar — repository contract between the calendar UI and
// the device calendar provider (device_calendar_plus 0.8.1). Everything the
// feature needs goes through this interface so tests run against
// FakeCalendarRepository with no real device calendar.
//
// The plugin's own types (Calendar, Event, RecurrenceRule, Patch, …) are
// part of the contract — they are pure Dart models, safe in tests.
import 'package:device_calendar_plus/device_calendar_plus.dart';

/// Runtime failure categories the UI maps to plus_cal_* strings. Carries no
/// plugin internals — never event titles or keys.
enum CalendarFailureKind {
  /// Permission missing or permanently denied.
  permissionDenied,

  /// The event/calendar id no longer exists (e.g. deleted in Google
  /// Calendar) — the UI offers recreate, not a crash.
  notFound,

  /// The target calendar is read-only.
  readOnly,

  /// Bad arguments reached the provider (programmer error surface).
  invalidArguments,

  /// Anything else from the plugin or the platform channel.
  unknown,
}

class CalendarException implements Exception {
  const CalendarException(this.kind, {this.cause});

  final CalendarFailureKind kind;
  final Object? cause;

  @override
  String toString() => 'CalendarException(${kind.name})';
}

abstract class CalendarRepository {
  /// Current permission tier without prompting.
  Future<CalendarPermissionStatus> permissionStatus();

  /// Shows the system permission dialog; returns the resulting status.
  Future<CalendarPermissionStatus> requestPermission();

  /// Opens system app settings (used by the re-grant button).
  Future<void> openAppSettings();

  /// All calendars visible to the app (readable ones included).
  Future<List<Calendar>> listCalendars();

  /// Events overlapping the half-open range [start, end). Recurring series
  /// come back expanded — one Event per occurrence sharing `eventId` with
  /// distinct `instanceId`s.
  Future<List<Event>> listEvents(
    DateTime start,
    DateTime end, {
    List<String>? calendarIds,
  });

  /// One event/occurrence by id, or null when it no longer exists.
  Future<Event?> getEvent(String id);

  Future<String> createEvent({
    required String calendarId,
    required String title,
    required DateTime startDate,
    required DateTime endDate,
    bool isAllDay = false,
    String? description,
    String? location,
    RecurrenceRule? recurrenceRule,
  });

  /// Edits ONE event or ONE occurrence (pass the occurrence's instanceId).
  /// `Patch.clear()` on description/location removes the field.
  Future<void> updateEvent({
    required String instanceId,
    String? title,
    DateTime? startDate,
    DateTime? endDate,
    Patch<String>? description,
    Patch<String>? location,
    bool? isAllDay,
  });

  /// Deletes one event or one occurrence (instanceId).
  Future<void> deleteEvent(String instanceId);

  /// Edits a whole recurring series ([EventSpan.allEvents]) — used for
  /// class timetable updates. Returns the series id.
  Future<String> updateRecurring(
    String instanceId,
    EventSpan span, {
    String? title,
    DateTime? start,
    Duration? duration,
    Patch<String>? description,
    Patch<String>? location,
    Patch<RecurrenceRule>? recurrenceRule,
  });

  /// Deletes a whole recurring series ([EventSpan.allEvents]).
  Future<void> deleteRecurring(String instanceId, EventSpan span);
}
