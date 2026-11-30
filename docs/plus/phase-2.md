# Phase 2 — Nutrition (Fuel tab)

Scope per `docs/plus/ROADMAP.md` and FLIGHTDECK `docs/PLAN.md` §4.4 +
`FEATURES-v1.1.md`. Ships a **Nutrition** segment in the Fuel tab
(`Fuel → Nutrition · Weight · Goals`; Training/Progress arrive later).

Data rules carried over (AGENTS.md + PLAN §8): every record stores its own
`localDate` ('YYYY-MM-DD' via `fuelDayKey`, user's timezone at logging time —
never derived later); logged items store a **snapshot** of the food values
they used; targets resolve per-date via the Phase 1 `plus_targets` rows;
unlogged ≠ zero — only days the user **marked complete** count toward
averages; the app suggests, the user confirms; numeric inputs are bounded;
nutrition values are estimates and the UI says so.

Recipes follow FEATURES-v1.1: a recipe is a food of `kind='recipe'` whose
per-serving macros are **computed on read** from its components — never
stored — so editing a recipe changes future logs only, never past meals.
Quick add creates a `kind='quick'` food row behind the scenes; history shows
it labelled "Quick add" and it is never pickable in the food picker.

## Feature layout

```
lib/features/fuel/
  data/
    food_item.dart            model + toMap/fromMap (kinds, seeds, recipe)
    meal_entry.dart           model + toMap/fromMap (snapshot fields)
    food_log_day.dart         model + toMap/fromMap (complete marks)
    water_entry.dart          model + toMap/fromMap
    recipe_math.dart          pure: per-serving recipe macros, day totals,
                              complete-day averages, recent-food list
    seed_foods.dart           Lane S: seed definitions + SEED_VERSION +
                              applySeedFoods(store) refresh logic
  state/
    nutrition_controller.dart ChangeNotifier: foods, meals, log days, water;
                              loads stores, exposes mutations + derived getters
  pages/
    nutrition_page.dart       day view: date nav, macro progress vs targets,
                              meal slots, water, mark-complete
    food_library_page.dart    browse/search/create/edit/delete foods+recipes
    add_food_sheet.dart       search + recent + favourites + quick add +
                              copy-meals entry point
    recipe_editor_page.dart   components + live per-serving preview
  widgets/                    shared bits (macro bars, meal tiles, qty stepper)
```

## Data model (Lane C owns `data/`, `state/`, `local_store.dart`,
backup/folder-sync services)

Four new Hive boxes, registered in `LocalStore.init`, added to
`_followMove`, `wipeContent`, `wipeEverything` — same pattern as Phase 1:

- `plus_foods` — key = food id, JSON:
  `{id, kind: 'standard'|'recipe'|'quick', name, servingDesc,
   kcal, proteinG, carbsG, fatG,        // per serving; carbs = TOTAL carbs
   isFavourite, seedKey|null, seedVersion, userModified,
   recipeServings|null,                 // kind='recipe' only, int ≥ 1
   components|null,                     // kind='recipe' only: ordered list
   createdAt, updatedAt}`
  `components` = `[{foodId, quantityServings, position}]`; component foods
  must be `kind='standard'` (no nested recipes, no quick foods). For
  `kind='recipe'` the macro fields are ignored (computed on read); for
  `kind='quick'` they hold the quick-add totals for one serving.
  `seedKey`/`seedVersion`/`userModified` implement PLAN §8.3: an app update
  may refresh a seed row only when `userModified == false`; user foods have
  `seedKey == null` and are never touched by seed refresh.
- `plus_meals` — key = meal id, JSON (one row per logged item):
  `{id, localDate, slot: 'breakfast'|'lunch'|'dinner'|'snacks',
   foodId, kind,                          // kind snapshot for "Quick add"
   foodName, servingDesc,                 // display snapshots
   quantityServings,                      // double, (0, 100]
   caloriesKcal, proteinG, carbsG, fatG,  // TOTALS for quantityServings
   createdAt, updatedAt}`
  The macro fields are the snapshot — editing/deleting the food later never
  changes them. `quantityServings` multiplies the food's per-serving values
  at log time; recipes contribute their computed per-serving values.
