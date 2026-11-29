# REPORT-0-1 — Phase 0 (shell/nav, attribution, settings) + Phase 1 (Fuel tab)

## TL;DR

Phase 0 and Phase 1 of the Streak+ roadmap are built, integrated and green:
`flutter analyze` reports no issues and `flutter test` passes all 704 tests
(2 skipped). The app now has the new navigation — Today · Plan (day timeline +
to-dos as segments) · Fuel · Insights — with Settings moved to a gear button,
the "Based on Streak by InlitX" attribution on the About screen, a Streak+
settings section in all three styles, and a working Fuel tab: profile form,
BMR/TDEE estimates, kg/lb weight log with 7-day average and trend chart, and
append-only nutrition targets — all backed by Hive boxes that round-trip
through backup and folder sync.

## Commits (in order)

| Commit | What |
|---|---|
| `04136cf` | docs: phase-0.md and phase-1.md specs (written before any code) |
| `13dfc09` | l10n: all `plus_*` strings in `app_en.arb` |
| `b4bf95e` | FuelPage stub so Lane A could wire the tab |
| `37a4f18` | spec amendment: Fuel settings row opens FuelPage route |
| `4993358` | Lane B — attribution, Plus settings section, scaffolding |
| `e8cb2ab` | Lane C — Phase 1 data layer (models, Hive, controllers, backup) |
| `b6eeddc` | Lane A — new navigation shell |
| `1d159d1` | Lane D — Fuel tab UI |
| `ad0718e` | orchestrator integration fixes (tests + padding bug) |

## Which lane did what

- **Lane A (shell)** — `lib/app/home_shell.dart`, `lib/app/plan_page.dart`,
  `home_page.dart`: tabs are now Today / Plan / Fuel / Insights; the old
  To-Do tab merged into Plan as a `Timeline | To-Do` segment bar
  (`PlanPage`, in-memory segment choice); Settings left the tab bar for a
  floating gear (`_gear`/`_gearOverlay`, `HomeShell.showSettings()`); digit
  shortcuts renumbered 1–4; Insights keeps the lazy "count once opened"
  behaviour via `_visited`.
- **Lane B (misc Phase 0)** — About screen shows "Based on Streak by
  InlitX" (`about_page.dart`); new "Streak+" settings section in classic,
  minimal and express settings pages; `lib/services/plus/plus_services.dart`
  scaffold; `test/plus/smoke_test.dart`.
- **Lane C (data, Phase 1)** — `lib/features/fuel/data/`: `profile.dart`,
  `weight_entry.dart`, `nutrition_target.dart`, `metabolism.dart` (BMR/TDEE
  labelled estimates), `weight_stats.dart` (7-day average, trend),
  `fuel_dates.dart` (localDate rules); `state/fuel_controller.dart`;
  `local_store.dart` registrations; backup archive + `backup_service.dart` +
  `folder_sync.dart` coverage with round-trip tests
  (`test/plus/backup_roundtrip_plus_test.dart`) and unit tests for
  metabolism, models, targets, weight stats.
- **Lane D (Fuel UI)** — `fuel_page.dart` (segment bar Weight | Goals, all
  three design styles via upstream kits), `weight_page.dart` (log sheet,
  kg/lb, trend chart), `goals_page.dart` (append-only targets),
  `profile_form_page.dart`, `widgets/fuel_kit.dart`.
- **Orchestrator** — specs, all `plus_*` strings, FuelPage stub, diff review
  of every lane, three Lane-D bug fixes before commit (chart X-axis treated
  relative offsets as epochDay; snackbars fired on a deactivated sheet
  context after `pop()`; empty trend card when all weigh-ins >90 days old),
  and the integration fixes in `ad0718e`.

## ASSUMPTIONS

- BMR/TDEE are shown as **estimates** with the standard caveat wording; no
  medical claims anywhere (per FLIGHTDECK data rules).
- Weight is stored in the user's chosen unit (kg/lb) with entries keeping
  their own `localDate`; the 7-day average only counts logged days.
- Targets are append-only with an effective date; the UI never rewrites
  history.
- Plan's segment choice is in-memory only (resets to Timeline on restart) —
  closest to upstream's ephemeral tab behaviour.
- The gear overlay is offset `top padding + 68` in every layout so it clears
  page AppBars; it pushes `SettingsPage` as a route rather than a tab.
- Digit shortcuts were renumbered to match the new tab order (1 Today,
  2 Plan, 3 Fuel, 4 Insights); `,` still opens Settings.
- `FuelController` was added to `test/support/app_harness.dart` providers to
  mirror `main.dart` (test-infra change, not production).

## BLOCKED

Nothing blocked. Two flaky-looking `HiveError: Box has already been closed`
warnings still appear in `celebration_test`/`duplicate_habit_test` output but
the tests pass — pre-existing async teardown noise, not a regression.

## Device checklist (for the owner)

- [ ] Install `app-arm64-v8a-release.apk` beside original Streak (id
      `com.sira.streakplus`)
- [ ] New nav: Today / Plan / Fuel / Insights tabs; gear opens Settings
- [ ] Plan tab shows Timeline | To-Do segments (with to-dos enabled)
- [ ] Fuel tab: fill profile → BMR/TDEE estimates show; log weight in kg
      and lb; trend chart + 7-day average; set a target (append-only)
- [ ] Settings → About shows "Based on Streak by InlitX"
- [ ] Settings → Streak+ section present in classic, minimal and express
- [ ] Backup → restore round-trips Fuel data; folder sync includes it

## Verification

`flutter analyze` (last lines):

```
Analyzing streak-plus...
No issues found! (ran in 16.5s)
```

`flutter test` (last lines):

```
04:23 +703 ~2: C:/dev/streak-plus/test/todos_page_test.dart: inside a project the bar only offers that project tags
04:26 +704 ~2: C:/dev/streak-plus/test/unscheduled_day_test.dart: an already logged day does not warn again
04:26 +704 ~2: All tests passed!
```
