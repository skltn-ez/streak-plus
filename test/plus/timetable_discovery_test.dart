// plus: phase-calendar — timetable discovery grouping rules. Pure tests
// over plugin Event models; no repository, no device calendar.
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/calendar/data/class_schedule.dart';
import 'package:streak/features/calendar/data/timetable_discovery.dart';

import 'calendar_fakes.dart';

Event _ev({
  required String eventId,
  String? instanceId,
  required String title,
  required DateTime start,
  required DateTime end,
  bool isAllDay = false,
  EventStatus status = EventStatus.confirmed,
  bool isRecurring = false,
  RecurrenceRule? recurrenceRule,
  String? location,
  String? description,
  String calendarId = 'uni',
}) =>
    FakeCalendarRepository.event(
      eventId: eventId,
      instanceId: instanceId,
      calendarId: calendarId,
      title: title,
      startDate: start,
      endDate: end,
      isAllDay: isAllDay,
      location: location,
      description: description,
      isRecurring: isRecurring,
      recurrenceRule: recurrenceRule,
    ).copyWithStatus(status);

/// FakeCalendarRepository.event fixes status to confirmed — wrap events
/// that need another status via this tiny helper instead.
extension on Event {
  Event copyWithStatus(EventStatus status) => Event(
        eventId: eventId,
        instanceId: instanceId,
        calendarId: calendarId,
        title: title,
        description: description,
        location: location,
        startDate: startDate,
        endDate: endDate,
        isAllDay: isAllDay,
        availability: availability,
        status: status,
        isRecurring: isRecurring,
        recurrenceRule: recurrenceRule,
      );
}

ClassSchedule _managed({String? eventId = 'series-1'}) => ClassSchedule(
      id: 'cls-1',
      name: 'Math',
      weekdays: const [1, 3],
      startMinute: 9 * 60,
      endMinute: 10 * 60,
      semesterStart: DateTime(2025, 1, 6),
      semesterEnd: DateTime(2025, 5, 30),
      eventId: eventId,
    );

