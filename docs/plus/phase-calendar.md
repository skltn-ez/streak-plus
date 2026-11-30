# Phase: Plan → Calendar

Status: spec (pre-work). Builds on the navigation decision in ROADMAP.md:
Plan becomes **Timeline · Calendar · To-Do**.

## Goal

Show device-calendar events (Google Calendar already syncs to the Android
calendar provider — **no Google sign-in, no Google API keys**) inside Plan,
plus a class timetable that writes weekly recurring events into a chosen
"Uni" calendar.

## Plugin decision (ASSUMPTION, verified)

- `device_calendar_plus` — maintained federated plugin (Bullet, MIT) covering
  calendars, events, permissions and full RRULE recurrence.
- **Pinned to `^0.8.1`**: 0.12.0 requires Dart `^3.12.0` / Flutter `>=3.44.0`;
  our toolchain is pinned to Flutter 3.41.9 (Dart 3.9.x), same pattern as the
  `flutter_secure_storage` 9.2.4 pin. The Android impl (0.7.2) targets
  Java 11 / compileSdk 36 / minSdk 24 — compatible with our Java 11,
  minSdk 28, compileSdk 36. Verified in pub-cache sources.
- API used: `DeviceCalendar.instance` → `requestPermissions`,
  `hasPermissions`, `openAppSettings`, `listCalendars` (id, name, colorHex,
  readOnly, accountName, accountType, isPrimary, hidden),
  `listEvents(start, end, {calendarIds})` (half-open range, recurring series
  expanded to occurrences with `instanceId`), `getEvent`, `createEvent`
  (title, start/end, isAllDay, description, location, recurrenceRule),
  `updateEvent` (Patch<> fields), `deleteEvent`, `updateRecurring` /
  `deleteRecurring` (`EventSpan.allEvents`), `WeeklyRecurrence(daysOfWeek,
  end: UntilEnd(date))`, `DayOfWeek` enum. Errors: `DeviceCalendarException`
  with `DeviceCalendarError` codes; permission denied / not found / readOnly
  are runtime conditions, `ArgumentError`/`StateError` are programmer bugs.

## Permissions

- `READ_CALENDAR` + `WRITE_CALENDAR` in `AndroidManifest.xml`, **own commit**,
  marked `// plus:`. Nothing else requests them.
- Permission is requested **only** when the user flips the Calendar toggle in
  Settings → Streak+ → Calendar. Off by default; the rest of the app is
  unaffected. Revoked permission → empty states with a re-grant button
  (`openAppSettings`), never a crash.

## Architecture

New feature folder `lib/features/calendar/{data,state,pages,widgets}` —
keeps upstream merges clean; upstream edits limited to `plan_page.dart`,
`day_timeline_page.dart`, the three settings pages and `local_store.dart`,
all marked `// plus:`.

### Data layer (Lane N)

- `CalendarRepository` abstract + `DeviceCalendarRepository` (thin adapter
  over `DeviceCalendar.instance`; maps plugin exceptions to a small
  `CalendarFailure` kind set). All UI/tests go through the repository so a
  `FakeCalendarRepository` covers tests — no real device calendar in tests.
- `CalendarController` (ChangeNotifier, provider-registered like the other
  plus controllers): enabled flag, permission status, device calendars,
  selected calendar ids (persisted), Uni calendar id (persisted), cached
  events per visible range, class schedules, missing-event flags.
- `ClassSchedule` model + pure helpers: weekday set → `DayOfWeek` list,
  semester start/end (local `YYYY-MM-DD` day keys) → event
  `startDate`/`endDate` + `WeeklyRecurrence(end: UntilEnd(semesterEnd))`.
  Times are minutes-since-midnight in the **device zone**; all-day events
  stay floating dates (never UTC-shifted).
- Hive (via `LocalStore`, new boxes, backup + folder sync + round-trip
  test):
  - `plus_calendar_settings` — enabled, selectedCalendarIds, uniCalendarId.
  - `plus_class_schedules` — class records incl. `eventId` + `calendarId`
    (the class ↔ event mapping; per-id merge in folder sync like coach
    conversations).
- Timetable rules: one class = ONE weekly recurring event in the Uni
  calendar (RRULE `FREQ=WEEKLY;BYDAY=…;UNTIL=semesterEnd`). Editing a class
  → `updateRecurring(allEvents)`; deleting → `deleteRecurring(allEvents)`.
  If `getEvent(eventId)` returns null the class is flagged
  `eventMissing` and the UI offers "Recreate event".

### UI (Lane U)

- Settings → Streak+ → Calendar (new row in all three style pages):
  enable toggle; calendar multi-select (remembered by calendar id);
  "Uni" picker listing **writable Google calendars only**
  (`!readOnly`, account type/name indicating Google where visible) with
  copy explaining the Uni calendar must be created once in Google Calendar;
  "Class timetable" row → editor.
- `TimetablePage`: class list (name, days, time, room/teacher, semester),
  add/edit/delete with confirm; reachable from settings AND from the
  Calendar segment.
- Plan → three segments via shared `SegmentedSelector` + `SegmentPager`:
  **Timeline · Calendar · To-Do**.
- `CalendarMonthPage`: month grid with event dots (calendar colour),
  tap a day → bottom sheet with that day's events (from selected calendars)
  and that day's habits; FAB/entry to add an event; event editor (title,
  calendar, all-day or start–end, location, notes) writes through the
  repository to the device calendar.
- `DayTimelinePage`: events from selected calendars render inline at their
  times alongside habits/meal slots, tinted with the calendar colour; tap
  opens the event editor. All-day events show in the day header area, not
  at a time slot.
- Empty/error states: disabled → explainer; no permission → grant button;
  revoked → re-grant via app settings; read failure → retry. Never a crash.

### Strings

All keys `plus_cal_*` / `plus_calendar_*` in `app_en.arb` only (added in
the pre-work commit so lanes compile against them).

## Tests

- Pure: weekday→RRULE mapping, UNTIL = semester end, all-day date
  boundaries (start day inclusive, end exclusive), day-key parsing,
  minutes↔time-of-day, missing-event detection.
- Controller with `FakeCalendarRepository`: enable flow, calendar
  selection persistence, event CRUD, class→event create/update/delete,
  recreate-after-external-delete, permission-denied paths.
- Widget: settings page states (off/on/no-permission), month page dots +
  day sheet, event editor validation, timetable editor.
- Backup/folder-sync round-trip for both new boxes.

## Out of scope

- Google sign-in / Calendar API / API keys — device provider only.
- iOS (plugin supports it; we target Android per AGENTS.md toolchain).
- Attendees, reminders, native event modal (available but unused in v1).
- Editing events created outside Streak beyond our own editor.
