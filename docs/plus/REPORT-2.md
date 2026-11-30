# Phase 2 Report — Nutrition inside the Fuel tab

## TL;DR
Phase 2 is complete and green: `flutter analyze` reports no issues and
`flutter test` passes 768 tests (2 skipped, both DST-dependent — see below).
Release APKs built for all three ABIs. Nutrition lives as the first
segment of the Fuel tab: day view with macro progress vs Phase-1 targets,
meal-slot logging with immutable snapshots, water logging, mark-day-complete
with complete-day-only averages, a 54-food seeded library (incl. Nepali
staples) with versioned refresh, custom foods, recipes with live per-serving
preview, quick add, favourites/recent, and copy-meals with preview. Today
gains a "Calories left" card and the Plan timeline shows logged meals.

## Commits (oldest → newest)
- `23460e2` docs(plus): roadmap drops camera/barcode features to Later
- `b6b64df` fix(plus): Plan segment control matches Today's view switcher
- `f79f8d8` docs(plus): phase-2 nutrition spec
- `4509f9b` l10n(plus): phase-2 nutrition strings
- `382bd57` feat(plus): phase 2 nutrition data layer (Lane C + Lane S files)
- `f4709ed` feat(plus): seed food library with versioned refresh (Lane S)
- `586c1c8` feat(plus): phase 2 fuel nutrition UI (Lane D)
- `ddc90d4` feat(plus): calories-left Today card and Plan timeline meals (Lane T)

## What each lane did

### Pre-work (orchestrator)
1. `docs/plus/ROADMAP.md`: removed "local-only progress photos" (Phase 4) and
   "barcode lookup (Open Food Facts, opt-in)" (Phase 7); added a
   "Later (not planned)" section listing both.
2. Plan tab fix: extracted the Today view switcher into shared
   `lib/core/widgets/view_selector.dart`; `plan_page.dart` now uses it in all
   three styles (full-width, same height/shape as Today). New
   `test/plus/plan_segment_test.dart`. All edits marked `// plus:`.
3. `docs/plus/phase-2.md`: full spec written from FLIGHTDECK PLAN §4.4 +
   FEATURES-v1.1 (food library + seeds, meal logging with snapshots,
   unlogged ≠ zero, targets by effective date, water, recipes, quick add,
   favourites/recent, copy-meals, localDate on every record, input bounds).
4. ~80 `plus_*` nutrition strings added to `app_en.arb` by the orchestrator
   only (`4509f9b`).

### Lane C — data layer (`382bd57`)
- `lib/features/fuel/data/`: `food_item.dart`, `meal_entry.dart`,
  `recipe_math.dart`, `food_log_day.dart`, `water_entry.dart`.
- `lib/features/fuel/state/nutrition_controller.dart`: ChangeNotifier with
  day totals, meals-on-day, days-with-meals, copy-meals preview/confirm,
  quick add, water, mark/averages, food CRUD + favourite + reference count.
- `local_store.dart`: new boxes `plus_foods`, `plus_meals`,
  `plus_food_log_days`, `plus_water` with per-id read/write/remove;
  registered in `wipeContent`/`wipeEverything`.
- `backup_service.dart` + `folder_sync.dart`: all four new collections in
  `BackupData`, payload parse/serialize, and folder-sync merge per-id.
- `main.dart`: providers registered; `test/support/app_harness.dart` updated.
- Tests: `nutrition_models_test.dart`, `nutrition_controller_test.dart`,
  `recipe_math_test.dart`, `backup_roundtrip_nutrition_test.dart`.
- Lane C's subagent died mid-run; the orchestrator reviewed the partial
  diff, finished models/store/services wiring itself, wrote the test files,
  and got everything green before committing. (Subagent failure #1 — see
  BLOCKED.)

### Lane S — seeds (`f4709ed`, files also inside `382bd57`)
- `lib/features/fuel/data/seed_foods.dart`: `SeedFood`, `const seedFoods`
  (54 foods incl. dal, bhat/rice, roti, tarkari, momo, chowmein, sel roti,
  gundruk, chiura, ghee), `kSeedVersion = 1`, `applySeedFoods()`.
- Versioning: deterministic `seed_<key>` ids; refresh updates only rows
  with `!userModified` and an older `seedVersion`; preserves `isFavourite`
  and `createdAt`. Wired into `main.dart` `_startup` after
  `FolderSync.pull()` so a sync can never race a seed refresh.
- `test/plus/seed_foods_test.dart` (6 tests).

### Lane D — Fuel → Nutrition UI (`586c1c8`)
- `nutrition_page.dart`: day view — bounded prev/next chevrons + Today jump,
  kcal + P/C/F macro bars vs `FuelController.currentTargetFor(localDate)`,
  totals + "targets missing" hint + Open-goals link when no target, estimate
  note, 7-day complete-day averages, four meal slots in fixed order, water
  card (+250/+500/custom 1–5000 ml), mark-day-complete card, empty state.
  All logging disabled on future days.