- `plus_food_log_days` — key = `localDate`, JSON `{localDate, markedAt}`.
  Presence = that day is marked complete; unmarking deletes the row through
  `_removed` so folder sync propagates it. Only `markedAt` rows count toward
  averages.
- `plus_water` — key = entry id, JSON `{id, localDate, amountMl, createdAt,
  updatedAt}`. `amountMl` int, 1–5000 per entry; a day may have several.

### Bounds (enforced in models' `fromMap` and controller mutations)

- name 1–80 chars (trimmed), servingDesc ≤ 40 chars.
- per-serving kcal 0–2000, proteinG/carbsG/fatG 0–500 each.
- quantityServings (0, 100]; recipeServings int 1–100; component
  quantityServings (0, 100].
- water amountMl 1–5000.
- `localDate` must pass `isFuelDayKey` and be **≤ today** for meals and
  water (no future logging); food library records have no date.

### LocalStore API (mirror Phase 1 exactly)

`readFoods/food/writeFood(s)/removeFood(s)`,
`readMeals/meal/writeMeal(s)/removeMeal(s)`,
`readFoodLogDays/foodLogDay/writeFoodLogDay/removeFoodLogDay(s)`,
`readWaterEntries/waterEntry/writeWaterEntry(s)/removeWaterEntry(s)`.
Every write through `_touch`, deletes through `_removed`.

### Controller

`NutritionController extends ChangeNotifier` in `state/`, registered in the
provider tree next to `FuelController` (one `// plus:` line in
`main.dart`/`streak_app.dart` + `test/support/app_harness.dart`). Loads all
four stores; exposes `foods`, `meals`, `logDays`, `water` sorted;
derived getters: `mealsOn(day)`, `dayTotals(day)` → kcal/protein/carbs/fat
sums, `targetFor(day)` (delegates to `FuelController.currentTargetFor` —
read FuelController via provider, do not duplicate target logic),
`isComplete(day)`, `completeDayTotals({days})` averages over marked days
only, `recentFoods(limit: 8)`, `favouriteFoods`, `daysWithMeals()` for the
copy-meals picker.

Mutations: `addFood/updateFood/removeFood` (remove refused when meals or
recipes reference it — return a reason the UI can show),
`addMeal/updateMeal/removeMeal` (snapshot computed at call time),
`setDayComplete(day, bool)`, `addWater/removeWater`,
`copyMeals(fromDay, toDay)` (duplicates rows: new ids, new `localDate`,
same `foodId` + snapshot values, fresh `createdAt`),
`toggleFavourite(foodId)`, `applySeedRefresh()` (Lane S's function, called
once at controller init — see Seeds below).

### Pure logic (`data/recipe_math.dart`, unit-tested)

- `recipePerServing(food, foodsById)` → `{kcal, proteinG, carbsG, fatG}` or
  null when a component is missing/not standard; `quantityServings ×
  perServing ÷ recipeServings` per component, summed.
- `foodPerServing(food, foodsById)` → per-serving macros (recipe → computed,
  standard/quick → stored fields).
- `mealTotals(meals)` → day totals.
- `completeDayAverages(meals, logDays, {days: 7, today})` → mean kcal and
  macros over the trailing window counting **only marked days**; unmarked
  days skipped, never zero (AGENTS data rule).
- `recentFoodIds(meals, {limit: 8})` → distinct foodIds most-recent-first.

### Seeds (`data/seed_foods.dart`, Lane S owns the file)

- `const seedFoods` — ~50 common foods incl. Nepali staples (dal, bhat/rice,
  roti, tarkari, momo, chowmein, sel roti, gundruk, etc.) plus generic items
  (egg, chicken, oats, milk, fruits, common veg, oils). Each entry:
  `{key, name, servingDesc, kcal, proteinG, carbsG, fatG}` — per-serving
  values; **carbs are TOTAL carbs including fibre** (label convention).
- `const kSeedVersion = 1`.
- `Future<void> applySeedFoods(NutritionController-like store access)`:
  for each seed def — missing `seedKey` → insert `kind='standard'`,
  `userModified=false`, `seedVersion=kSeedVersion`; present and
  `!userModified` and `seedVersion < kSeedVersion` → update values + bump
  version; present and `userModified` or up-to-date → untouched. Editing a
  seed food through the UI sets `userModified=true` (controller does this
  automatically when `seedKey != null`). User-created foods (`seedKey ==
  null`) are never touched. Bump `kSeedVersion` when seed values change.
