# Phase 5 Report — Plan → Calendar

## TL;DR
Phase 5 (device calendar + class timetable) is complete. Plan is now three
segments — Timeline · Calendar · To-Do — via the shared `SegmentPager`.
Events come from the Android calendar provider through
`device_calendar_plus` 0.8.1 (0.12.x needs Flutter 3.44; the toolchain is
pinned at 3.41.9). Everything is off by default: the feature only touches
the calendar after the user enables it in Settings → Streak+ → Calendar
and grants READ/WRITE_CALENDAR. No Google sign-in, no Google API keys —
Google Calendar syncs through the device provider. Class timetables write
ONE weekly RRULE event per class into a user-picked writable "Uni"
calendar; the class↔event mapping lives in Hive and rides backup + folder
sync.

## Commits (oldest → newest)
- `1bd6949` docs(plus): phase-calendar spec — Plan → Calendar, device calendar provider
- `995e333` plus: READ_CALENDAR + WRITE_CALENDAR permissions for phase-calendar
- `080a839` plus: calendar data contract — repository interface, ClassSchedule, fake
- `c2a4b0a` feat(plus): calendar data layer — device repository, controller, storage, sync
- `0b9face` feat(plus): Plan calendar UI — month segment, event editor, timetable, settings

## What was built

### Pre-work (orchestrator)
1. `docs/plus/phase-calendar.md` spec + ROADMAP Phase 5 entry.
2. `READ_CALENDAR` + `WRITE_CALENDAR` in `AndroidManifest.xml`, own commit.
3. `device_calendar_plus: ^0.8.1` (0.12 needs newer Flutter; pinned per
   toolchain rule) + ~40 `plus_cal_*`/`plus_calendar_*` strings in
   `app_en.arb` only.
4. Data contract committed first: `CalendarRepository` interface +
   `CalendarException`/`CalendarFailureKind`, `ClassSchedule` model
   (weekdays, times, room/teacher, semester start/end, eventId,
   calendarId, `eventMissing`, RRULE helpers, `tryParse`/`isValid`/
   `toMap`), and `test/plus/calendar_fakes.dart`
   (`FakeCalendarRepository`) so all tests run with no device calendar.

### Lane N — data/state/storage (`c2a4b0a`)
- `device_calendar_repository.dart`: thin adapter over
  `DeviceCalendar.instance`; every plugin error maps onto the small
  `CalendarFailureKind` set; `ArgumentError`/`StateError` pass through.
- `calendar_day.dart`: `eventsForDay` — timed events overlap the half-open
  local day window; all-day events match their floating Y/M/D (never
  shift days).
- `calendar_controller.dart` (`ChangeNotifier`, provider in `main.dart`):
  - `setEnabled` asks permission first; `enabled` persists only on
    granted. Empty `selectedCalendarIds` = show ALL calendars.
  - `loadEvents(start,end)` caches the visible range; failures land in
    `eventsError`, never throw.
  - `saveEvent`/`deleteEvent` — create/edit occurrence or series;
    notes/location use null=leave / empty=clear / value=set patches.
  - `saveClass`/`deleteClass`/`recreateClassEvent`/`checkClassEvents` —
    weekly RRULE event lifecycle; `checkClassEvents` heals the
    `eventMissing` flag when a class event is deleted in Google Calendar
    and offers recreate in the UI.
- `LocalStore`: `plus_calendar_settings` (singleton map with
  `updatedAt` for last-writer-wins sync) + `plus_class_schedules` (per
  class id); registered in init, `_followMove`, `wipeContent`, factory
  reset.
- `backup_service.dart`: `plusCalendarSettings` + `plusClassSchedules`
  payload keys; `folder_sync.dart`: per-id class merge + settings
  last-writer-wins on `updatedAt`; `_remove` handles both.
- `habits_controller._applyBackup` + `SettingsActions.importBackup`:
  restored on import (replace wipes first; merge skips known ids).
  `CalendarController.reloadFromStore()` after import.
- Tests: `class_schedule_test` (20), `calendar_controller_test` (30),
  `backup_roundtrip_calendar_test` (5) — all via `useEmptyStore()` +
  `FakeCalendarRepository`.