void main() {
  group('discoverTimetableClasses', () {
    test('weekly recurring series groups by eventId with BYDAY weekdays',
        () {
      // Two occurrences of the same weekly series inside the window.
      final events = [
        _ev(
          eventId: 's1',
          instanceId: 's1@1',
          title: 'Linear Algebra',
          start: DateTime(2025, 6, 9, 9), // Monday
          end: DateTime(2025, 6, 9, 10, 30),
          isRecurring: true,
          recurrenceRule: WeeklyRecurrence(
            daysOfWeek: const [
              DayOfWeek.monday,
              DayOfWeek.wednesday,
            ],
            end: UntilEnd(DateTime(2025, 12, 31)),
          ),
          location: 'LH-201',
        ),
        _ev(
          eventId: 's1',
          instanceId: 's1@2',
          title: 'Linear Algebra',
          start: DateTime(2025, 6, 11, 9), // Wednesday
          end: DateTime(2025, 6, 11, 10, 30),
          isRecurring: true,
          recurrenceRule: WeeklyRecurrence(
            daysOfWeek: const [
              DayOfWeek.monday,
              DayOfWeek.wednesday,
            ],
            end: UntilEnd(DateTime(2025, 12, 31)),
          ),
          location: 'LH-201',
        ),
      ];

      final entries = discoverTimetableClasses(
        events: events,
        managed: const [],
        hiddenKeys: const {},
        readOnly: false,
      );

      expect(entries, hasLength(1));
      final e = entries.single;
      expect(e.title, 'Linear Algebra');
      expect(e.weekdays, [1, 3]);
      expect(e.startMinute, 9 * 60);
      expect(e.endMinute, 10 * 60 + 30);
      expect(e.location, 'LH-201');
      expect(e.eventId, 's1');
      expect(e.isManaged, isFalse);
      expect(e.hidden, isFalse);
    });

    test('single recurring occurrence still reads weekdays from the RRULE',
        () {
      final entries = discoverTimetableClasses(
        events: [
          _ev(
            eventId: 's2',
            title: 'Physics',
            start: DateTime(2025, 6, 10, 14), // Tuesday
            end: DateTime(2025, 6, 10, 15, 30),
            isRecurring: true,
            recurrenceRule: WeeklyRecurrence(
              daysOfWeek: const [DayOfWeek.tuesday, DayOfWeek.thursday],
            ),
          ),
        ],
        managed: const [],
        hiddenKeys: const {},
        readOnly: false,
      );

      expect(entries.single.weekdays, [2, 4]);
      expect(entries.single.startMinute, 14 * 60);
    });

    test('non-recurring repeats group by title + weekday + time', () {
      final monday = DateTime(2025, 6, 9, 9);
      final wednesday = DateTime(2025, 6, 11, 9);
      final otherTime = DateTime(2025, 6, 9, 11);
      final entries = discoverTimetableClasses(
        events: [
          _ev(eventId: 'r1', title: 'Chemistry', start: monday,
              end: monday.add(const Duration(hours: 1))),
          _ev(eventId: 'r2', title: 'Chemistry', start: wednesday,
              end: wednesday.add(const Duration(hours: 1))),
          _ev(eventId: 'r3', title: 'Chemistry', start: otherTime,
              end: otherTime.add(const Duration(hours: 1))),
          _ev(eventId: 'r4', title: 'Biology', start: monday,
              end: monday.add(const Duration(hours: 1))),
        ],
        managed: const [],
        hiddenKeys: const {},
        readOnly: false,
      );

      // Chemistry 9:00 Mon+Wed merges into one multi-weekday entry;
      // Chemistry 11:00 and Biology stay separate.
      expect(entries, hasLength(3));
      final chem = entries.firstWhere((e) => e.title == 'Chemistry' && e.startMinute == 9 * 60);
      expect(chem.weekdays, [1, 3]);
      expect(chem.key, startsWith('rep:'));
      expect(entries.where((e) => e.title == 'Chemistry'), hasLength(2));
    });

    test('all-day and cancelled events are not classes', () {
      final entries = discoverTimetableClasses(
        events: [
          _ev(
            eventId: 'ad',
            title: 'Holiday',
            start: DateTime(2025, 6, 9),
            end: DateTime(2025, 6, 10),
            isAllDay: true,
          ),
          _ev(
            eventId: 'cx',
            title: 'Cancelled class',
            start: DateTime(2025, 6, 9, 9),
            end: DateTime(2025, 6, 9, 10),
            status: EventStatus.canceled,
          ),
        ],
        managed: const [],
        hiddenKeys: const {},
        readOnly: false,
      );
      expect(entries, isEmpty);
    });

    test('managed classes match by eventId and are never hidden', () {
      final entries = discoverTimetableClasses(
        events: [
          _ev(
            eventId: 'series-1',
            title: 'Math',
            start: DateTime(2025, 6, 9, 9),
            end: DateTime(2025, 6, 9, 10),
            isRecurring: true,
            recurrenceRule: WeeklyRecurrence(
              daysOfWeek: const [DayOfWeek.monday],
            ),
          ),
        ],
        managed: [_managed()],
        hiddenKeys: const {'evt:series-1', 'rep:other'},
        readOnly: false,
      );

      expect(entries.single.isManaged, isTrue);
      expect(entries.single.managed!.id, 'cls-1');
      expect(entries.single.hidden, isFalse);
    });

    test('foreign entries honour hiddenKeys and readOnly', () {
      final events = [
        _ev(
          eventId: 's9',
          title: 'Guest lecture',
          start: DateTime(2025, 6, 10, 16),
          end: DateTime(2025, 6, 10, 17),
          isRecurring: true,
          recurrenceRule: WeeklyRecurrence(
            daysOfWeek: const [DayOfWeek.tuesday],
          ),
        ),
      ];
      final visible = discoverTimetableClasses(
        events: events,
        managed: const [],
        hiddenKeys: const {},
        readOnly: true,
      );
      expect(visible.single.hidden, isFalse);
      expect(visible.single.readOnly, isTrue);

      final hidden = discoverTimetableClasses(
        events: events,
        managed: const [],
        hiddenKeys: const {'evt:s9'},
        readOnly: true,
      );
      expect(hidden.single.hidden, isTrue);
    });

    test('entries sort by first weekday then start time', () {
      final entries = discoverTimetableClasses(
        events: [
          _ev(eventId: 'b', title: 'PM class',
              start: DateTime(2025, 6, 9, 15),
              end: DateTime(2025, 6, 9, 16)),
          _ev(eventId: 'a', title: 'AM class',
              start: DateTime(2025, 6, 9, 9),
              end: DateTime(2025, 6, 9, 10)),
          _ev(eventId: 'c', title: 'Friday class',
              start: DateTime(2025, 6, 13, 9),
              end: DateTime(2025, 6, 13, 10)),
        ],
        managed: const [],
        hiddenKeys: const {},
        readOnly: false,
      );
      expect(entries.map((e) => e.title),
          ['AM class', 'PM class', 'Friday class']);
    });
  });

  group('timetableWindow', () {
    test('covers ~5 months from today and extends to semester end', () {
      final window = timetableWindow(
        today: DateTime(2025, 6, 9),
        managed: [
          _managed().copyWith(
            semesterEnd: DateTime(2025, 12, 20),
          ),
        ],
      );
      expect(window.start, DateTime(2025, 6, 9));
      expect(window.end.isAfter(DateTime(2025, 12, 20)), isTrue);
    });

    test('no managed classes → fixed ~150-day horizon', () {
      final window = timetableWindow(
        today: DateTime(2025, 6, 9),
        managed: const [],
      );
      expect(window.end.difference(window.start).inDays, greaterThanOrEqualTo(150));
    });
  });
}
