// plus: phase-calendar — pure helper coverage for ClassSchedule: RRULE
// mapping, first-occurrence/UNTIL math, occursOn boundaries, validation
// and Hive-map round-trips. No Hive, no plugin calls.
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/calendar/data/class_schedule.dart';

ClassSchedule _cls({
  String id = 'c1',
  String name = 'Math',
  List<int> weekdays = const [1, 3, 5],
  int startMinute = 9 * 60,
  int endMinute = 10 * 60 + 30,
  String? room = 'A-101',
  String? teacher = 'Smith',
  DateTime? semesterStart,
  DateTime? semesterEnd,
  String? eventId,
  String? calendarId,
  bool eventMissing = false,
}) =>
    ClassSchedule(
      id: id,
      name: name,
      weekdays: weekdays,
      startMinute: startMinute,
      endMinute: endMinute,
      room: room,
      teacher: teacher,
      // 2025-01-06 is a Monday; semester runs Mon Jan 6 → Fri Jan 31.
      semesterStart: semesterStart ?? DateTime(2025, 1, 6),
      semesterEnd: semesterEnd ?? DateTime(2025, 1, 31),
      eventId: eventId,
      calendarId: calendarId,
      eventMissing: eventMissing,
    );

void main() {
  group('weekday mapping', () {
    test('DateTime.weekday maps to plugin DayOfWeek', () {
      expect(ClassSchedule.dayOfWeek(1), DayOfWeek.monday);
      expect(ClassSchedule.dayOfWeek(2), DayOfWeek.tuesday);
      expect(ClassSchedule.dayOfWeek(3), DayOfWeek.wednesday);
      expect(ClassSchedule.dayOfWeek(4), DayOfWeek.thursday);
      expect(ClassSchedule.dayOfWeek(5), DayOfWeek.friday);
      expect(ClassSchedule.dayOfWeek(6), DayOfWeek.saturday);
      expect(ClassSchedule.dayOfWeek(7), DayOfWeek.sunday);
      // Out-of-range weekday numbers fall back to sunday (never crash).
      expect(ClassSchedule.dayOfWeek(9), DayOfWeek.sunday);
      expect(ClassSchedule.dayOfWeek(0), DayOfWeek.sunday);
    });

    test('rruleDays follows the weekdays list order', () {
      expect(_cls(weekdays: [5, 1]).rruleDays,
          [DayOfWeek.friday, DayOfWeek.monday]);
    });
  });

  group('firstOccurrence', () {
    test('lands on semesterStart when it is a class day', () {
      final first = _cls().firstOccurrence;
      expect(first, DateTime(2025, 1, 6, 9, 0));
    });

    test('walks forward to the next listed weekday', () {
      // semesterStart Monday, class only on Wednesday.
      final first = _cls(weekdays: [3]).firstOccurrence;
      expect(first, DateTime(2025, 1, 8, 9, 0));
    });

    test('crosses a week boundary', () {
      // semesterStart Sunday 2025-01-12, class on Monday.
      final first = _cls(
        weekdays: [1],
        semesterStart: DateTime(2025, 1, 12),
        semesterEnd: DateTime(2025, 1, 31),
      ).firstOccurrence;
      expect(first, DateTime(2025, 1, 13, 9, 0));
    });

    test('respects startMinute minutes-since-midnight', () {
      final first = _cls(startMinute: 13 * 60 + 45).firstOccurrence;
      expect(first, DateTime(2025, 1, 6, 13, 45));
    });

    test('empty weekdays falls back to semesterStart day', () {
      final first = _cls(weekdays: const []).firstOccurrence;
      expect(first, DateTime(2025, 1, 6, 9, 0));
    });
  });

  group('recurrenceRule', () {
    test('is a weekly RRULE with BYDAY and UNTIL', () {
      final rrule = _cls().recurrenceRule.toRruleString();
      expect(rrule, contains('FREQ=WEEKLY'));
      expect(rrule, contains('BYDAY=MO,WE,FR'));
      expect(rrule, contains('UNTIL='));
      expect(rrule, isNot(contains('INTERVAL=')));
    });

    test('UNTIL instant is the day after semesterEnd', () {
      expect(_cls().untilInstant, DateTime(2025, 2, 1));
      // A month boundary: Jan 31 → Feb 1.
      expect(
        _cls(semesterEnd: DateTime(2025, 1, 31)).untilInstant,
        DateTime(2025, 2, 1),
      );
    });
  });

  group('occursOn', () {
    test('true on a listed weekday inside the semester', () {
      expect(_cls().occursOn(DateTime(2025, 1, 8)), isTrue); // Wednesday
    });

    test('false on an unlisted weekday inside the semester', () {
      expect(_cls().occursOn(DateTime(2025, 1, 7)), isFalse); // Tuesday
    });

    test('false before semesterStart and after semesterEnd', () {
      expect(_cls().occursOn(DateTime(2025, 1, 3)), isFalse); // prior Monday
      expect(_cls().occursOn(DateTime(2025, 2, 3)), isFalse); // later Monday
    });

    test('true on the last day when it is a class day', () {
      // semesterEnd Friday 2025-01-31 is a Friday — listed.
      expect(_cls().occursOn(DateTime(2025, 1, 31)), isTrue);
    });
  });

  group('isValid', () {
    test('a normal class is valid', () {
      expect(_cls().isValid, isTrue);
    });

    test('blank name, no weekdays, bad minutes, overnight, bad range', () {
      expect(_cls(name: '   ').isValid, isFalse);
      expect(_cls(weekdays: const []).isValid, isFalse);
      expect(_cls(startMinute: -1).isValid, isFalse);
      expect(_cls(startMinute: 600, endMinute: 600).isValid, isFalse);
      expect(_cls(startMinute: 600, endMinute: 25 * 60).isValid, isFalse);
      expect(
        _cls(
          semesterStart: DateTime(2025, 2, 1),
          semesterEnd: DateTime(2025, 1, 1),
        ).isValid,
        isFalse,
      );
    });
  });

  group('event fields', () {
    test('room doubles as location, teacher goes to description', () {
      expect(_cls().eventTitle, 'Math');
      expect(_cls().eventLocation, 'A-101');
      expect(_cls().eventDescription, 'Teacher: Smith');
      expect(_cls(room: '  ', teacher: null).eventLocation, isNull);
      expect(_cls(teacher: null).eventDescription, isNull);
    });

    test('firstOccurrenceEnd stays on the same local day', () {
      expect(_cls().firstOccurrenceEnd, DateTime(2025, 1, 6, 10, 30));
    });
  });

  group('Hive map round-trip', () {
    test('toMap → tryParse preserves every field', () {
      final cls = _cls(
        id: 'abc',
        name: 'Physics',
        weekdays: const [2, 4],
        startMinute: 800,
        endMinute: 950,
        room: null,
        teacher: null,
        eventId: 'evt-9',
        calendarId: 'uni-1',
        eventMissing: true,
      );
      final back = ClassSchedule.tryParse(cls.toMap())!;
      expect(back.id, 'abc');
      expect(back.name, 'Physics');
      expect(back.weekdays, [2, 4]);
      expect(back.startMinute, 800);
      expect(back.endMinute, 950);
      expect(back.room, isNull);
      expect(back.teacher, isNull);
      expect(back.semesterStart, DateTime(2025, 1, 6));
      expect(back.semesterEnd, DateTime(2025, 1, 31));
      expect(back.eventId, 'evt-9');
      expect(back.calendarId, 'uni-1');
      expect(back.eventMissing, isTrue);
      expect(back.hasEvent, isFalse);
    });

    test('tryParse tolerates garbage', () {
      expect(ClassSchedule.tryParse(null), isNull);
      expect(ClassSchedule.tryParse('nope'), isNull);
      expect(ClassSchedule.tryParse(const {'id': 'x'}), isNull);
      expect(
        ClassSchedule.tryParse(const {
          'id': 'x',
          'name': 'N',
          'weekdays': <int>[],
          'startMinute': 0,
          'endMinute': 30,
          'semesterStart': 'not-a-date',
          'semesterEnd': '2025-01-31',
        }),
        isNull,
      );
      // Out-of-range weekdays are filtered, in-range kept.
      final parsed = ClassSchedule.tryParse(const {
        'id': 'x',
        'name': 'N',
        'weekdays': [0, 3, 9, 7],
        'startMinute': 60,
        'endMinute': 120,
        'semesterStart': '2025-01-06',
        'semesterEnd': '2025-01-31',
      })!;
      expect(parsed.weekdays, [3, 7]);
    });

    test('isoDate/parseIsoDate round-trip a local day', () {
      final day = DateTime(2025, 3, 9);
      expect(ClassSchedule.isoDate(day), '2025-03-09');
      expect(ClassSchedule.parseIsoDate('2025-03-09'), day);
      expect(ClassSchedule.parseIsoDate('garbage'), isNull);
    });
  });
}
