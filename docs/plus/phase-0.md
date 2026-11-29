# Phase 0 — Foundation

Scope per `docs/plus/ROADMAP.md`: new navigation shell, About-screen attribution,
Plus settings section, `lib/services/plus/` + `test/plus/` scaffolding.
No new user data yet (that is Phase 1). No INTERNET permission.

## Navigation (decided in ROADMAP)

Bottom bar / rail tabs, in this order:

1. **Today** — unchanged Streak home.
2. **Plan** — Streak's Plan timeline and To-Do merged as **two segments**
   (see below). Shown when `planningEnabled || todosEnabled`; hidden otherwise.
3. **Fuel** — new tab, flame icon. Phase 0 ships only an empty-state page
   (`lib/features/fuel/pages/fuel_page.dart`, owned by the orchestrator until
   Phase 1 Lane D fills it). Label `plus_fuel` = "Fuel".
4. **Insights** — Streak's existing Statistics page. Label `plus_insights` =
   "Insights". Page contents unchanged.

- **No Inbox tab** (Phase 6). Max 4 tabs.
- **Settings leaves the tab bar.** A gear button (Lucide `settings`) sits
  top-right and pushes `SettingsPage` via `AppNavigator.push`. Tooltip
  `plus_open_settings`. `HomeShell.showSettings()` must keep working: pop to
  the first route, then push `SettingsPage` instead of selecting a tab.
- `AppShortcut.settings` opens Settings the same way. Numbered tab shortcuts
  and next/previous-tab shortcuts map onto the new tab list.
- `// plus:` comments on every edit inside upstream files.

### Plan merge

`PlanPage` (new file `lib/app/plan_page.dart`) composes the two existing pages
as segments:

- A slim segmented control (labels `plus_plan_timeline` = "Timeline" and the
  existing `todos` string) sits at the top of the Plan body.
- Body is an `IndexedStack` of `DayTimelinePage()` and `TodosPage()`.
- Both child pages are full `Scaffold`s with their own per-style headers — do
  **not** edit them; the segment bar renders above the active page's own
  header. Keep the selected segment in memory (default Timeline); no new
  setting in Phase 0.
- The timeline already renders to-dos inline when `planTodos` is on — leave
  that behaviour untouched.
- If only one of `planningEnabled`/`todosEnabled` is on, show only that page
  and hide the segment bar.

### Minimal style caveat

In minimal style without a rail, `HomeShell` shows only `HomePage` (no tab
bar). The new tabs must still be reachable there through the home page's
existing shortcut buttons (`home_page.dart` ~lines 400-430): update them with
small `// plus:` edits so Plan opens `PlanPage`, Fuel opens `FuelPage`,
Insights opens `StatisticsPage`, and Settings keeps pushing `SettingsPage`.
`home_page.dart` is granted to Lane A for these navigation edits only.

## About attribution (Phase 0)

`lib/features/settings/pages/about_page.dart`: add a line
"Based on Streak by InlitX" (`plus_attribution`) under the app name/version,
visible in all three styles (the page already branches per style — cover all).

## Plus settings section (Phase 0)

A "Streak+" section/card at the top of Settings, in **all three** settings
pages (`settings_page.dart` classic, `express_settings_page.dart`,
`minimal_settings_page.dart`), matching each style's existing row widgets:

- Section label `plus_settings_section` = "Streak+",
  subtitle `plus_settings_section_sub` = "Body, fuel and coach".
- One `NavRow`: icon `LucideIcons.flame`, title `plus_fuel_row` = "Fuel & body",
  subtitle `plus_fuel_row_sub` = "Weight, targets and nutrition". It pops back
  to the first route and pushes `FuelPage` (`lib/features/fuel/pages/
  fuel_page.dart`) — Phase 1 may switch this to selecting the Fuel tab once
  the shell exposes a `showFuel()` entry point.
- No other rows in Phase 0; later phases append rows to this section.

## Scaffolding (Phase 0)

- `lib/services/plus/` — empty package marker file
  (`lib/services/plus/plus_services.dart` with a doc comment listing planned
  services: secure-key storage, coach client, inbox). No behaviour.
- `test/plus/` — directory with a trivial smoke test proving the harness works
  (`test/plus/smoke_test.dart` using `useEmptyStore()` from
  `test/support/app_harness.dart`).
- `lib/features/fuel/` skeleton: `pages/fuel_page.dart` (empty state using
  `AppEmptyState` + `plus_fuel_empty` strings) created by the orchestrator;
  Lane D owns it from Phase 1.

## Strings

All new strings are `plus_*` keys in `lib/l10n/app_en.arb`, added by the
orchestrator in the strings commit. Lanes must **not** edit `app_en.arb` or
any other `app_*.arb`; if a needed string is missing, report it and use the
closest existing key. Never rename/remove existing keys.

## File ownership (Phase 0)

| Lane | Files |
|---|---|
| A shell | `lib/app/**` (home_shell, new plan_page), `lib/features/habits/pages/home_page.dart` (nav shortcuts only, `// plus:`) |
| B misc | `lib/features/settings/pages/{about_page,settings_page,express_settings_page,minimal_settings_page}.dart`, `lib/services/plus/**`, `test/plus/smoke_test.dart` |
| — | `lib/features/fuel/pages/fuel_page.dart` stub: orchestrator |

## Acceptance

- `flutter analyze` clean, `flutter test` green.
- Tab bar shows Today · Plan · Fuel · Insights in classic and express;
  minimal/rail layouts expose the same destinations.
- Settings reachable via gear in every style; no Settings tab remains.
- About shows the attribution line.
- Backup/restore untouched (no new data in Phase 0).
