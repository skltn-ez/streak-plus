// plus: phase-calendar — owns the device-calendar feature state: the
// on/off flag, permission tier, device calendars + selection, the Uni
// calendar, cached events for the visible range and the class timetable.
//
// Selection semantics: [_showAllCalendars] (persisted) means "show
// everything" — listEvents is then called with no filter and the
// settings checklist renders every calendar checked. The first toggle
// materializes the full id list so unchecking one keeps the rest;
// unchecking the last one leaves an empty allowlist = show none.
// Legacy installs without the flag migrate from "empty set = all".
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
import 'package:streak/features/calendar/data/timetable_discovery.dart';

class CalendarController extends ChangeNotifier {
  CalendarController({CalendarRepository? repository})
      : _repository = repository ?? DeviceCalendarRepository() {
    _loadPersisted();
  }

  final CalendarRepository _repository;

  bool _enabled = false;
  CalendarPermissionStatus _permission = CalendarPermissionStatus.denied;

  /// plus: true once [permission] reflects a real repository read this
  /// session. `enabled` persists across restarts but the permission
  /// tier does not — a cold-started controller starts at [denied]
  /// until [ensureProbed]/[refresh] talks to the provider, which is what
  /// used to pin the month view on "access needed" forever.
  bool _permissionVerified = false;
  List<Calendar> _calendars = const [];
  bool _showAllCalendars = true;
  final Set<String> _selectedCalendarIds = {};
  final Set<String> _hiddenTimetableKeys = {};
  String? _uniCalendarId;
  List<ClassSchedule> _classes = const [];
  List<Event> _events = const [];
  DateTime? _eventsStart;
  DateTime? _eventsEnd;
  bool _eventsLoading = false;
  String? _eventsError;

  // ---- timetable discovery cache -----------------------------------------
  List<Event> _timetableEvents = const [];
  DateTime? _timetableStart;
  DateTime? _timetableEnd;
  bool _timetableLoading = false;
  String? _timetableError;

  /// The uniCalendarId [_timetableEvents] was loaded for — the page
  /// reloads when this differs from [uniCalendarId].
  String? _timetableCalendarId;
  String? get timetableCalendarId => _timetableCalendarId;

  // ---- state --------------------------------------------------------------

  bool get enabled => _enabled;
  CalendarPermissionStatus get permission => _permission;
  bool get permissionVerified => _permissionVerified;

  /// plus: custom filter with an empty allowlist — the "show none"
  /// state the UI surfaces instead of an unexplained empty grid.
  bool get noneSelected =>
      !_showAllCalendars && _selectedCalendarIds.isEmpty;
  List<Calendar> get calendars => _calendars;
  bool get showAllCalendars => _showAllCalendars;
  Set<String> get selectedCalendarIds => _selectedCalendarIds;
  Set<String> get hiddenTimetableKeys => _hiddenTimetableKeys;
  String? get uniCalendarId => _uniCalendarId;
  List<ClassSchedule> get classes => _classes;
  List<Event> get events => _events;
  DateTime? get eventsStart => _eventsStart;
  DateTime? get eventsEnd => _eventsEnd;
  bool get eventsLoading => _eventsLoading;
  String? get eventsError => _eventsError;

  /// plus: sync on AND the OS tier granted — consumers outside the
  /// calendar pages (the coach snapshot) use this single check instead
  /// of re-deriving it from [enabled]/[permission].
  bool get canReadEvents =>
      _enabled && _permission == CalendarPermissionStatus.granted;

