# Phase 3 — Wallet

Personal expense/income tracking inside Streak+. One implicit wallet (no
accounts), one overall monthly budget, preset categories, fast keypad entry.
Behaviour rules follow `docs/plus/ROADMAP.md` and the FLIGHTDECK data rules in
`AGENTS.md` (own `localDate` per record, unlogged ≠ zero, snapshots, bounds).

Wireframes: https://claude.ai/artifact/U9teZpGAFDUYxLjU9frnde (reference only;
this spec is the source of truth where they differ).

## 1. Data model

New folder `lib/features/wallet/{data,state,pages,widgets}`.

### Transaction (`wallet_transaction.dart`)
- `id` (uuid), `kind` (`expense` | `income`), `amount` (integer NPR, whole
  rupees), `categoryId` (required, see §2), `note` (optional, ≤140 chars),
  `localDate` (`YYYY-MM-DD` via `fuelDayKey` in
  `lib/features/fuel/data/fuel_dates.dart` — reuse, do not duplicate),
  `createdAt`.
- Bounds: amount integer `1..10_000_000`; note trimmed, empty → null.
- Editing a transaction rewrites the row in place (transactions are facts,
  not snapshots — there is nothing to snapshot against in v1).

### Category presets (`wallet_categories.dart`)
Expense presets (id · label key · Lucide icon):
`food` (plus_wallet_cat_food, utensils), `groceries` (shoppingCart),
`transport` (bus), `rent` (home), `bills` (receipt),
`mobile_internet` (smartphone), `shopping` (shoppingBag),
`health` (heartPulse), `education` (graduationCap),
`entertainment` (clapperboard), `family_gifts` (gift), `other` (shapes).
Income presets: `salary` (banknote), `freelance` (laptop),
`gift_in` (gift), `other_in` (shapes).
- Presets are code constants; user edits live in a settings record:
  per-category `labelOverride` (optional), `hidden` (bool), `order` (int).
  Presets can be renamed/hidden/reordered but never deleted; a hidden
  category cannot be picked for new entries but stays on old transactions.
- "Editable preset categories" = rename/hide/reorder via a manage sheet;
  no custom categories in v1 (ASSUMPTIONS in REPORT-3).

### Settings (`wallet_settings.dart` or fields on the settings record)
- `monthlyBudget`: integer NPR, `0` = unset. One overall budget; it is NOT
  per-month — "Left this month" always compares this calendar month's
  totals against it. Resets implicitly on the 1st because totals are
  computed per calendar month.
- `budgetAlert80Month`, `budgetAlert100Month`: `YYYY-MM` keys already
  notified this month (once each per month, see §5).

### Hive boxes (Lane C owns `local_store.dart`)
- `plus_wallet_txns` — transaction rows.
- `plus_wallet_cat_prefs` — category overrides `{categoryId: {label, hidden, order}}`.
- `plus_wallet_settings` — budget + alert dedup keys.
All three in backup/restore (`backup_service.dart`) and folder sync
(`folder_sync.dart`, per-id merge like todos), each with a round-trip test.

## 2. Wallet tab

- `_Tab.wallet` between Fuel and Insights (bar position 4 of 5):
  Today · Plan · Fuel · Wallet · Insights. Icon `LucideIcons.wallet`,
  label `plus_wallet`. Lane T wires `home_shell.dart` (`// plus:`).
- `lib/features/wallet/pages/wallet_page.dart` → `class WalletPage`
  (exact path/name — Lane T imports it).
- Screen (all three styles, theme tokens, contrast ≥ 4.5:1):
  - Header: month label + prev/next month chevrons + "This month" jump
    (bounded walk, same pattern as NutritionPage).
  - "Left this month" card: `monthlyBudget − monthExpenses` (income does
    NOT inflate the budget — it has its own card; ASSUMPTIONS). Budget bar
    = spent/budget %; unset budget → honest prompt + "Set budget" sheet.
    Over budget shows the real negative/over-100% state, never clamped.
  - Spent vs income cards for the viewed month.
  - Transactions grouped by day (desc), each row: category icon+label,
    note, amount (+/−, income vs expense colour), tap → edit sheet,
    delete with confirm. Honest empty state per month and overall.
  - Category chips/totals for the month (top categories) — the same data
    Insights uses; keep it a compact summary, details live in Insights.