- Lane S owns `seed_foods.dart` + `test/plus/seed_foods_test.dart`; it codes
  against the `FoodItem` model and LocalStore APIs from Lane C (interface
  contract below) and may not edit Lane C files — report gaps to the
  orchestrator.

### Backup & folder sync (Lane C)

- `_payload` gains `plusFoods`, `plusMeals`, `plusFoodLogDays`, `plusWater`;
  `BackupData` gains the four lists; `parse` collects tolerantly (absent
  keys = empty — old backups still import).
- `_take`/import writes through the new LocalStore methods so change stamps
  merge; `_remove` resolves the new ids; `isEmpty`/`_hasContent` count plus
  nutrition data.
- Folder sync: `_records` merge per id for all four types, mirroring
  weightEntries.
- Round-trip test `test/plus/backup_roundtrip_nutrition_test.dart`: seed
  foods+meals+log days+water → payload → parse → verify; old-format payload
  still parses. Plus a folder-sync merge test if the Phase 1 pattern has
  one (check `test/plus/` for the existing sync test and mirror it).

## Water decision (log under ASSUMPTIONS in REPORT-2)

Water is **standalone plus data** (`plus_water`), not linked to Streak
quantitative habits: it stays inside nutrition totals/review, does not pollute
habit streaks/stats, and works without the user creating a habit. Users who
want streak-style water tracking can still make a quantitative habit — the
two coexist.

## UI (Lane D owns `features/fuel/pages|widgets` nutrition files +
`fuel_page.dart` segment wiring; starts after Lane C commits)

All strings via `plus_*` keys from the orchestrator; theme tokens only;
correct in classic, express and minimal (reuse `core/express`,
`core/minimal`, `core/widgets`, `FuelSegmentBar`/`fuel_kit` patterns).

### `fuel_page.dart`

Add **Nutrition** as the first segment (`plus_nutrition_segment` =
"Nutrition"); order: Nutrition · Weight · Goals. Keep the generic
segments/bodies lists.

### Nutrition day page

- Date header with prev/next day and "Today" jump (bounded: no future days
  beyond today for logging; viewing future days shows empty state).
- Macro progress vs the Phase 1 target that applied on that `localDate`
  (kcal + protein/carbs/fat bars; targets missing → show totals with a
  "set targets" hint linking to Goals).
- Meal slots in fixed order breakfast → lunch → dinner → snacks; each slot
  lists its logged items (name, serving × qty, kcal) with edit/delete.
- Water row: today's ml total + quick-add buttons (e.g. +250/+500 ml) and a
  custom amount; entries editable/deletable.
- "Mark day complete" / "Marked complete" toggle (`plus_mark_complete`) —
  visible for today and past days; unmarked days show "not marked complete",
  never zero.
- Averages line: mean kcal/macros over the last 7 **complete** days only.
- Empty state when nothing logged and no seeds issue.

### Add-food sheet

- Search across pickable foods (`standard` + `recipe`; never `quick`).
- Sections: Recent (≤8), Favourites, All foods (search results).
- Star toggle on rows; tapping a food opens quantity stepper (servings,
  bounds above) then logs into the chosen slot.
- "Quick add" row → kcal + optional protein/carbs/fat fields → logs one
  serving, history shows "Quick add".
- "Copy meals" → day picker listing past days that have meals → preview
  (item count + kcal/macro totals) → confirm copies onto the viewed day.
  Copying onto a day that already has meals **merges** (adds rows; it does
  not wipe) — spec'd behaviour, log under ASSUMPTIONS.

### Food library page

- List/search all `standard` + `recipe` foods (quick rows hidden except in
  meal history). Create/edit custom foods (name, servingDesc, per-serving
  macros). Create/edit recipes: name, servings yield, component list
  (standard foods + quantity) with **live per-serving macro preview**.
- Delete: refused with a count when meals reference the food or recipes
  use it as a component (message shows the count); seeds editable but keep
  seed protection (`userModified` set automatically).
- Seed badge on seed foods (`plus_seed_badge` = "Seed").

### Meal history

Within the day page slots (above) plus, inside the add-food flow, entries
labelled "Quick add" when `kind == 'quick'`.