- `add_food_sheet.dart`: 92% sheet — slot picker, search, Recent (≤8),
  Favourites with star toggle, all foods; tap → servings stepper
  (0.25–100) → `addMeal`; Quick-add (kcal required + optional P/C/F);
  Copy-meals flow with preview before confirm.
- `food_library_page.dart`: search + New food/New recipe; seed badge chip;
  edit/delete with `foodReferenceCount`-blocked dialog.
- `recipe_editor_page.dart`: name, servings yield (1–100), component rows
  with food picker + qty, live per-serving preview via `recipe_math`,
  validation errors.
- `widgets/nutrition_kit.dart`: shared formatting helpers + `NutritionMacroBar`.
- `fuel_page.dart`: Nutrition added as first segment (Nutrition · Weight ·
  Goals); `_segment = 0` now opens Nutrition.
- `test/plus/nutrition_page_test.dart` (5 tests).

### Lane T — integration (`ddc90d4`)
- `widgets/calories_left_card.dart`: `CaloriesLeftCard` with `full` and
  `compact` variants on `FuelCard` (native in all three styles).
- `home_page.dart` (`// plus:` edits only): full card as a 4th tile in the
  wide classic header row; compact card under `TodayProgress` in the narrow
  column (classic-narrow + minimal); compact card under `ExpressTodayHeader`
  for express.
- `day_timeline_page.dart` (`// plus:` edits only): "Meals" section after
  the habit rows showing the viewed day's `MealEntry`s; tap → Fuel page.
- `test/plus/nutrition_integration_test.dart` (9 tests).

## ASSUMPTIONS
- **Water does not link to an amount habit.** Phase-1 "amount" habits and
  nutrition water are separate concerns; water is logged in ml inside
  Nutrition only. Decided per spec's "decide and log" instruction.
- **Calories-left over-target shows the real negative** (e.g. `-300 kcal`)
  with a `consumed / target` note — clamping would hide the overage.
- **Goals has no route**, so "Open goals" from Nutrition pushes a private
  `_GoalsLinkPage` wrapping `GoalsPage` with the same 3-style scaffold.
- **Slot sections render only for slots that have meals** (fixed order
  preserved); an all-empty-slots header row had no suitable existing string.
- **Nutrition is now the Fuel tab's default segment** (spec: Nutrition
  first); Weight/Goals unchanged.
- **Backup archive needed no format change** — payload is generic; only
  `BackupData`/parse/serialize and folder-sync merge were extended.
- Fuel food/recipe editors live inside `pages/` per Lane D's file
  ownership; kept as sheets/pages consistent with sibling fuel pages.

## BLOCKED
- **Lane C subagent died mid-run** (first background subagent error this
  phase). Recovery per plan: orchestrator inspected the partial diff,
  verified it, completed the remaining work itself, and committed green.
  Lane S/D/T subagents all completed normally — no second failure.
- **Skipped tests (2)**: `dst_test.dart` skips when the machine's clock
  never changes (this Windows box); `test/widget_payload_test.dart` logs a
  pre-existing `LocaleDataException` warning for weekday labels — both
  pre-existing/environmental, unrelated to Phase 2.
- Pre-existing `HiveError: Box has already been closed` widget-sync
  warnings appear in some upstream tests; unrelated to Phase 2.

## Device test checklist
- [ ] Fuel tab opens on Nutrition; segment bar switches Nutrition/Weight/Goals in classic, express, minimal.
- [ ] Day view shows seed foods' meals after logging; macro bars match targets set in Goals.
- [ ] Add-food sheet: search, recent, favourites star, quick add, copy-meals preview→confirm onto another day.
- [ ] Food library: create/edit/delete custom food; delete blocked while referenced by meals/recipes.
- [ ] Recipe editor: add components, watch live per-serving preview, log a serving; edit recipe later and confirm past logs unchanged.
- [ ] Mark day complete; 7-day averages appear only for complete days.
- [ ] Water +250/+500/custom within 1–5000 ml; entries deletable.
- [ ] Today: "Calories left" card in wide/narrow/express headers; honest states with no target / nothing logged / over target.
- [ ] Plan timeline: logged meals section on the day; tap opens Fuel.
- [ ] Backup → restore round-trips foods/meals/water/day-complete; folder sync merges without clobbering edits.
- [ ] Seed refresh on second launch keeps a user-edited seed food's edits.

## Verification output (tails)

`flutter analyze`:
```
Analyzing streak-plus...
No issues found! (ran in 9.4s)
```

`flutter test`:
```
02:15 +768 ~2: All tests passed!
```
(768 passed, 2 skipped — DST/environment skips noted above.)

`flutter build apk --release --split-per-abi`:
```
√ Built build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk (41.5MB)
√ Built build\app\outputs\flutter-apk\app-arm64-v8a-release.apk (42.9MB)
√ Built build\app\outputs\flutter-apk\app-x86_64-release.apk (44.3MB)
```
Phone APK: `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`.