- Entry flow: `+` floating button bottom-right above the nav bar (reuse
  the same FAB component/pattern as Today's). Opens a sheet:
  1. Amount keypad FIRST (integer NPR, live formatted `1,25,000`),
     expense/income toggle, date chip (defaults today, bounded picker).
  2. Category grid (preset icons; expense vs income sets).
  3. Optional note field.
  Save → `WalletController.addTransaction`. Target: typical entry < 5 s.
- `WalletController` (`state/wallet_controller.dart`): ChangeNotifier,
  month totals, transactions-by-day for a month, category totals,
  CRUD, budget get/set, category prefs, `formatNpr` helper (Indian digit
  grouping: last 3 digits, then pairs — `1,25,000`). Registered in
  `main.dart` providers and `test/support/app_harness.dart`.

## 3. Budget notifications

- At 80% and 100% of `monthlyBudget` spent in the calendar month, once
  each per month (`plus_wallet_alert_YYYY-MM_80` / `_100` dedup keys in
  `plus_wallet_settings`).
- Check after every transaction write AND on app start / wallet open —
  post an immediate local notification through upstream's
  `NotificationService`/`flutter_local_notifications` plumbing (new plus
  channel or existing generic one; Lane C decides, must not disturb habit
  reminders). Tapping opens the Wallet tab (payload → `onOpenWallet`
  hook like `onOpenTodos`).
- ASSUMPTION: threshold alerts are event-driven (fire when the app next
  runs after crossing), not scheduled ahead — there is no way to know
  when a threshold will be crossed without polling.
- Respect CONTRIBUTING traps: permission requested only when the user
  enables budget alerts (opt-in setting, default OFF? — decide: default
  ON once budget set? Log decision; safest = off until user enables in
  Wallet settings).

## 4. Today 2x2 grid (Lane T)

- The Today mini cards become a 2x2 grid: **Calories left · Workout ·
  Weight · Left this month**.
- Calories left = existing `CaloriesLeftCard`; Workout = existing
  focus/workout tile content (whatever Today shows today for the workout
  slot — reuse, do not invent training data; Phase 4 adds real workouts);
  Weight = latest weight + trend hint from `FuelController` (honest empty
  state when no weigh-ins); Left this month = `monthlyBudget −
  monthExpenses` compact card, tap → Wallet tab.
- Keep `showTodayProgress` gating and all three styles; narrow headers
  get a compact variant like `CaloriesLeftCard(compact: true)`.

## 5. Insights → Wallet segment (Lane T)

- Inside `StatisticsPage` (all styles): a Wallet segment/section with
  - spending by category for the selected month (sorted desc, amount + %
    of total, category icons),
  - month-vs-month: this month vs previous month total spend (+/− %),
    honest empty states (no transactions → prompt to add).
- Income shown separately from expense totals; category chart covers
  expenses (income categories listed under an "Income" group).

## 6. Cross-cutting

- `localDate` on every transaction; month = calendar month of `localDate`
  (`YYYY-MM` derived from the stored string, never UTC).
- Bounds everywhere: amount, note length, budget (same 1..10_000_000 or
  0=unset), date picker cannot pick future? — spec: allow past+today only
  for entries? DECISION: allow any past date, today default, no future
  (matches nutrition logging rule).
- All strings via `plus_wallet_*` / `plus_today_*` keys in `app_en.arb`,
  added by the orchestrator only.
- Swipe rule applies if Wallet gets segments later; Wallet v1 is a single
  page (no segment control needed).
- Tests (Lane C unit, Lane D/T widget): month boundaries (1st/last day,
  year rollover), budget % math incl. over-budget, notification dedup
  fires once per month per threshold, category totals incl. hidden
  categories on old rows, NPR grouping, backup/folder-sync round-trip for
  all three boxes, entry flow, Today grid states, Insights segment.

## 7. Lanes

- **Lane C (data)**: `lib/features/wallet/data/*`,
  `state/wallet_controller.dart`, `local_store.dart`,
  `backup_service.dart`, `folder_sync.dart`, `main.dart` providers,
  `test/support/app_harness.dart`, notification plumbing
  (`lib/services/plus/` if a new service is needed), all data/unit tests.
- **Lane D (UI)**: `lib/features/wallet/pages/**`,
  `lib/features/wallet/widgets/**`, entry sheet, category manage sheet,
  widget tests. Interface contract: `WalletPage`, `WalletController`
  public API (Lane C defines; D codes against it — orchestrator relays).
- **Lane T (integration)**: `lib/app/home_shell.dart` (`_Tab.wallet`,
  page/icon/label), `home_page.dart` 2x2 grid, `statistics_page*.dart`
  Wallet segment, integration tests. `// plus:` marks only.
