# Phase 1 — Profile & weight (Fuel tab)

Scope per `docs/plus/ROADMAP.md` and FLIGHTDECK `docs/PLAN.md` §2.1–2.4.
Ships inside the Fuel tab: **Weight** and **Goals** (profile + targets)
segments. Nutrition/Training/Progress segments arrive in later phases — do
not scaffold them beyond hiding unimplemented segments.

Data rules (AGENTS.md + PLAN §8): every record stores its own `localDate`
(YYYY-MM-DD, user's timezone at logging time); snapshots not needed yet;
targets are append-only with an effective date; the app suggests, the user
confirms; estimates are always labelled as estimates; no medical claims.

## Feature layout

`lib/features/fuel/` (owned by Lane D for UI, Lane C for data/state):

```
lib/features/fuel/
  data/
    weight_entry.dart        model + toMap/fromMap
    nutrition_target.dart    model + toMap/fromMap
    profile.dart             model + toMap/fromMap
    metabolism.dart          pure BMR/TDEE + suggested-target calc
    weight_stats.dart        pure: daily representative weights, 7-day avg,
                             chart series (last N days)
  state/
    fuel_controller.dart     ChangeNotifier: profile, weights, targets;
                             loads from LocalStore, exposes mutations
  pages/
    fuel_page.dart           segment shell (Weight | Goals)
    weight_page.dart         log/list/trend chart/unit toggle
    goals_page.dart          profile editor + targets + estimate card
  widgets/                   shared bits (stat cards, entry tiles)
```

## Data model (Lane C owns `data/`, `state/`, `local_store.dart`, backup/sync)

### Hive boxes (registered in `LocalStore.init`, added to `_followMove`,
`wipeContent`, `wipeEverything`)

- `plus_profile` — single record, key `'profile'`, JSON map:
  `{sex: 'male'|'female', birthDate: 'YYYY-MM-DD'|null, heightCm: double,
    activityKey: 'sedentary'|'light'|'moderate'|'very'|'extra',
    targetWeightKg: double|null, weightUnit: 'kg'|'lb', updatedAt: ms}`
  Missing box/record = no profile yet (not an error).
- `plus_weights` — one record per weigh-in, key = entry id (uuid-ish,
  follow `Todo`/`FocusSession` id style), JSON:
  `{id, localDate: 'YYYY-MM-DD', weightKg: double, note: string,
   createdAt: ms, updatedAt: ms}`. Multiple entries per `localDate` allowed;
  trends use the **daily representative weight** (mean of that day's entries,
  PLAN §2.3). Store kg always; display converts to lb when `weightUnit == 'lb'`
  (1 kg = 2.20462 lb, round display to 0.1).
- `plus_targets` — append-only nutrition targets, key = id, JSON:
  `{id, effectiveFrom: 'YYYY-MM-DD', calories: int, proteinG: int,
   carbsG: int, fatG: int, createdAt: ms}`. **Never edited or deleted** in
  Phase 1 (deletion can come later; if implemented it must go through
  `_removed` sync stamps). Resolution for a date = row with the latest
  `effectiveFrom <= date` (tie → latest `createdAt`).

### LocalStore API (mirror the todos/focus pattern exactly)

`readPlusProfile/writePlusProfile`, `readWeightEntries/weightEntry/
writeWeightEntry/removeWeightEntry(s)`, `readNutritionTargets/
nutritionTarget/writeNutritionTarget`. Every write goes through `_touch`
(changes) and deletes through `_removed`, same as todos — folder sync and
backup depend on it. `weightUnit` also lives inside the profile record; do
**not** add a separate setting key (keeps backup simple).

### Controllers

`FuelController extends ChangeNotifier` in `state/`: loads all three stores,
exposes `profile`, `weights` (sorted), `targets`, derived getters
(`latestWeight`, `average7d`, `chartSeries`, `currentTargetFor(date)`,
`metabolism` estimate when profile complete). Mutations write through
LocalStore then `notifyListeners()`. Register in `main.dart`/provider tree
next to the other controllers (check `streak_app.dart`/`main.dart` for the
`MultiProvider` list — that file is shared; keep the edit minimal and mark
`// plus:`).

### Metabolism calc (`data/metabolism.dart`, pure, unit-tested)

Mifflin-St Jeor (PLAN §2.1):

```
Male BMR   = 10·kg + 6.25·cm − 5·age + 5
Female BMR = 10·kg + 6.25·cm − 5·age − 161
TDEE       = BMR · activityMultiplier
```

Activity multipliers: sedentary 1.2, light 1.375, moderate 1.55, very 1.725,
extra 1.9. Age derived from `birthDate` at calculation time (whole years).

Suggested targets (labelled estimate, user confirms before saving):
calories = TDEE rounded to nearest 50; protein = 1.75 g/kg rounded;
fat = 25% of calories ÷ 9 g rounded; carbs = remaining kcal ÷ 4 g rounded.
Return a `SuggestedTargets` value object; never auto-save.

Reference check (must be a unit test): male, 52 kg, 168 cm, age 22 →
BMR 1465, TDEE(1.2) = 1758.

### Weight stats (`data/weight_stats.dart`, pure, unit-tested)

- `dailyRepresentativeWeights(entries)` → `Map<localDate, meanKg>`.
- `averageForLastDays(dailyReps, days, {from})` → mean over trailing
  `days`-day window **ending today** counting only days that have a rep
  (unlogged days are skipped, not zero — AGENTS data rule). 7-day average
  uses `days: 7`.
- `chartSeries(dailyReps, {days: 90})` → list of `(day, kg)` for the last N
  days including only days with data (fl_chart needs gaps handled — return
  spots only for present days; the UI may add a connecting line).