## Lane T — integration (starts after Lane C commits; touches only)

- `lib/features/fuel/widgets/calories_left_card.dart` (new, Lane T owns):
  Today mini card "Calories left" — today's target minus today's logged
  kcal. Honest states: no target → "Set targets" hint (tap → Fuel goals);
  target but nothing logged → shows full target remaining, labelled as
  logged-so-far; day unmarked → still shows numbers (logging is real-time),
  no completeness judgement.
- `lib/features/habits/pages/home_page.dart` (`// plus:` only): place the
  card beside the existing Today tiles in the wide header row and an
  equivalent spot in the narrow layout — match existing tile sizing; hidden
  only if the Fuel feature is entirely absent (never — always render the
  honest empty state).
- `lib/features/habits/pages/day_timeline_page.dart` + `data/day_plan.dart`
  (`// plus:` only): meals for the viewed `localDate` appear in the Plan
  timeline as a section after the scheduled blocks — label
  `plus_plan_meals` = "Meals", rows show slot icon + food name + kcal;
  read via `NutritionController` (provider). Tapping a row opens the Fuel
  Nutrition page for that day (`AppNavigator.push`). Bounded: only the
  selected day's meals, no date walks.
- `test/plus/` additions for both integrations.

## Strings

Orchestrator adds all `plus_*` keys to `app_en.arb` before lanes start
(one strings commit). Lanes never edit arb files; missing string → report
to orchestrator.

## Tests required

Lane C: model round-trips; snapshot immutability (edit food → old meal
unchanged); day boundaries (localDate stored, not derived); complete-day
averages skip unmarked days; copy-meals preserves snapshots + new localDate;
recipe per-serving maths incl. missing component; bounds rejection;
backup round-trip + folder-sync merge for all four boxes.
Lane S: seed insert, refresh skips `userModified`, refresh skips
up-to-date, user foods untouched, version bump path.
Lane D: widget tests for day view totals vs target, mark-complete toggle,
add-food sheet sections, copy-meals preview→confirm.
Lane T: calories-left card states; timeline meals section.

## File ownership (Phase 2)

| Lane | Files |
|---|---|
| C data | `lib/features/fuel/data/{food_item,meal_entry,food_log_day,water_entry,recipe_math}.dart`, `lib/features/fuel/state/nutrition_controller.dart`, `lib/core/database/local_store.dart`, `lib/services/{backup_service,folder_sync}.dart`, provider line in `main.dart`/`streak_app.dart` + `test/support/app_harness.dart`, `test/plus/**` (except seed + UI tests) |
| S seeds | `lib/features/fuel/data/seed_foods.dart`, `test/plus/seed_foods_test.dart` |
| D UI | `lib/features/fuel/pages/{nutrition_page,food_library_page,add_food_sheet,recipe_editor_page}.dart`, `lib/features/fuel/widgets/**` (nutrition widgets), `lib/features/fuel/pages/fuel_page.dart` (segment wiring) |
| T integration | `lib/features/fuel/widgets/calories_left_card.dart`, `lib/features/habits/pages/home_page.dart` (`// plus:`), `lib/features/habits/pages/day_timeline_page.dart` + `data/day_plan.dart` (`// plus:`), `test/plus/` integration tests |
| orchestrator | `docs/plus/**`, `lib/l10n/app_en.arb`, diff review, commits, merge fixes |

Interface contract: Lane C commits models + `NutritionController` API +
LocalStore methods first. Lane S codes against `FoodItem`/LocalStore. Lane D
and T code against `NutritionController`'s public API exactly as specced;
they do not edit `data/`, `state/`, `local_store.dart` or services — gaps go
to the orchestrator.

## Acceptance

- Food library with seeds (Nepali staples incl.); seed refresh never
  overwrites user-edited foods.
- Meal logging per day + slot with immutable snapshots; mark-day-complete;
  unlogged ≠ zero in every average.
- Macros vs the target that applied on each date; water logging; recipes
  with live per-serving preview; quick add; favourites/recent; copy meals
  with preview.
- Every record stores its own `localDate`; all numeric inputs bounded.
- New boxes survive backup AND folder sync with round-trip tests.
- `flutter analyze` clean; `flutter test` green; release APK builds.
