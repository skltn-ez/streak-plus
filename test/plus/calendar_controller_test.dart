// plus: phase-calendar — CalendarController against FakeCalendarRepository
// + a real Hive LocalStore (useEmptyStore). Covers the enable flow,
// selection persistence, day filtering, event CRUD, the class→event
// lifecycle (create/update/recreate-after-external-delete) and the
// permission-revoked paths. No plugin, no device calendar.
import 'dart:async';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/calendar/data/calendar_repository.dart';
import 'package:streak/features/calendar/data/class_schedule.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';

import '../support/app_harness.dart';
import 'calendar_fakes.dart';

Calendar _cal(String id, {bool readOnly = false, bool hidden = false}) =>
    Calendar(id: id, name: 'Cal-$id', readOnly: readOnly, hidden: hidden);

ClassSchedule _class({
  String id = 'cls-1',
  String name = 'Math',
  List<int> weekdays = const [1, 3, 5],
  String? eventId,
  String? calendarId,
  bool eventMissing = false,
}) =>
    ClassSchedule(
      id: id,
      name: name,
      weekdays: weekdays,
      startMinute: 9 * 60,
      endMinute: 10 * 60 + 30,
      room: 'A-101',
      teacher: 'Smith',
      semesterStart: DateTime(2025, 1, 6),
      semesterEnd: DateTime(2025, 1, 31),
      eventId: eventId,
      calendarId: calendarId,
      eventMissing: eventMissing,
    );

