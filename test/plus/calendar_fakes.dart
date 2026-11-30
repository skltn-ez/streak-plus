// plus: phase-calendar — in-memory CalendarRepository for tests. No plugin,
// no platform channel: calendars/events are plain lists the test seeds.
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:streak/features/calendar/data/calendar_repository.dart';

/// Records one repository call for assertions.
class CalendarCall {
  const CalendarCall(this.method, [this.args = const {}]);

  final String method;
  final Map<String, Object?> args;

  @override
  String toString() => 'CalendarCall($method, $args)';
}

class FakeCalendarRepository implements CalendarRepository {
  FakeCalendarRepository({
    List<Calendar>? calendars,
    List<Event>? events,
    this.permission = CalendarPermissionStatus.granted,
  })  : calendars = calendars ?? [],
        events = events ?? [];

  List<Calendar> calendars;
  List<Event> events;
  CalendarPermissionStatus permission;
  final List<CalendarCall> calls = [];

  /// When set, every call throws this instead of running.
  CalendarException? throwOnCall;

  int _seq = 0;
  String _nextId(String prefix) => '$prefix-${++_seq}';

  void _maybeThrow() {
    final e = throwOnCall;
    if (e != null) throw e;
  }

  /// Convenience: build an Event for seeding.
  static Event event({
    required String eventId,
    String? instanceId,
    required String calendarId,
    required String title,
    required DateTime startDate,
    required DateTime endDate,
    bool isAllDay = false,
    String? description,
    String? location,
    bool isRecurring = false,
    RecurrenceRule? recurrenceRule,
  }) =>
      Event(
        eventId: eventId,
        instanceId: instanceId ?? eventId,
        calendarId: calendarId,
        title: title,
        description: description,
        location: location,
        startDate: startDate,
        endDate: endDate,
        isAllDay: isAllDay,
        availability: EventAvailability.busy,
        status: EventStatus.confirmed,
        isRecurring: isRecurring,
        recurrenceRule: recurrenceRule,
      );

  @override
  Future<CalendarPermissionStatus> permissionStatus() async {
    _maybeThrow();
    return permission;
  }

  @override
  Future<CalendarPermissionStatus> requestPermission() async {
    calls.add(const CalendarCall('requestPermission'));
    _maybeThrow();
    return permission;
  }

  @override
  Future<void> openAppSettings() async {
    calls.add(const CalendarCall('openAppSettings'));
  }

  @override
  Future<List<Calendar>> listCalendars() async {
    calls.add(const CalendarCall('listCalendars'));
    _maybeThrow();
    return List.of(calendars);
  }

  @override
  Future<List<Event>> listEvents(
    DateTime start,
    DateTime end, {
    List<String>? calendarIds,
  }) async {
    calls.add(CalendarCall('listEvents', {
      'start': start,
      'end': end,
      'calendarIds': calendarIds,
    }));
    _maybeThrow();
    return [
      for (final e in events)
        if ((calendarIds == null || calendarIds.contains(e.calendarId)) &&
            e.startDate.isBefore(end) &&
            e.endDate.isAfter(start))
          e,
    ];
  }

  @override
  Future<Event?> getEvent(String id) async {
    calls.add(CalendarCall('getEvent', {'id': id}));
    _maybeThrow();
    for (final e in events) {
      if (e.eventId == id || e.instanceId == id) return e;
    }
    return null;
  }

  @override
  Future<String> createEvent({
    required String calendarId,
    required String title,
    required DateTime startDate,
    required DateTime endDate,
    bool isAllDay = false,
    String? description,
    String? location,
    RecurrenceRule? recurrenceRule,
  }) async {
    calls.add(CalendarCall('createEvent', {
      'calendarId': calendarId,
      'title': title,
      'startDate': startDate,
      'endDate': endDate,
      'isAllDay': isAllDay,
      'description': description,
      'location': location,
      'recurrenceRule': recurrenceRule,
    }));
    _maybeThrow();
    final id = _nextId('evt');
    events.add(event(
      eventId: id,
      calendarId: calendarId,
      title: title,
      startDate: startDate,
      endDate: endDate,
      isAllDay: isAllDay,
      description: description,
      location: location,
      isRecurring: recurrenceRule != null,
      recurrenceRule: recurrenceRule,
    ));
    return id;
  }

  @override
  Future<void> updateEvent({
    required String instanceId,
    String? title,
    DateTime? startDate,
    DateTime? endDate,
    Patch<String>? description,
    Patch<String>? location,
    bool? isAllDay,
  }) async {
    calls.add(CalendarCall('updateEvent', {'instanceId': instanceId}));
    _maybeThrow();
    final i = events.indexWhere((e) => e.instanceId == instanceId);
    if (i < 0) throw const CalendarException(CalendarFailureKind.notFound);
    final old = events[i];
    events[i] = Event(
      eventId: old.eventId,
      instanceId: old.instanceId,
      calendarId: old.calendarId,
      title: title ?? old.title,
      description: description is PatchSet<String>
          ? description.value
          : description is PatchClear<String>
              ? null
              : old.description,
      location: location is PatchSet<String>
          ? location.value
          : location is PatchClear<String>
              ? null
              : old.location,
      startDate: startDate ?? old.startDate,
      endDate: endDate ?? old.endDate,
      isAllDay: isAllDay ?? old.isAllDay,
      availability: old.availability,
      status: old.status,
      isRecurring: old.isRecurring,
      recurrenceRule: old.recurrenceRule,
    );
  }

  @override
  Future<void> deleteEvent(String instanceId) async {
    calls.add(CalendarCall('deleteEvent', {'instanceId': instanceId}));
    _maybeThrow();
    events.removeWhere(
        (e) => e.instanceId == instanceId || e.eventId == instanceId);
  }

  @override
  Future<String> updateRecurring(
    String instanceId,
    EventSpan span, {
    String? title,
    DateTime? start,
    Duration? duration,
    Patch<String>? description,
    Patch<String>? location,
    Patch<RecurrenceRule>? recurrenceRule,
  }) async {
    calls.add(CalendarCall('updateRecurring', {
      'instanceId': instanceId,
      'span': span,
      'title': title,
      'start': start,
      'duration': duration,
      'recurrenceRule': recurrenceRule,
    }));
    _maybeThrow();
    return instanceId;
  }

  @override
  Future<void> deleteRecurring(String instanceId, EventSpan span) async {
    calls.add(CalendarCall('deleteRecurring', {
      'instanceId': instanceId,
      'span': span,
    }));
    _maybeThrow();
    events.removeWhere((e) => e.eventId == instanceId);
  }
}