- Unit conversion helpers `kgToLb`/`lbToKg` with display rounding.

## Backup & folder sync (Lane C owns `backup_service.dart`,
`backup_archive.dart`, `folder_sync.dart` if needed)

- `_payload` gains `plusProfile`, `weightEntries`, `nutritionTargets` keys;
  `BackupData` gains the three lists; `parse` collects them tolerantly
  (absent keys = empty, old backups still import).
- `_take`/import path writes them through the new LocalStore methods so
  change stamps merge correctly. Profile is a singleton — last-writer-wins
  by `updatedAt` is acceptable; document the choice.
- `isEmpty`/`_hasContent` updated so a backup containing only plus data is
  not treated as empty (check how upstream treats todos-only backups and
  mirror it).
- Folder sync (`folder_sync.dart`): include the new record types in pull/
  merge and `_remove` id resolution, mirroring todos.
- Round-trip test: `test/plus/backup_roundtrip_plus_test.dart` — seed profile,
  weights (incl. two entries same day), targets; export payload → parse →
  verify every field survives; also verify an old-format payload (no plus
  keys) still parses.

## UI (Lane D owns `features/fuel/**` UI files — starts after Lane C commits)

All strings from the orchestrator's `plus_*` keys only. Must render correctly
in classic, express and minimal styles — reuse `core/express`, `core/minimal`,
`core/widgets` kits; no new colour/size constants outside theme tokens.

### `fuel_page.dart`

Segmented shell, two segments: **Weight** (`plus_fuel_weight_segment`) and
**Goals** (`plus_fuel_goals_segment`). Use the same slim-segment pattern as
`PlanPage` (or a style-appropriate equivalent). Only implemented segments
show; later phases append.

### Weight page

- Header stats: latest weight, **7-day average** (`plus_weight_avg_7d`),
  unit badge.
- "Log weight" (`plus_weight_add`) opens an editor: value field ( honours
  `weightUnit`, converts to kg on save), date (default today, `localDate`),
  optional note. Validation `plus_weight_invalid`. Edit/delete existing
  entries (delete confirms `plus_weight_delete_confirm`).
- Weigh-in guidance text `plus_weight_guide` shown on the log sheet (PLAN
  §2.3 procedure).
- Trend chart (`fl_chart`, already a dependency): daily representative
  weights, last 90 days, with the 7-day average as a second line or dots.
  Empty state `plus_weight_empty_title`/`_sub`.
- Unit toggle kg/lb (`plus_weight_unit`) switches display + input unit.

### Goals page

- **Profile** section: sex (`plus_sex_male`/`_female`), birth date
  (`plus_birth_date`, yields `plus_age`), height cm (`plus_height`),
  activity level picker (`plus_activity_*`), optional target weight
  (`plus_goal_weight`). Edit via a form page/sheet; save →
  `plus_profile_saved`.
- **Estimate** card (visible when profile complete): BMR (`plus_bmr`),
  TDEE/maintenance (`plus_tdee`), inputs recap, disclaimer
  `plus_estimate_note` ("estimate, not a measurement"), button
  `plus_estimate_use` = "Use as new targets" → opens target editor prefilled
  with the suggestion; user picks `effectiveFrom` (default tomorrow? default
  today — log assumption) and confirms → appends a `plus_targets` row
  (`plus_targets_saved`).
- **Targets** section: current resolved target for today (kcal/protein/carbs/
  fat with `plus_kcal`/`plus_grams`), plus history list of past target rows
  with `effectiveFrom` (`plus_targets_history`). "Add targets"
  (`plus_targets_add`) for manual entry.

## Tests required (Lane C)

- `test/plus/metabolism_test.dart` — both formulas, activity multipliers,
  the PLAN §2.1 reference values, age-from-birthDate edge (birthday today).
- `test/plus/weight_stats_test.dart` — daily representative mean, unlogged
  days skipped not zeroed, 7-day window boundaries, kg/lb round-trip.
- `test/plus/targets_test.dart` — append-only resolution across effective
  dates, tie-break, future-dated rows invisible.
- `test/plus/backup_roundtrip_plus_test.dart` — as above.
- Model serialization round-trips (toMap→fromMap) for all three models.

## File ownership (Phase 1)

| Lane | Files |
|---|---|
| C data | `lib/features/fuel/data/**`, `lib/features/fuel/state/**`, `lib/core/database/local_store.dart`, `lib/services/backup_service.dart`, `lib/services/backup_archive.dart`, `lib/services/folder_sync.dart`, `test/plus/**` (except smoke), provider registration line in `main.dart`/`streak_app.dart` |
| D UI | `lib/features/fuel/pages/**`, `lib/features/fuel/widgets/**`, `lib/features/fuel/data/metabolism.dart` UI-facing helpers only if C exposes them (prefer C owns all of `data/`) |
| orchestrator | `lib/l10n/app_en.arb` (all `plus_*` keys), integration fixes |

Interface contract: Lane C commits models/controllers first; Lane D codes
against `FuelController`'s public API exactly as specced above and may add
small `// plus:` glue in `fuel_page.dart` only. If D needs a controller
change, it reports to the orchestrator — it does not edit `state/`.

## Acceptance

- Profile editable; estimates labelled; nothing auto-applies.
- Weight log with kg/lb; 7-day average and trend chart correct per
  `weight_stats.dart` semantics; `localDate` stored at entry time.
- Targets append-only; resolution correct for historical dates.
- New boxes survive backup export/import AND folder sync with round-trip
  tests; old backups still import.
- `flutter analyze` clean; `flutter test` green; release APK builds.
