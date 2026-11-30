// plus: phase-calendar — thin adapter over device_calendar_plus's
// DeviceCalendar.instance. Every plugin call goes through [_guard] so
// DeviceCalendarException maps onto the small CalendarFailureKind set
// the UI understands; ArgumentError/StateError are programmer bugs and
// pass through unwrapped.
import 'package:device_calendar_plus/device_calendar_plus.dart';

import 'calendar_repository.dart';

class DeviceCalendarRepository implements CalendarRepository {
  DeviceCalendarRepository([DeviceCalendar? calendar])
      : _calendar = calendar ?? DeviceCalendar.instance;

  final DeviceCalendar _calendar;

  static CalendarFailureKind _kindOf(DeviceCalendarError code) =>
      switch (code) {
        DeviceCalendarError.permissionDenied =>
          CalendarFailureKind.permissionDenied,
        DeviceCalendarError.notFound => CalendarFailureKind.notFound,
        DeviceCalendarError.readOnly => CalendarFailureKind.readOnly,
        DeviceCalendarError.invalidArguments =>
          CalendarFailureKind.invalidArguments,
        _ => CalendarFailureKind.unknown,
      };

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DeviceCalendarException catch (e) {
      throw CalendarException(_kindOf(e.errorCode), cause: e);
    } on ArgumentError {
      rethrow;
    } on StateError {
      rethrow;
    } catch (e) {
      throw CalendarException(CalendarFailureKind.unknown, cause: e);
    }
  }

  @override
  Future<CalendarPermissionStatus> permissionStatus() =>
      _guard(_calendar.hasPermissions);

  @override
  Future<CalendarPermissionStatus> requestPermission() =>
      _guard(_calendar.requestPermissions);

  @override
  Future<void> openAppSettings() => _guard(_calendar.openAppSettings);

  @override
  Future<List<Calendar>> listCalendars() => _guard(_calendar.listCalendars);

  @override
  Future<List<Event>> listEvents(
    DateTime start,
    DateTime end, {
    List<String>? calendarIds,
  }) =>
      _guard(() => _calendar.listEvents(start, end, calendarIds: calendarIds));

  @override
  Future<Event?> getEvent(String id) => _guard(() => _calendar.getEvent(id));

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
  }) =>
      _guard(() => _calendar.createEvent(
            calendarId: calendarId,
            title: title,
            startDate: startDate,
            endDate: endDate,
            isAllDay: isAllDay,
            description: description,
            location: location,
            recurrenceRule: recurrenceRule,
          ));

  @override
  Future<void> updateEvent({
    required String instanceId,
    String? title,
    DateTime? startDate,
    DateTime? endDate,
    Patch<String>? description,
    Patch<String>? location,
    bool? isAllDay,
  }) =>
      _guard(() => _calendar.updateEvent(
            eventId: instanceId,
            title: title,
            startDate: startDate,
            endDate: endDate,
            description: description,
            location: location,
            isAllDay: isAllDay,
          ));

  @override
  Future<void> deleteEvent(String instanceId) =>
      _guard(() => _calendar.deleteEvent(eventId: instanceId));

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
  }) =>
      _guard(() => _calendar.updateRecurring(
            instanceId,
            span,
            title: title,
            start: start,
            duration: duration,
            description: description,
            location: location,
            recurrenceRule: recurrenceRule,
          ));

  @override
  Future<void> deleteRecurring(String instanceId, EventSpan span) =>
      _guard(() => _calendar.deleteRecurring(instanceId, span));
}