### Lane U — UI (`0b9face`)
- `calendar_settings_page.dart`: enable toggle → permission flow with
  inline denied state + open-settings retry; "Show events from"
  multi-select checklist (hidden/readOnly calendars selectable);
  "Timetable calendar" picker listing writable Google calendars
  (`writableGoogleCalendars` helper: non-readOnly, non-hidden,
  Google-matched, fallback all writable) with the "create Uni once in
  Google Calendar" hint; row → `TimetablePage`.
- `calendar_month_page.dart`: month grid honoring `weekStart`, today
  highlight, ≤3 calendar-coloured dots (`eventAccentColor`), day bottom
  sheet (events + due habits + New event), disabled/permission/error
  states with retry, month toolbar with timetable shortcut.
- `event_editor_page.dart`: title, writable-calendar dropdown, all-day
  switch (exclusive next-midnight end), date/time pickers, location,
  notes, delete with confirm.
- `timetable_page.dart`: class cards, `_ClassEditorSheet`,
  `eventMissing` → recreate button, empty-state hint.
- `plan_page.dart`: 3 segments via shared `SegmentedSelector` +
  `SegmentPager`; Calendar always present; old single-page fallbacks
  preserved.
- `day_timeline_page.dart`: calendar events inline with habits/meal
  slots at their times, calendar-coloured, tap → event editor.
- Settings → Streak+ → Calendar rows in all three styles.
- `calendar_widgets_test.dart` (6 widget tests); `segment_swipe_test`
  updated for the third segment.

### Integrator fixes
- `_applyBackup` restore path + post-import `reloadFromStore()` (was a
  gap: backup parsed but never applied on restore).
- Enable-while-visible fix: `CalendarMonthPage` and `DayTimelinePage`
  now trigger their first event load when the feature flips on while the
  segment is alive (initState alone missed the transition).
- `segment_swipe_test` updated: Plan is Timeline(0) · Calendar(1) ·
  To-Do(2).

## ASSUMPTIONS
- Empty calendar selection means "show all calendars" (documented in the
  controller); there is no explicit "show none" state.
- With To-Do disabled, Plan shows Timeline · Calendar (2 segments) —
  Calendar must stay reachable; with planning disabled but To-Do on it
  shows Calendar · To-Do. The Calendar segment is never hidden.
- `updateRecurring`/`deleteRecurring` are called with the series eventId
  + `EventSpan.allEvents`; the plugin accepts either id form for
  all-events operations. Verified against the fake; device checklist
  covers the real provider.
- Timed events are stored as instants (UTC-safe); all-day events are
  floating local dates with exclusive next-midnight end — they never
  shift days (tested in `calendar_day`/`class_schedule` tests).
- Folder-sync settings merge is last-writer-wins on the `updatedAt`
  stamp the controller writes; class records merge per id.
- `android/build/` added to `.gitignore` (plugin gradle reports).

## BLOCKED
- None.

## Device checklist (owner)
1. Settings → Streak+ → Calendar → enable → grant calendar permission.
2. Create a "Uni" calendar once in Google Calendar (app only lists
   existing writable calendars — it cannot create one).
3. Pick the Uni calendar in "Timetable calendar".
4. Add a class (name, weekday, time, room) → check the weekly event
   appears in Google Calendar and ends at semester end.
5. Edit the class → event updates; delete the event in Google Calendar
   → timetable flags it missing with a recreate button.
6. Plan → Calendar month: dots on event days; tap a day → events +
   habits; add/edit/delete an event → syncs to Google Calendar.
7. Timeline: events appear inline at their times with calendar colours.
8. Deny/revoke permission → empty state with re-grant button, no crash.

## Verification
- `flutter analyze` → `No issues found! (ran in 13.0s)`
- `flutter test` → `+996 ~6 -1: Some tests failed.` — the single
  failure was `duplicate_habit_test` ("A FocusManager was used after
  being disposed", thrown after the test completed — the same
  focus-timing flake class seen in earlier phases). It passes in
  isolation (`flutter test test/duplicate_habit_test.dart` → all 6
  pass). The 6 skips are the pre-existing DST/environment skips.
- Release APKs built (`--split-per-abi`); `adb install -r
  app-arm64-v8a-release.apk` on the phone → **Success**
  (`adb-RZ8W40GBDSA-9WxFDU._adb-tls-connect._tcp`).
- Pushed `main`, tagged `plus-phase-calendar`.