/// toggleCalendar fires unawaited Hive writes — give them a moment.
Future<void> _settle() async {
  for (var i = 0; i < 40; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  useEmptyStore();

  group('enable / permission', () {
    test('granted: enables, loads calendars, persists', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a'), _cal('b')]);
      final controller = CalendarController(repository: repo);

      await controller.setEnabled(true);

      expect(controller.enabled, isTrue);
      expect(controller.permission, CalendarPermissionStatus.granted);
      expect(controller.calendars.map((c) => c.id), ['a', 'b']);
      expect(LocalStore.readCalendarSettings()?['enabled'], isTrue);
    });

    test('denied: stays off, permission state exposed', () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        permission: CalendarPermissionStatus.denied,
      );
      final controller = CalendarController(repository: repo);

      await controller.setEnabled(true);

      expect(controller.enabled, isFalse);
      expect(controller.permission, CalendarPermissionStatus.denied);
      expect(controller.calendars, isEmpty);
      expect(LocalStore.readCalendarSettings()?['enabled'], isFalse);
    });

    test('disable persists off and keeps selections', () async {
      final repo =
          FakeCalendarRepository(calendars: [_cal('a'), _cal('b')]);
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      await controller.setUniCalendar('uni-1');
      controller.toggleCalendar('a'); // untick a → shows b only
      await _settle();

      await controller.setEnabled(false);

      expect(controller.enabled, isFalse);
      final settings = LocalStore.readCalendarSettings()!;
      expect(settings['enabled'], isFalse);
      expect(settings['calendarShowAll'], isFalse);
      expect(settings['selectedCalendarIds'], ['b']);
      expect(settings['uniCalendarId'], 'uni-1');
      // Re-enable restores everything.
      repo.permission = CalendarPermissionStatus.granted;
      await controller.setEnabled(true);
      expect(controller.selectedCalendarIds, {'b'});
      expect(controller.uniCalendarId, 'uni-1');
    });
  });

  group('selection persistence', () {
    test('toggle + uni calendar survive a controller reload', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a'), _cal('b')]);
      final first = CalendarController(repository: repo);
      await first.setEnabled(true);
      first.toggleCalendar('a'); // untick a → allowlist {b}
      await first.setUniCalendar('uni-1');
      await _settle();

      final second = CalendarController(repository: repo);
      expect(second.enabled, isTrue);
      expect(second.selectedCalendarIds, {'b'});
      expect(second.uniCalendarId, 'uni-1');
    });

    test('unticking the last calendar shows none', () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e-a',
            calendarId: 'a',
            title: 'In A',
            startDate: DateTime(2025, 6, 10, 9),
            endDate: DateTime(2025, 6, 10, 10),
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      await controller.loadEvents(DateTime(2025, 6, 9), DateTime(2025, 6, 12));
      expect(controller.events, hasLength(1));

      controller.toggleCalendar('a'); // {a} − a = {} custom → none
      await _settle();

      expect(controller.showAllCalendars, isFalse);
      expect(controller.selectedCalendarIds, isEmpty);
      expect(controller.events, isEmpty);
    });
  });

  group('events', () {
    final day = DateTime(2025, 6, 10);
    final rangeStart = DateTime(2025, 6, 9);
    final rangeEnd = DateTime(2025, 6, 12);

    FakeCalendarRepository seededRepo() => FakeCalendarRepository(
          calendars: [_cal('a'), _cal('b')],
          events: [
            FakeCalendarRepository.event(
              eventId: 'e-a',
              calendarId: 'a',
              title: 'In A',
              startDate: DateTime(2025, 6, 10, 9),
              endDate: DateTime(2025, 6, 10, 10),
            ),
            FakeCalendarRepository.event(
              eventId: 'e-b',
              calendarId: 'b',
              title: 'In B',
              startDate: DateTime(2025, 6, 10, 11),
              endDate: DateTime(2025, 6, 10, 12),
            ),
            FakeCalendarRepository.event(
              eventId: 'e-out',
              calendarId: 'a',
              title: 'Outside',
              startDate: DateTime(2025, 6, 20, 9),
              endDate: DateTime(2025, 6, 20, 10),
            ),
          ],
        );

    test('empty selection lists all calendars; selection filters',
        () async {
      final repo = seededRepo();
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);

      await controller.loadEvents(rangeStart, rangeEnd);
      expect(controller.events.map((e) => e.eventId), ['e-a', 'e-b']);
      final unfiltered = repo.calls.lastWhere((c) => c.method == 'listEvents');
      expect(unfiltered.args['calendarIds'], isNull);

      // plus: unticking 'a' materializes {a,b} then removes 'a' → {b}.
      controller.toggleCalendar('a');
      await _settle();
      expect(controller.events.map((e) => e.eventId), ['e-b']);
      final filtered = repo.calls.lastWhere((c) => c.method == 'listEvents');
      expect(filtered.args['calendarIds'], ['b']);

      controller.toggleCalendar('a'); // {a,b} — everything again
      await _settle();
      expect(controller.events.map((e) => e.eventId), ['e-a', 'e-b']);
    });

    test('eventsOn filters timed overlap and all-day local dates',
        () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          // Timed, overlaps the day.
          FakeCalendarRepository.event(
            eventId: 'timed-in',
            calendarId: 'a',
            title: 'Overlap',
            startDate: DateTime(2025, 6, 10, 23, 30),
            endDate: DateTime(2025, 6, 11, 0, 30),
          ),
          // Timed, ends exactly at day start — excluded (half-open).
          FakeCalendarRepository.event(
            eventId: 'timed-edge',
            calendarId: 'a',
            title: 'Edge',
            startDate: DateTime(2025, 6, 9, 22),
            endDate: DateTime(2025, 6, 10),
          ),
          // All-day on the day.
          FakeCalendarRepository.event(
            eventId: 'allday-in',
            calendarId: 'a',
            title: 'All day',
            startDate: DateTime(2025, 6, 10),
            endDate: DateTime(2025, 6, 11),
            isAllDay: true,
          ),
          // All-day on another day.
          FakeCalendarRepository.event(
            eventId: 'allday-out',
            calendarId: 'a',
            title: 'Other',
            startDate: DateTime(2025, 6, 11),
            endDate: DateTime(2025, 6, 12),
            isAllDay: true,
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      await controller.loadEvents(DateTime(2025, 6, 1), DateTime(2025, 7, 1));

      final ids = controller.eventsOn(day).map((e) => e.eventId).toList();
      expect(ids, containsAll(['timed-in', 'allday-in']));
      expect(ids, isNot(contains('timed-edge')));
      expect(ids, isNot(contains('allday-out')));
      // Next day sees the all-day that started the 11th plus the tail of
      // the overnight timed event.
      final next = controller.eventsOn(DateTime(2025, 6, 11));
      expect(next.map((e) => e.eventId), containsAll(['timed-in', 'allday-out']));
      expect(next.map((e) => e.eventId), isNot(contains('timed-edge')));
    });

    test('provider failure lands in eventsError, not a crash', () async {
      final repo = seededRepo();
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      repo.throwOnCall =
          const CalendarException(CalendarFailureKind.permissionDenied);

      await controller.loadEvents(rangeStart, rangeEnd);

      expect(controller.events, isEmpty);
      expect(controller.eventsError, 'permissionDenied');
      expect(controller.eventsLoading, isFalse);
    });

    test('loadEvents while disabled stays empty without repo calls',
        () async {
      final repo = seededRepo();
      final controller = CalendarController(repository: repo);

      await controller.loadEvents(rangeStart, rangeEnd);

      expect(controller.events, isEmpty);
      expect(repo.calls.where((c) => c.method == 'listEvents'), isEmpty);
    });
  });

  group('saveEvent / deleteEvent', () {
    final start = DateTime(2025, 6, 10, 9);
    final end = DateTime(2025, 6, 10, 10);

    test('create returns the new id and stores the event', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      await controller.loadEvents(DateTime(2025, 6, 1), DateTime(2025, 7, 1));

      final id = await controller.saveEvent(
        title: 'Dentist',
        calendarId: 'a',
        startDate: start,
        endDate: end,
        location: 'Clinic',
        notes: 'Bring card',
      );

      expect(id, 'evt-1');
      final stored = repo.events.single;
      expect(stored.title, 'Dentist');
      expect(stored.location, 'Clinic');
      expect(stored.description, 'Bring card');
      // The cached range was reloaded.
      expect(
        repo.calls.where((c) => c.method == 'listEvents').length,
        greaterThanOrEqualTo(2),
      );
    });

    test('update maps empty notes/location to Patch.clear', () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e1',
            instanceId: 'i1',
            calendarId: 'a',
            title: 'Old',
            startDate: start,
            endDate: end,
            description: 'old notes',
            location: 'old loc',
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);

      final id = await controller.saveEvent(
        instanceId: 'i1',
        title: 'New',
        calendarId: 'a',
        startDate: start,
        endDate: end,
        notes: '',
        location: '  ',
      );

      expect(id, 'i1');
      final stored = repo.events.single;
      expect(stored.title, 'New');
      expect(stored.description, isNull);
      expect(stored.location, isNull);
      expect(
        repo.calls.any((c) => c.method == 'updateEvent'),
        isTrue,
      );
    });

    test('null notes/location leave fields unchanged', () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e1',
            instanceId: 'i1',
            calendarId: 'a',
            title: 'Old',
            startDate: start,
            endDate: end,
            description: 'keep me',
            location: 'keep loc',
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);

      await controller.saveEvent(
        instanceId: 'i1',
        title: 'New',
        calendarId: 'a',
        startDate: start,
        endDate: end,
      );

      final stored = repo.events.single;
      expect(stored.description, 'keep me');
      expect(stored.location, 'keep loc');
    });

    test('CalendarException propagates to the caller', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      repo.throwOnCall =
          const CalendarException(CalendarFailureKind.notFound);

      expect(
        () => controller.saveEvent(
          title: 'X',
          calendarId: 'a',
          startDate: start,
          endDate: end,
        ),
        throwsA(isA<CalendarException>()),
      );
    });

    test('deleteEvent prefers instanceId, falls back to eventId', () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'series-1',
            instanceId: 'inst-1',
            calendarId: 'a',
            title: 'Occurrence',
            startDate: start,
            endDate: end,
            isRecurring: true,
          ),
          FakeCalendarRepository.event(
            eventId: 'plain-1',
            calendarId: 'a',
            title: 'Plain',
            startDate: start,
            endDate: end,
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);

      await controller.deleteEvent(repo.events[0]);
      expect(repo.calls.last.args['instanceId'], 'inst-1');
      // The fake removes by instanceId OR eventId — either way the
      // occurrence is gone; the call arg is what the test pins down.
      expect(repo.events.map((e) => e.eventId), ['plain-1']);

      await controller.deleteEvent(
          repo.events.firstWhere((e) => e.eventId == 'plain-1'));
      expect(repo.calls.last.args['instanceId'], 'plain-1');
    });
  });

  group('class timetable', () {
    Future<CalendarController> enabled(FakeCalendarRepository repo,
        {String? uni = 'uni-1'}) async {
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      if (uni != null) await controller.setUniCalendar(uni);
      return controller;
    }

    test('saveClass creates a weekly recurring event in the Uni calendar',
        () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);

      await controller.saveClass(_class());

      final create = repo.calls.firstWhere((c) => c.method == 'createEvent');
      expect(create.args['calendarId'], 'uni-1');
      expect(create.args['title'], 'Math');
      final rrule = create.args['recurrenceRule'] as RecurrenceRule;
      expect(rrule, isA<WeeklyRecurrence>());
      expect(rrule.toRruleString(), contains('FREQ=WEEKLY'));
      expect(rrule.toRruleString(), contains('BYDAY=MO,WE,FR'));
      expect(rrule.toRruleString(), contains('UNTIL='));
      // First occurrence anchors the series: Mon 2025-01-06 09:00 local.
      expect(create.args['startDate'], DateTime(2025, 1, 6, 9, 0));
      expect(create.args['endDate'], DateTime(2025, 1, 6, 10, 30));

      final saved = controller.classes.single;
      expect(saved.eventId, 'evt-1');
      expect(saved.eventMissing, isFalse);
      expect(saved.calendarId, 'uni-1');
      expect(LocalStore.classSchedule('cls-1')!.eventId, 'evt-1');
    });

    test('editing a class updates the whole series via updateRecurring',
        () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());

      // Edit via copyWith on the STORED class so eventId 'evt-1' is kept.
      await controller.saveClass(controller.classes.single
          .copyWith(name: 'Math II', weekdays: [2, 4]));

      final update = repo.calls.firstWhere((c) => c.method == 'updateRecurring');
      expect(update.args['instanceId'], 'evt-1');
      expect(update.args['span'], EventSpan.allEvents);
      expect(update.args['title'], 'Math II');
      expect(update.args['start'], DateTime(2025, 1, 7, 9, 0)); // Tue
      expect(update.args['duration'], const Duration(minutes: 90));
      expect(
        update.args['recurrenceRule'] as Patch<RecurrenceRule>,
        isA<PatchSet<RecurrenceRule>>(),
      );
      expect(controller.classes.single.name, 'Math II');
    });

    test('missing event is recreated on save', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());
      // Simulate the event being deleted in Google Calendar.
      repo.events.clear();

      // Pass the STORED class (it carries eventId 'evt-1') — a fresh
      // _class() has no eventId and would take the plain create path.
      await controller.saveClass(controller.classes.single);

      expect(repo.calls.where((c) => c.method == 'createEvent').length, 2);
      final saved = controller.classes.single;
      expect(saved.eventId, 'evt-2');
      expect(saved.eventMissing, isFalse);
    });

    test('deleteClass removes the series and the record', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());
      expect(repo.events, isNotEmpty);

      await controller.deleteClass('cls-1');

      final del = repo.calls.firstWhere((c) => c.method == 'deleteRecurring');
      expect(del.args['instanceId'], 'evt-1');
      expect(del.args['span'], EventSpan.allEvents);
      expect(controller.classes, isEmpty);
      expect(LocalStore.classSchedule('cls-1'), isNull);
      expect(repo.events, isEmpty);
    });

    test('deleteClass ignores a notFound series', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());
      repo.events.clear(); // already gone on the provider side
      repo.throwOnCall =
          const CalendarException(CalendarFailureKind.notFound);

      await controller.deleteClass('cls-1');

      expect(controller.classes, isEmpty);
      expect(LocalStore.classSchedule('cls-1'), isNull);
    });

    test('external delete flags eventMissing; recreateClassEvent heals',
        () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());

      repo.events.clear(); // user deleted it in Google Calendar
      await controller.checkClassEvents();

      expect(controller.classes.single.eventMissing, isTrue);
      expect(controller.classes.single.hasEvent, isFalse);
      expect(LocalStore.classSchedule('cls-1')!.eventMissing, isTrue);

      await controller.recreateClassEvent('cls-1');

      final saved = controller.classes.single;
      expect(saved.eventMissing, isFalse);
      expect(saved.eventId, 'evt-2');
      expect(saved.hasEvent, isTrue);
      expect(repo.events, hasLength(1));
    });

    test('checkClassEvents heals a stale eventMissing flag', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());
      await LocalStore.writeClassSchedule(
          controller.classes.single.copyWith(eventMissing: true));
      controller.reloadFromStore();
      expect(controller.classes.single.eventMissing, isTrue);

      await controller.checkClassEvents();

      expect(controller.classes.single.eventMissing, isFalse);
    });

    test('refresh() runs the missing-event check', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('uni-1')]);
      final controller = await enabled(repo);
      await controller.saveClass(_class());
      repo.events.clear();

      await controller.refresh();

      expect(controller.classes.single.eventMissing, isTrue);
    });

    test('saveClass without any calendar throws StateError', () async {
      final repo = FakeCalendarRepository();
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);

      expect(() => controller.saveClass(_class()), throwsStateError);
    });

    test('class-level calendarId wins over the Uni calendar', () async {
      final repo = FakeCalendarRepository(
          calendars: [_cal('uni-1'), _cal('other-1')]);
      final controller = await enabled(repo);

      await controller.saveClass(_class(calendarId: 'other-1'));

      final create = repo.calls.firstWhere((c) => c.method == 'createEvent');
      expect(create.args['calendarId'], 'other-1');
      expect(controller.classes.single.calendarId, 'other-1');
    });
  });

  group('reloadFromStore / revoked permission', () {
    test('reloadFromStore picks up synced classes and settings', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final controller = CalendarController(repository: repo);
      expect(controller.enabled, isFalse);

      // Simulate a folder-sync merge landing in Hive.
      await LocalStore.writeCalendarSettings({
        'enabled': true,
        'selectedCalendarIds': ['a'],
        'uniCalendarId': 'uni-9',
        'updatedAt': 1,
      });
      await LocalStore.writeClassSchedule(_class(id: 'remote-1'));
      controller.reloadFromStore();

      expect(controller.enabled, isTrue);
      expect(controller.selectedCalendarIds, {'a'});
      expect(controller.uniCalendarId, 'uni-9');
      expect(controller.classes.single.id, 'remote-1');
    });

    test('permission revoked: refresh clears calendars and events',
        () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e1',
            calendarId: 'a',
            title: 'X',
            startDate: DateTime(2025, 6, 10, 9),
            endDate: DateTime(2025, 6, 10, 10),
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      await controller.loadEvents(DateTime(2025, 6, 1), DateTime(2025, 7, 1));
      expect(controller.events, hasLength(1));
      expect(controller.calendars, hasLength(1));

      repo.permission = CalendarPermissionStatus.denied;
      await controller.refresh();

      expect(controller.permission, CalendarPermissionStatus.denied);
      expect(controller.calendars, isEmpty);
      expect(controller.events, isEmpty);
    });
  });

  group('cold start / stale permission', () {
    // `enabled` persists in Hive but the OS permission tier does not —
    // a restarted controller starts at `denied` until it re-probes.
    // These tests pin the shared ensureProbed/retryAccess path every
    // calendar surface now goes through.

    test('granted: a restarted controller re-probes and loads', () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e-a',
            calendarId: 'a',
            title: 'In A',
            startDate: DateTime(2025, 6, 10, 9),
            endDate: DateTime(2025, 6, 10, 10),
          ),
        ],
      );
      final first = CalendarController(repository: repo);
      await first.setEnabled(true);
      await _settle();

      // Simulate an app restart: new controller, same store + provider.
      final second = CalendarController(repository: repo);
      expect(second.enabled, isTrue);
      expect(second.permissionVerified, isFalse);
      expect(second.permission, CalendarPermissionStatus.denied); // stale

      await second.ensureProbed();

      expect(second.permissionVerified, isTrue);
      expect(second.permission, CalendarPermissionStatus.granted);
      expect(second.calendars.map((c) => c.id), ['a']);
      await second.loadEvents(DateTime(2025, 6, 9), DateTime(2025, 6, 12));
      expect(second.events.map((e) => e.eventId), ['e-a']);

      // Verified once — a second probe does not hit the provider again.
      final calendarCalls =
          repo.calls.where((c) => c.method == 'listCalendars').length;
      await second.ensureProbed();
      expect(
        repo.calls.where((c) => c.method == 'listCalendars'),
        hasLength(calendarCalls),
      );
    });

    test('denied: cold start reports the real denial', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final first = CalendarController(repository: repo);
      await first.setEnabled(true);
      await _settle();

      // Access revoked in system settings while the app was away.
      repo.permission = CalendarPermissionStatus.denied;
      final second = CalendarController(repository: repo);
      await second.ensureProbed();

      expect(second.permissionVerified, isTrue);
      expect(second.permission, CalendarPermissionStatus.denied);
      expect(second.calendars, isEmpty);
      expect(second.events, isEmpty);
    });

    test('granted-after-retry: re-checks, then recovers on re-grant',
        () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final first = CalendarController(repository: repo);
      await first.setEnabled(true);
      await _settle();

      // Revoked while away; the restarted controller still shows the
      // stale denial until retryAccess re-reads the OS state.
      repo.permission = CalendarPermissionStatus.denied;
      final second = CalendarController(repository: repo);
      await second.retryAccess();

      // Still denied → the permanent-denial path opens app settings.
      expect(
        repo.calls.any((c) => c.method == 'openAppSettings'),
        isTrue,
      );
      expect(second.permission, CalendarPermissionStatus.denied);

      // The user re-grants in system settings; Try again picks it up
      // without an app restart or enable-toggle.
      repo.permission = CalendarPermissionStatus.granted;
      await second.retryAccess();

      expect(second.permission, CalendarPermissionStatus.granted);
      expect(second.calendars.map((c) => c.id), ['a']);
    });

    test('retryAccess re-requests the dialog while askable', () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final first = CalendarController(repository: repo);
      await first.setEnabled(true);
      await _settle();

      repo.permission = CalendarPermissionStatus.notDetermined;
      final second = CalendarController(repository: repo);
      await second.ensureProbed();
      expect(second.permission, CalendarPermissionStatus.notDetermined);

      await second.retryAccess();

      expect(
        repo.calls.any((c) => c.method == 'requestPermission'),
        isTrue,
      );
    });

    test('granted but no calendars selected is "show none", not an error',
        () async {
      final repo = FakeCalendarRepository(
        calendars: [_cal('a')],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e-a',
            calendarId: 'a',
            title: 'In A',
            startDate: DateTime(2025, 6, 10, 9),
            endDate: DateTime(2025, 6, 10, 10),
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      final start = DateTime(2025, 6, 9);
      final end = DateTime(2025, 6, 12);
      await controller.loadEvents(start, end);
      expect(controller.events, hasLength(1));

      controller.toggleCalendar('a'); // {a} − a = {} custom → none
      await _settle();

      expect(controller.noneSelected, isTrue);
      expect(controller.events, isEmpty);
      expect(controller.eventsError, isNull);

      // The empty allowlist short-circuits before hitting the provider.
      final listCalls =
          repo.calls.where((c) => c.method == 'listEvents').length;
      await controller.loadEvents(start, end);
      expect(
        repo.calls.where((c) => c.method == 'listEvents'),
        hasLength(listCalls),
      );
    });

    test('stale cached state after reset drops permission + calendars',
        () async {
      final repo = FakeCalendarRepository(calendars: [_cal('a')]);
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);
      await controller.loadEvents(DateTime(2025, 6, 1), DateTime(2025, 7, 1));
      expect(controller.permissionVerified, isTrue);
      expect(controller.calendars, isNotEmpty);

      // Simulate a data reset / restore wiping the calendar settings.
      await LocalStore.removeCalendarSettings();
      controller.reloadFromStore();

      expect(controller.enabled, isFalse);
      expect(controller.permissionVerified, isFalse);
      expect(controller.permission, CalendarPermissionStatus.denied);
      expect(controller.calendars, isEmpty);
      expect(controller.events, isEmpty);

      // Re-enabling still goes through the full grant flow.
      await controller.setEnabled(true);
      expect(controller.permission, CalendarPermissionStatus.granted);
      expect(controller.calendars.map((c) => c.id), ['a']);
    });
  });

  group('request sequencing (audit C2)', () {
    test('a stale loadEvents result never overwrites a newer request',
        () async {
      // First listEvents parks on a gate; the second answers at once.
      // Completing the stale one LAST must not clobber the fresh state.
      final gates = [
        for (var i = 0; i < 2; i++) Completer<List<Event>>(),
      ];
      final repo = _GatedCalendarRepository(gates: gates);
      final controller = CalendarController(repository: repo);
      await controller.setEnabled(true);

      final day = DateTime(2025, 6, 9);
      Event ev(String id, String title) => FakeCalendarRepository.event(
            eventId: id,
            calendarId: 'a',
            title: title,
            startDate: day,
            endDate: day.add(const Duration(hours: 1)),
          );

      final stale = controller.loadEvents(day, day.add(const Duration(days: 1)));
      final fresh = controller.loadEvents(day, day.add(const Duration(days: 1)));

      gates[1].complete([ev('b', 'Fresh')]);
      await fresh;
      expect(controller.events.map((e) => e.title), ['Fresh']);

      gates[0].complete([ev('a', 'Stale')]);
      await stale;
      expect(controller.events.map((e) => e.title), ['Fresh']);
      expect(controller.eventsLoading, isFalse);
    });
  });
}

/// FakeCalendarRepository whose first [gates] listEvents calls park on
/// the provided completers — lets a test finish requests out of order.
class _GatedCalendarRepository extends FakeCalendarRepository {
  _GatedCalendarRepository({required this.gates})
      : super(calendars: [_cal('a')]);

  final List<Completer<List<Event>>> gates;
  var _calls = 0;

  @override
  Future<List<Event>> listEvents(
    DateTime start,
    DateTime end, {
    List<String>? calendarIds,
  }) {
    if (_calls < gates.length) {
      return gates[_calls++].future;
    }
    return super.listEvents(start, end, calendarIds: calendarIds);
  }
}