  /// The chosen timetable calendar, when it is among [calendars].
  Calendar? get uniCalendar {
    final id = _uniCalendarId;
    if (id == null) return null;
    for (final c in _calendars) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// plus: audit C2 — monotonic request token. Every public async entry
  /// point ([refresh], [loadEvents], [loadTimetable], [setEnabled],
  /// [retryAccess] via those) claims the next sequence; a continuation
  /// only applies state while it is still the newest request, so an
  /// older `listEvents` can never repopulate state after a newer
  /// refresh/retry started (rapid enable→disable→enable, resume
  /// overlapping a manual retry).
  int _requestSeq = 0;

  int _nextSeq() => ++_requestSeq;

  bool _isCurrent(int seq) => seq == _requestSeq;

  // ---- timetable discovery -------------------------------------------------

  List<Event> get timetableEvents => _timetableEvents;
  DateTime? get timetableStart => _timetableStart;
  DateTime? get timetableEnd => _timetableEnd;
  bool get timetableLoading => _timetableLoading;
  String? get timetableError => _timetableError;

  /// Loads the timetable calendar's events for [timetableWindow] so the
  /// timetable page can discover existing classes. Independent of the
  /// "show events from" selection — the timetable calendar is always its
  /// own source. [today] is injectable for tests.
  Future<void> loadTimetable({DateTime? today}) =>
      _loadTimetable(_nextSeq(), today: today);

  Future<void> _loadTimetable(int seq, {DateTime? today}) async {
    // plus: refresh() may hand us an already-superseded seq — never
    // mutate state for a stale request (audit C2).
    if (!_isCurrent(seq)) return;
    final id = _uniCalendarId;
    _timetableCalendarId = id;
    if (!_enabled ||
        _permission != CalendarPermissionStatus.granted ||
        id == null) {
      _timetableEvents = const [];
      _timetableStart = null;
      _timetableEnd = null;
      _timetableLoading = false;
      _timetableError = null;
      notifyListeners();
      return;
    }
    final window =
        timetableWindow(today: today ?? DateTime.now(), managed: _classes);
    _timetableStart = window.start;
    _timetableEnd = window.end;
    _timetableLoading = true;
    _timetableError = null;
    notifyListeners();
    try {
      final events = await _repository.listEvents(
        window.start,
        window.end,
        calendarIds: [id],
      );
      // plus: a newer request superseded this one — drop the result.
      if (!_isCurrent(seq)) return;
      _timetableEvents = events;
    } on CalendarException catch (e) {
      if (!_isCurrent(seq)) return;
      _timetableEvents = const [];
      _timetableError = e.kind.name;
      _notePermissionDenied(e);
    }
    if (!_isCurrent(seq)) return;
    _timetableLoading = false;
    notifyListeners();
  }

  /// Hides/shows a discovered foreign timetable entry (managed classes
  /// are never hidden — they are deleted instead).
  void toggleHiddenTimetableKey(String key) {
    if (!_hiddenTimetableKeys.remove(key)) {
      _hiddenTimetableKeys.add(key);
    }
    notifyListeners();
    unawaited(_persistSettings());
  }

  /// Events overlapping local [day] — timed overlap the day window,
  /// all-day match their floating start date (see calendar_day.dart).
  List<Event> eventsOn(DateTime day) => eventsForDay(_events, day);

  // ---- enable / permission --------------------------------------------------

  /// Turning on asks for permission first; enabled is only persisted when
  /// the result is [CalendarPermissionStatus.granted] — a denial keeps the
  /// feature off and [permission] carries the state for the UI.
  Future<void> setEnabled(bool on) async {
    final seq = _nextSeq();
    if (!on) {
      _enabled = false;
      // plus: an in-flight load must not keep spinning after disable.
      _eventsLoading = false;
      await _persistSettings();
      if (_isCurrent(seq)) notifyListeners();
      return;
    }
    final CalendarPermissionStatus status;
    try {
      status = await _repository.requestPermission();
    } on CalendarException catch (e) {
      if (!_isCurrent(seq)) return;
      _eventsError = e.kind.name;
      _enabled = false;
      await _persistSettings();
      if (_isCurrent(seq)) notifyListeners();
      return;
    }
    if (!_isCurrent(seq)) return;
    _permission = status;
    _permissionVerified = true;
    _enabled = status == CalendarPermissionStatus.granted;
    await _persistSettings();
    if (!_isCurrent(seq)) return;
    if (_enabled) {
      await refresh();
    } else {
      notifyListeners();
    }
  }

  /// plus: re-checks the OS permission once per session when the
  /// persisted `enabled` flag is on but [permission] was never verified
  /// — the cold-start case. Surfaces call this before trusting
  /// [permission]; it is a no-op once verified or while disabled.
  Future<void> ensureProbed() async {
    if (!_enabled || _permissionVerified) return;
    await refresh();
  }

  /// plus: the permission card's "Try again". Re-reads the real OS
  /// state first (covers grants made in system settings while the app
  /// was away), then re-requests the dialog when the status is still
  /// askable, or opens app settings when the denial is permanent.
  Future<void> retryAccess() async {
    if (!_enabled) {
      await setEnabled(true);
      return;
    }
    await refresh();
    switch (_permission) {
      case CalendarPermissionStatus.notDetermined:
      case CalendarPermissionStatus.writeOnly:
        await setEnabled(true);
      case CalendarPermissionStatus.denied:
      case CalendarPermissionStatus.restricted:
        try {
          await openPermissionSettings();
        } on CalendarException {
          // The settings intent is best-effort; the card stays.
        }
      case CalendarPermissionStatus.granted:
        break;
    }
  }

  Future<void> openPermissionSettings() => _repository.openAppSettings();

  /// Re-reads permission and, when granted, calendars + selections +
  /// class-event health. No-op while the feature is disabled — calendar
  /// access is never touched when the user hasn't opted in.
  Future<void> refresh() async {
    final seq = _nextSeq();
    if (!_enabled) {
      notifyListeners();
      return;
    }
    final CalendarPermissionStatus status;
    try {
      status = await _repository.permissionStatus();
    } on CalendarException catch (e) {
      if (!_isCurrent(seq)) return;
      _eventsError = e.kind.name;
      _notePermissionDenied(e);
      notifyListeners();
      return;
    }
    if (!_isCurrent(seq)) return;
    _permission = status;
    _permissionVerified = true;
    if (_permission != CalendarPermissionStatus.granted) {
      _calendars = const [];
      _events = const [];
      _eventsLoading = false;
      notifyListeners();
      return;
    }
    try {
      final calendars = await _repository.listCalendars();
      if (!_isCurrent(seq)) return;
      _calendars = calendars;
    } on CalendarException catch (e) {
      if (!_isCurrent(seq)) return;
      _eventsError = e.kind.name;
      _notePermissionDenied(e);
      notifyListeners();
      return;
    }
    if (_eventsStart != null && _eventsEnd != null) {
      await _loadEvents(_eventsStart!, _eventsEnd!, seq);
    } else {
      notifyListeners();
    }
    await _checkClassEvents(seq);
    await _loadTimetable(seq);
  }

  // ---- calendars ------------------------------------------------------------

  /// Checkbox semantics: checked = shown. The first interaction after
  /// "show all" materializes the full id list so unchecking one calendar
  /// keeps the rest checked; unchecking the last one shows none.
  void toggleCalendar(String id) {
    if (_showAllCalendars) {
      _showAllCalendars = false;
      _selectedCalendarIds
        ..clear()
        ..addAll(_calendars.map((c) => c.id));
    }
    if (!_selectedCalendarIds.remove(id)) {
      _selectedCalendarIds.add(id);
    }
    notifyListeners();
    unawaited(_persistSettings());
    unawaited(_reloadEvents());
  }

  /// Picking the timetable calendar also ticks it in "Calendars to
  /// show" (the user can untick it afterwards). Under "show all" it is
  /// already ticked; under a custom filter it joins the allowlist — but
  /// only when the id is a real listed calendar.
  Future<void> setUniCalendar(String? id) async {
    _uniCalendarId = id;
    if (id != null &&
        !_showAllCalendars &&
        _calendars.any((c) => c.id == id)) {
      _selectedCalendarIds.add(id);
    }
    await _persistSettings();
    notifyListeners();
    unawaited(_reloadEvents());
    unawaited(loadTimetable());
  }

  // ---- events ---------------------------------------------------------------

  /// Loads events overlapping the half-open range [start, end) from the
  /// selected calendars (all of them when nothing is selected). Failures
  /// land in [eventsError]; CalendarException never escapes.
  Future<void> loadEvents(DateTime start, DateTime end) =>
      _loadEvents(start, end, _nextSeq());

  Future<void> _loadEvents(
    DateTime start,
    DateTime end,
    int seq,
  ) async {
    // plus: refresh() may hand us an already-superseded seq — never
    // mutate state for a stale request (audit C2).
    if (!_isCurrent(seq)) return;
    _eventsStart = start;
    _eventsEnd = end;
    if (!_enabled || _permission != CalendarPermissionStatus.granted) {
      _events = const [];
      _eventsLoading = false;
      _eventsError = null;
      notifyListeners();
      return;
    }
    if (noneSelected) {
      // Custom filter with nothing checked = show none.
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
      final events = await _repository.listEvents(
        start,
        end,
        calendarIds: _showAllCalendars ? null : _selectedCalendarIds.toList(),
      );
      // plus: a newer request superseded this one — drop the result.
      if (!_isCurrent(seq)) return;
      _events = events;
      _eventsError = null;
    } on CalendarException catch (e) {
      if (!_isCurrent(seq)) return;
      _events = const [];
      _eventsError = e.kind.name;
      _notePermissionDenied(e);
    }
    if (!_isCurrent(seq)) return;
    _eventsLoading = false;
    notifyListeners();
  }

  /// plus: a provider permissionDenied means access is really gone —
  /// record it on [permission] so every surface shows the access card
  /// instead of a generic load error, and mark it verified so
  /// [ensureProbed] does not loop on the same stale read.
  void _notePermissionDenied(CalendarException e) {
    if (e.kind == CalendarFailureKind.permissionDenied) {
      _permission = CalendarPermissionStatus.denied;
      _permissionVerified = true;
    }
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

  /// Public entry (timetable page, tests): own request token so a
  /// standalone check can't be superseded mid-flight by refresh().
  Future<void> checkClassEvents() => _checkClassEvents(_nextSeq());

  /// Flags classes whose mapped event vanished from the provider
  /// (deleted in Google Calendar) and heals the flag when it reappears.
  /// One getEvent per class with an eventId — cheap enough for refresh()
  /// and the timetable page. Provider failures leave flags untouched.
  /// plus: [seq] is the owning request's token — a stale check stops
  /// before writing flags a newer request may contradict (audit C2).
  Future<void> _checkClassEvents(int seq) async {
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
      if (!_isCurrent(seq)) return;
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
    unawaited(loadTimetable());
  }

  // ---- persistence -----------------------------------------------------------

  void _loadPersisted() {
    final settings = LocalStore.readCalendarSettings();
    _enabled = settings?['enabled'] == true;
    // plus: persisted state says nothing about the OS permission tier —
    // force a re-probe before any surface trusts [permission] again
    // (covers restarts and folder-sync/restore changes).
    _permissionVerified = false;
    if (!_enabled) {
      // plus: a reset/disable must not leave the previous session's
      // calendars, events or permission tier behind.
      _calendars = const [];
      _events = const [];
      _timetableEvents = const [];
      _permission = CalendarPermissionStatus.denied;
    }
    _uniCalendarId = settings?['uniCalendarId'] as String?;
    _selectedCalendarIds
      ..clear()
      ..addAll([
        for (final id in (settings?['selectedCalendarIds'] as List?) ??
            const [])
          if (id is String) id,
      ]);
    // plus: migration — installs without the flag keep the legacy rule
    // "empty selection = show all".
    _showAllCalendars = settings?['calendarShowAll'] as bool? ??
        _selectedCalendarIds.isEmpty;
    _hiddenTimetableKeys
      ..clear()
      ..addAll([
        for (final key in (settings?['hiddenTimetableKeys'] as List?) ??
            const [])
          if (key is String) key,
      ]);
    _classes = LocalStore.readClassSchedules();
  }

  Future<void> _persistSettings() => LocalStore.writeCalendarSettings({
        'enabled': _enabled,
        'calendarShowAll': _showAllCalendars,
        'selectedCalendarIds': _selectedCalendarIds.toList(),
        'hiddenTimetableKeys': _hiddenTimetableKeys.toList(),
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
