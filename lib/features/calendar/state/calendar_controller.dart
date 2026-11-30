// plus: phase-calendar — owns the device-calendar feature state: the
// on/off flag, permission tier, device calendars + selection, the Uni
// calendar, cached events for the visible range and the class timetable.
//
// Selection semantics (documented choice): an EMPTY selectedCalendarIds
// means "show everything" — listEvents is then called with no filter and
// the settings multi-select renders every calendar checked. The user
// narrows by unchecking; there is no "show none" state.
//
// Persistence lives in LocalStore boxes plus_calendar_settings (one map)
// and plus_class_schedules (per class id); both ride backup + folder sync.
import 'dart:async';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/calendar/data/calendar_day.dart';
import 'package:streak/features/calendar/data/calendar_repository.dart';
import 'package:streak/features/calendar/data/class_schedule.dart';
import 'package:streak/features/calendar/data/device_calendar_repository.dart';

class CalendarController extends ChangeNotifier {
  CalendarController({CalendarRepository? repository})
      : _repository = repository ?? DeviceCalendarRepository() {
    _loadPersisted();
  }

  final CalendarRepository _repository;

  bool _enabled = false;
  CalendarPermissionStatus _permission = CalendarPermissionStatus.denied;
  List<Calendar> _calendars = const [];
  final Set<String> _selectedCalendarIds = {};
  String? _uniCalendarId;
  List<ClassSchedule> _classes = const [];
  List<Event> _events = const [];
  DateTime? _eventsStart;
  DateTime? _eventsEnd;
  bool _eventsLoading = false;
  String? _eventsError;

  // ---- state --------------------------------------------------------------

  bool get enabled => _enabled;
  CalendarPermissionStatus get permission => _permission;
  List<Calendar> get calendars => _calendars;
  Set<String> get selectedCalendarIds => _selectedCalendarIds;
  String? get uniCalendarId => _uniCalendarId;
  List<ClassSchedule> get classes => _classes;
  List<Event> get events => _events;
  bool get eventsLoading => _eventsLoading;
  String? get eventsError => _eventsError;

  /// Events overlapping local [day] — timed overlap the day window,
  /// all-day match their floating start date (see calendar_day.dart).
  List<Event> eventsOn(DateTime day) => eventsForDay(_events, day);

  // ---- enable / permission --------------------------------------------------

  /// Turning on asks for permission first; enabled is only persisted when
  /// the result is [CalendarPermissionStatus.granted] — a denial keeps the
  /// feature off and [permission] carries the state for the UI.
  Future<void> setEnabled(bool on) async {
    if (!on) {
      _enabled = false;
      await _persistSettings();
      notifyListeners();
      return;
    }
    final CalendarPermissionStatus status;
    try {
      status = await _repository.requestPermission();
    } on CalendarException catch (e) {
      _eventsError = e.kind.name;
      _enabled = false;
      await _persistSettings();
      notifyListeners();
      return;
    }
    _permission = status;
    _enabled = status == CalendarPermissionStatus.granted;
    await _persistSettings();
    if (_enabled) {
      await refresh();
    } else {
      notifyListeners();
    }
  }

  Future<void> openPermissionSettings() => _repository.openAppSettings();

  /// Re-reads permission and, when granted, calendars + selections +
  /// class-event health. No-op while the feature is disabled — calendar
  /// access is never touched when the user hasn't opted in.
  Future<void> refresh() async {
    if (!_enabled) {
      notifyListeners();
      return;
    }
    try {
      _permission = await _repository.permissionStatus();
    } on CalendarException catch (e) {
      _eventsError = e.kind.name;
      notifyListeners();
      return;
    }
    if (_permission != CalendarPermissionStatus.granted) {
      _calendars = const [];
      _events = const [];
      notifyListeners();
      return;
    }
    try {
      _calendars = await _repository.listCalendars();
    } on CalendarException catch (e) {
      _eventsError = e.kind.name;
      notifyListeners();
      return;
    }
    if (_eventsStart != null && _eventsEnd != null) {
      await loadEvents(_eventsStart!, _eventsEnd!);
    } else {
      notifyListeners();
    }
    await checkClassEvents();
  }

  // ---- calendars ------------------------------------------------------------

  /// Empty selection = all calendars (see file header). Changing the
  /// selection reloads the cached range so the UI stays in sync.
  void toggleCalendar(String id) {
    if (!_selectedCalendarIds.remove(id)) {
      _selectedCalendarIds.add(id);
    }
    notifyListeners();
    unawaited(_persistSettings());
    unawaited(_reloadEvents());
  }

