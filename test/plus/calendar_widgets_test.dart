import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/calendar/pages/calendar_month_page.dart';
import 'package:streak/features/calendar/pages/calendar_settings_page.dart';
import 'package:streak/features/calendar/pages/event_editor_page.dart';
import 'package:streak/features/calendar/pages/timetable_page.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';

import '../plus/calendar_fakes.dart';
import '../support/app_harness.dart';

// plus: phase-calendar — widget tests for the calendar UI. The real
// CalendarController is provided by Lane N; these tests construct it with a
// FakeCalendarRepository (contract: CalendarController({repository})).

Calendar makeCalendar({
  required String id,
  required String name,
  String? colorHex = '#7C5CFF',
  bool readOnly = false,
  String? accountName,
  String? accountType,
  bool hidden = false,
}) =>
    Calendar(
      id: id,
      name: name,
      colorHex: colorHex,
      readOnly: readOnly,
      accountName: accountName,
      accountType: accountType,
      hidden: hidden,
    );

Widget wrapWithController(
  Widget child,
  CalendarController controller,
) =>
    ChangeNotifierProvider<CalendarController>.value(
      value: controller,
      child: child,
    );

void main() {
  useEmptyStore();

  group('CalendarSettingsPage', () {
    testWidgets('renders the disabled state without a controller',
        (tester) async {
      await pumpScreen(tester, const CalendarSettingsPage());
      expect(find.text('Calendar in Plan'), findsOneWidget);
      expect(
        find.textContaining('Google Calendar syncs there automatically'),
        findsOneWidget,
      );
    });

    testWidgets('shows calendar checklist and uni picker when enabled',
        (tester) async {
      final repo = FakeCalendarRepository(
        calendars: [
          makeCalendar(
            id: 'g1',
            name: 'Personal',
            accountName: 'me@gmail.com',
            accountType: 'com.google',
          ),
          makeCalendar(
            id: 'g2',
            name: 'Uni',
            accountName: 'me@gmail.com',
            accountType: 'com.google',
          ),
          makeCalendar(id: 'ro', name: 'Birthdays', readOnly: true),
          makeCalendar(id: 'h', name: 'Hidden', hidden: true),
        ],
      );
      final controller = CalendarController(repository: repo);
      await tester.runAsync(() async {
        await controller.setEnabled(true);
        await controller.setUniCalendar('g2');
      });
      await pumpScreen(
        tester,
        wrapWithController(const CalendarSettingsPage(), controller),
      );

      expect(find.text('Show events from'), findsOneWidget);
      expect(find.text('Personal'), findsOneWidget);
      expect(find.text('Uni'), findsWidgets);
      // Read-only calendars stay selectable (they are readable); hidden ones
      // are excluded everywhere.
      expect(find.text('Birthdays'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
    });

    testWidgets('shows the permission prompt after a denied enable',
        (tester) async {
      final repo = FakeCalendarRepository(
        permission: CalendarPermissionStatus.notDetermined,
      );
      final controller = CalendarController(repository: repo);
      await pumpScreen(
        tester,
        wrapWithController(const CalendarSettingsPage(), controller),
      );

      // Flip the enable switch — the fake never grants, so the controller
      // stays disabled and the page surfaces the permission prompt inline.
      // setEnabled persists via Hive, which needs the real event loop.
      await tester.tap(find.byType(Switch));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Calendar access is needed to show events.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('CalendarMonthPage', () {
    testWidgets('shows the disabled explainer without a controller',
        (tester) async {
      await pumpScreen(tester, const CalendarMonthPage());
      expect(find.textContaining('Google Calendar syncs there'), findsOneWidget);
    });

    testWidgets('day sheet lists the tapped day\'s events', (tester) async {
      final today = AppClock.today();
      final start = DateTime(today.year, today.month, today.day, 9);
      final repo = FakeCalendarRepository(
        calendars: [
          makeCalendar(id: 'g1', name: 'Personal', accountType: 'com.google'),
        ],
        events: [
          FakeCalendarRepository.event(
            eventId: 'e1',
            calendarId: 'g1',
            title: 'Team standup',
            startDate: start,
            endDate: start.add(const Duration(hours: 1)),
            location: 'Room 4',
          ),
        ],
      );
      final controller = CalendarController(repository: repo);
      await tester.runAsync(() async {
        await controller.setEnabled(true);
        await controller.loadEvents(
          DateTime(today.year, today.month, 1),
          DateTime(today.year, today.month + 1, 1),
        );
      });
      await pumpScreen(
        tester,
        wrapWithController(const CalendarMonthPage(), controller),
      );

      // Tap today's cell in the grid.
      await tester.tap(find.text('${today.day}').first);
      await tester.pumpAndSettle();
      expect(find.text('Team standup'), findsOneWidget);
      expect(find.textContaining('Room 4'), findsOneWidget);
    });
  });

  group('EventEditorPage', () {
    testWidgets('requires a title before saving', (tester) async {
      final repo = FakeCalendarRepository(
        calendars: [
          makeCalendar(id: 'g1', name: 'Personal', accountType: 'com.google'),
        ],
      );
      final controller = CalendarController(repository: repo);
      await tester.runAsync(() async {
        await controller.setEnabled(true);
      });
      await pumpScreen(
        tester,
        wrapWithController(const EventEditorPage(), controller),
      );

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a name.'), findsOneWidget);
    });
  });

  group('TimetablePage', () {
    testWidgets('empty state without a Uni calendar', (tester) async {
      final repo = FakeCalendarRepository();
      final controller = CalendarController(repository: repo);
      await tester.runAsync(() async {
        await controller.setEnabled(true);
      });
      await pumpScreen(
        tester,
        wrapWithController(const TimetablePage(), controller),
      );
      expect(
        find.textContaining('Pick the calendar that holds your classes'),
        findsOneWidget,
      );
      expect(find.text('No classes yet'), findsNothing);
    });

    // plus: discovered classes — the timetable reads the chosen calendar
    // for its semester window and groups events into classes.
    Future<CalendarController> timetableController(
      WidgetTester tester,
      FakeCalendarRepository repo,
    ) async {
      final controller = CalendarController(repository: repo);
      await tester.runAsync(() async {
        await controller.setEnabled(true);
        await controller.setUniCalendar('uni');
        await controller.loadTimetable(today: DateTime(2025, 6, 9));
      });
      return controller;
    }

    FakeCalendarRepository uniRepo({bool readOnly = false}) =>
        FakeCalendarRepository(
          calendars: [
            makeCalendar(
              id: 'uni',
              name: 'Herald',
              readOnly: readOnly,
              accountName: 'me@gmail.com',
              accountType: 'com.google',
            ),
          ],
          events: [
            FakeCalendarRepository.event(
              eventId: 'series-1',
              instanceId: 'series-1@1',
              calendarId: 'uni',
              title: 'Linear Algebra',
              startDate: DateTime(2025, 6, 9, 9),
              endDate: DateTime(2025, 6, 9, 10, 30),
              isRecurring: true,
              recurrenceRule: WeeklyRecurrence(
                daysOfWeek: const [DayOfWeek.monday, DayOfWeek.wednesday],
                end: UntilEnd(DateTime(2025, 12, 31)),
              ),
              location: 'LH-201',
            ),
          ],
        );

    testWidgets('shows a discovered recurring class and can hide it',
        (tester) async {
      final controller =
          await timetableController(tester, uniRepo());
      await pumpScreen(
        tester,
        wrapWithController(const TimetablePage(), controller),
      );
      await tester.pumpAndSettle();

      expect(find.text('Linear Algebra'), findsOneWidget);
      expect(find.text('From your calendar'), findsOneWidget);
      expect(find.text('LH-201'), findsOneWidget);
      expect(find.text('Add class'), findsWidgets);

      await tester.tap(find.text('Hide'));
      await tester.pumpAndSettle();
      expect(find.text('Linear Algebra'), findsNothing);
      expect(find.textContaining('Hidden classes'), findsOneWidget);
    });

    testWidgets('read-only calendar shows a banner and no add button',
        (tester) async {
      final controller =
          await timetableController(tester, uniRepo(readOnly: true));
      await pumpScreen(
        tester,
        wrapWithController(const TimetablePage(), controller),
      );
      await tester.pumpAndSettle();

      expect(find.text('Linear Algebra'), findsOneWidget);
      expect(
        find.textContaining("can't be added"),
        findsWidgets,
      );
      expect(find.text('Add class'), findsNothing);
    });

    testWidgets('empty state names the calendar, range and sync hint',
        (tester) async {
      final repo = FakeCalendarRepository(
        calendars: [
          makeCalendar(
            id: 'uni',
            name: 'Herald',
            accountName: 'me@gmail.com',
            accountType: 'com.google',
          ),
        ],
      );
      final controller = await timetableController(tester, repo);
      await pumpScreen(
        tester,
        wrapWithController(const TimetablePage(), controller),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('No classes found in Herald'), findsOneWidget);
      expect(find.textContaining('Sync on'), findsOneWidget);
    });
  });
}