  Future<void> setUniCalendar(String? id) async {
    _uniCalendarId = id;
    await _persistSettings();
    notifyListeners();
  }

  // ---- events ---------------------------------------------------------------

  /// Loads events overlapping the half-open range [start, end) from the
  /// selected calendars (all of them when nothing is selected). Failures
  /// land in [eventsError]; CalendarException never escapes.
  Future<void> loadEvents(DateTime start, DateTime end) async {
    _eventsStart = start;
    _eventsEnd = end;
    if (!_enabled || _permission != CalendarPermissionStatus.granted) {
      _events = const [];
      _eventsLoading = false;
      _eventsError = null;
      notifyListeners();
      return;
    }
    _eventsLoading = true;
    _eventsError = null;
    notifyListeners();
    try {
      _events = await _repository.listEvents(
        start,
        end,
        calendarIds: _selectedCalendarIds.isEmpty
            ? null
            : _selectedCalendarIds.toList(),
      );
    } on CalendarException catch (e) {
      _events = const [];
      _eventsError = e.kind.name;
    }
    _eventsLoading = false;
    notifyListeners();
  }

  Future<void> _reloadEvents() async {
    final start = _eventsStart;
    final end = _eventsEnd;
    if (start == null || end == null) return;
    await loadEvents(start, end);
  }

  /// Creates ([instanceId] null) or edits one event/occurrence, then
  /// reloads the cached range. [notes]/[location]: null leaves the field
  /// unchanged, empty/whitespace clears it, anything else sets it.
  /// CalendarException propagates — the UI catches it.
  Future<String?> saveEvent({
    String? instanceId,
    required String title,
    required String calendarId,
    required DateTime startDate,
    required DateTime endDate,
    bool isAllDay = false,
    String? location,
    String? notes,
  }) async {
    final String id;
    if (instanceId != null) {
      await _repository.updateEvent(
        instanceId: instanceId,
        title: title,
        startDate: startDate,
        endDate: endDate,
        isAllDay: isAllDay,
        description: _patch(notes),
        location: _patch(location),
      );
      id = instanceId;
    } else {
      id = await _repository.createEvent(
        calendarId: calendarId,
        title: title,
        startDate: startDate,
        endDate: endDate,
        isAllDay: isAllDay,
        description: notes,
        location: location,
      );
    }
    await _reloadEvents();
    return id;
  }

  /// Deletes one occurrence (instanceId) or the whole event/series
  /// (eventId) — see the repository contract.
  Future<void> deleteEvent(Event event) async {
    final id =
        event.instanceId != event.eventId ? event.instanceId : event.eventId;
    await _repository.deleteEvent(id);
    await _reloadEvents();
  }

  static Patch<String>? _patch(String? value) {
    if (value == null) return null;
    if (value.trim().isEmpty) return const Patch.clear();
    return Patch.set(value);
  }

  /// Class fields are authoritative: null/empty → Patch.clear, a value →
  /// Patch.set (unlike [_patch], null does NOT mean "leave unchanged").
  static Patch<String> _requiredPatch(String? value) =>
      value == null ? const Patch.clear() : Patch.set(value);

  // ---- class timetable -------------------------------------------------------

  /// Upserts the Hive record AND its device-calendar event: existing
  /// series → updateRecurring(allEvents); missing series → recreate;
  /// no eventId → create. The record is written once at the end with the
  /// resolved eventId/eventMissing so Hive never disagrees with the
  /// provider. Throws StateError when no calendar can host the event
  /// (the UI prevents this) and CalendarException on provider failure.
  Future<void> saveClass(ClassSchedule cls) async {
    final calendarId = cls.calendarId ?? _uniCalendarId;
    if (calendarId == null) {
      throw StateError('Class timetable needs a Uni calendar selected');
    }
    var updated = cls.copyWith(calendarId: calendarId);
    // copyWith can't null out eventId — track the recreate decision
    // separately and let the create path overwrite it below.
    var needsCreate = updated.eventId == null;
    if (updated.eventId != null) {
      final existing = await _repository.getEvent(updated.eventId!);
      if (existing == null) {
        needsCreate = true;
        updated = updated.copyWith(eventMissing: true);
      } else {
        final seriesId = await _repository.updateRecurring(
          updated.eventId!,
          EventSpan.allEvents,
          title: updated.eventTitle,
          start: updated.firstOccurrence,
          duration:
              Duration(minutes: updated.endMinute - updated.startMinute),
          description: _requiredPatch(updated.eventDescription),
          location: _requiredPatch(updated.eventLocation),
          recurrenceRule: Patch.set(updated.recurrenceRule),
        );
        if (seriesId.isNotEmpty) {
          updated = updated.copyWith(eventId: seriesId);
        }
        updated = updated.copyWith(eventMissing: false);
      }
    }
    if (needsCreate) {
      updated = updated.copyWith(
        eventId: await _createClassEvent(updated, calendarId),
        eventMissing: false,
      );
    }
    await _writeClass(updated);
    await _reloadEvents();
  }

  /// Deletes the class record and its whole recurring series. A
  /// notFound from the provider just means the event is already gone —
  /// the record is still removed; other failures remove the record too
  /// and then propagate so the UI can report them.
  Future<void> deleteClass(String id) async {
    final cls = _classes.where((c) => c.id == id).firstOrNull;
    if (cls?.eventId != null) {
      try {
        await _repository.deleteRecurring(cls!.eventId!, EventSpan.allEvents);
      } on CalendarException catch (e) {
        if (e.kind != CalendarFailureKind.notFound) rethrow;
      }
    }
    await _removeClass(id);
    await _reloadEvents();
  }

  /// Recreates the device event for a class flagged eventMissing (or one
  /// whose eventId was never written). Same create path as [saveClass].
  Future<void> recreateClassEvent(String id) async {
    final cls = _classes.where((c) => c.id == id).firstOrNull;
    if (cls == null) return;
    final calendarId = cls.calendarId ?? _uniCalendarId;
    if (calendarId == null) {
      throw StateError('Class timetable needs a Uni calendar selected');
    }
    final updated = cls.copyWith(
      calendarId: calendarId,
      eventId: await _createClassEvent(cls, calendarId),
      eventMissing: false,
    );
    await _writeClass(updated);
    await _reloadEvents();
  }

  Future<String> _createClassEvent(ClassSchedule cls, String calendarId) =>
      _repository.createEvent(
        calendarId: calendarId,
        title: cls.eventTitle,
        startDate: cls.firstOccurrence,
        endDate: cls.firstOccurrenceEnd,
        description: cls.eventDescription,
        location: cls.eventLocation,
        recurrenceRule: cls.recurrenceRule,
      );

  /// Flags classes whose mapped event vanished from the provider
  /// (deleted in Google Calendar) and heals the flag when it reappears.
  /// One getEvent per class with an eventId — cheap enough for refresh()
  /// and the timetable page. Provider failures leave flags untouched.
  Future<void> checkClassEvents() async {
    var changed = false;
    for (var i = 0; i < _classes.length; i++) {
      final cls = _classes[i];
      final eventId = cls.eventId;
      if (eventId == null) continue;
      final Event? event;
      try {
        event = await _repository.getEvent(eventId);
      } on CalendarException {
        continue;
      }
      final missing = event == null;
      if (missing != cls.eventMissing) {
        _classes[i] = cls.copyWith(eventMissing: missing);
        await LocalStore.writeClassSchedule(_classes[i]);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// Re-reads classes + settings from Hive after a folder-sync merge
  /// (same idea as SettingsController.reloadFromStore).
  void reloadFromStore() {
    _loadPersisted();
    notifyListeners();
  }

  // ---- persistence -----------------------------------------------------------

  void _loadPersisted() {
    final settings = LocalStore.readCalendarSettings();
    _enabled = settings?['enabled'] == true;
    _uniCalendarId = settings?['uniCalendarId'] as String?;
    _selectedCalendarIds
      ..clear()
      ..addAll([
        for (final id in (settings?['selectedCalendarIds'] as List?) ??
            const [])
          if (id is String) id,
      ]);
    _classes = LocalStore.readClassSchedules();
  }

  Future<void> _persistSettings() => LocalStore.writeCalendarSettings({
        'enabled': _enabled,
        'selectedCalendarIds': _selectedCalendarIds.toList(),
        'uniCalendarId': _uniCalendarId,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });

  Future<void> _writeClass(ClassSchedule cls) async {
    final index = _classes.indexWhere((c) => c.id == cls.id);
    if (index >= 0) {
      _classes[index] = cls;
    } else {
      _classes = [..._classes, cls];
    }
    await LocalStore.writeClassSchedule(cls);
    notifyListeners();
  }

  Future<void> _removeClass(String id) async {
    _classes = [
      for (final c in _classes)
        if (c.id != id) c,
    ];
    await LocalStore.removeClassSchedule(id);
    notifyListeners();
  }
}
