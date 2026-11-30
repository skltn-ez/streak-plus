# Phase 3 Report — Wallet

## TL;DR
Phase 3 is complete and green: `flutter analyze` reports no issues and
`flutter test` passes 828 tests (2 skipped, both DST/environment-dependent —
see below). Release APKs built for all three ABIs. Wallet is a first-class
tab (Today · Plan · Fuel · Wallet · Insights): expense/income transactions
with preset categories, a keypad-first entry sheet, one monthly budget with
opt-in 80%/100% alerts, "Left this month" on Today (now a 2x2 mini-card
grid), and a Wallet section in Insights. All three Hive boxes round-trip
through backup and folder sync.

## Commits (oldest → newest)
- `8d6b775` docs(plus): roadmap — Wallet is phase 3, Inbox becomes header
  icon, SMS final phase
- `b3783bb` docs(plus): phase-3 wallet spec + l10n strings
- `7df2802` feat(plus): phase 3 wallet data layer (Lane C)
- `6e2df8b` feat(plus): phase 3 wallet UI — page, entry sheet, category
  prefs, budget (Lane D)
- `bd07706` feat(plus): wallet tab + Today 2x2 grid + Insights wallet
  section (Lane T + test fixes)

(Swipeable-segment pre-work `67c6baf` and device-install rules `eaefba3`
landed between Phase 2 and Phase 3; see their commits.)

## What each lane did

### Pre-work (orchestrator)
1. `docs/plus/ROADMAP.md`: nav becomes Today · Plan · Fuel · Wallet ·
   Insights; Inbox moves to a Today-header icon with unread badge (own
   phase); Phase 3 = Wallet inserted, later phases renumbered; Coach gains
   an opt-in category-totals-only spending summary; final phase "SMS
   reader + accounts" added (READ_SMS opt-in, on-device Nepali bank/wallet
   pattern parsing, opt-in AI fallback, review queue, ignore OTP/promo,
   accounts section).
2. Swipe rule: already shipped last session as `67c6baf` (shared
   `SegmentPager`, thumb-tracking selectors, `// plus:` marks, AGENTS.md
   UI rule, `test/plus/segment_swipe_test.dart`).
3. `docs/plus/phase-3.md`: full spec (~162 lines) — transactions, preset
   categories, month budget + alerts, Today 2x2, Insights segment, bounds,
   Hive/backup/sync requirements.
4. ~90 `plus_wallet_*` strings added to `app_en.arb` by the orchestrator
   only (`b3783bb`).

### Lane C — data + notifications (`7df2802`)
- `lib/features/wallet/data/`: `wallet_transaction.dart`,
  `wallet_category.dart` (12 expense + 4 income presets, Lucide icons,
  prefs: rename/hide/reorder), `wallet_settings.dart` (monthly budget,
  alert opt-in, per-month dedup keys).
- `state/wallet_controller.dart` (~616 lines): sorted transactions, month
  totals (`spentForMonth`, `incomeForMonth`, `leftForMonth`),
  `categoryTotalsForMonth`, `monthKeyOf`/`formatNpr` (Nepali digit
  grouping, e.g. 1,25,000), CRUD, `checkBudgetAlerts`.
- `services/plus/wallet_alert_service.dart`: local notifications at 80%
  and 100% of budget, once each per month, dedup keys
  `plus_wallet_alert_YYYY-MM_80|100` stored in settings (unioned on
  folder-sync merge). Opt-in, default off.
- `local_store.dart`: 3 Hive boxes (`plus_wallet_txns`,
  `plus_wallet_cat_prefs`, `plus_wallet_settings`) wired into backup and
  folder sync; `notification_service.dart` gained `onOpenWallet` hook +
  `showWalletBudgetAlert()` (channel `wallet_alerts`, payload `wallet:`);
  `main.dart` provider + startup `checkBudgetAlerts()`.
- Tests: `wallet_models_test.dart`, `wallet_controller_test.dart`,
  `wallet_categories_test.dart`, `wallet_notifications_test.dart`,
  backup round-trip coverage.

### Lane D — Wallet UI (`6e2df8b`)
- `pages/wallet_page.dart`: single page (no segment control in v1) —
  month header with bounded prev/next + "This month" jump, "Left this
  month" card with `WalletBudgetBar` (over-budget shown honestly in
  danger colour, never clamped), spent/income stat cards, top-5 category
  summary, transactions grouped by day (tap → edit sheet, trash →
  confirm dialog), honest empty states, category-prefs + budget entry
  points. Style-aware via `fuel_kit` primitives in all three designs.
- `pages/transaction_sheet.dart`: keypad-first flow per spec — amount
  keypad + live `formatNpr` readout, expense/income toggle, date chip
  (defaults today), required category grid, optional note; same sheet
  prefilled for edit.
- `pages/category_prefs_sheet.dart`: rename / hide / reorder presets.
- `pages/budget_sheet.dart`: monthly budget entry.
- `widgets/wallet_kit.dart`: `WalletKeypad`, `WalletBudgetBar`,
  `WalletTxnTile`, `WalletCategoryLabel`, `WalletAddFab` (style-matched
  "+" button lifted clear of the classic nav bar).
- `test/plus/wallet_page_test.dart` (7 tests). Note: `_addTransaction`
  helper now waits out the 3s success snackbar — it floats above the FAB
  and was covering the last tile row under suite load (fixed flake, see
  BLOCKED).

### Lane T — integration (`bd07706`)
- `home_shell.dart` (`// plus:`): `_Tab.wallet` between fuel and insights,
  wallet icon + `plus_wallet` label, `HomeShell.openWallet()` static +
  `NotificationService.onOpenWallet` wired in initState/dispose.
- `home_page.dart` (`// plus:`): Today mini cards are now a 2x2 grid —
  Calories left · Workout (`FocusTodayTile`, or `PerfectStreakTile` when
  focus is disabled) · Weight · Left this month — wide layouts get two
  `IntrinsicHeight` rows; narrow/express get compact single-row variants
  (weight + wallet share one row to keep the header short).
- New `today_weight_card.dart` / `today_wallet_card.dart` (full + compact
  variants, honest empty states, tap → Fuel/Wallet).
- `wallet_insights.dart`: `WalletInsightsSection` appended to all three
  statistics pages — current-month category totals, month-vs-month spend
  ('—' when no prior month), income listed separately, honest empty
  state, tap → Wallet page.
- `test/plus/wallet_integration_test.dart` (6 tests).
- Upstream test fixes (marked): `app_shortcuts_test.dart` — five tabs now,
  so digit 6 is the ignored shortcut and Insights is digit 5;
  `home_page_test.dart` — the second habit card ('Read', alphabetical
  order) can sit at the lazy list's fold boundary under the taller 2x2
  header, so the test scrolls it into view like it already did for
  'No sugar'.

## ASSUMPTIONS
- **Insights Wallet is an appended section, not a segment** — the
  statistics pages have no segment control; spec's "Wallet segment"
  intent (spending visibility in Insights) is met without inventing one.
- **PerfectStreakTile fills the Workout slot when focus is disabled** so
  the 2x2 grid stays complete; otherwise perfect streak lives only in
  Insights.
- **Narrow/express Today shows 3 compact cards** (Calories row +
  Weight/Wallet shared row) instead of a full 2x2 — keeps the header short
  enough that the first habit card stays on screen; logged here since the
  spec's 2x2 is literal only for wide layouts.
- **Budget alerts default off** (opt-in per spec/network rules); dedup is
  per calendar month so re-enabling mid-month won't re-fire a crossed
  threshold until next month.
- **No accounts** — one implicit wallet per spec; income tracked only as
  a kind+category, never inflating "Left this month".
- **Category prefs are global, not per-month** — hidden categories stay
  hidden for history (old rows still resolve labels).
- **`_applyBackup`/`reloadAll` still don't restore wallet/nutrition
  collections into live controllers** — pre-existing gap noted in Lane C;
  data round-trips through the boxes correctly, controllers just need an
  app restart after restore. Logged as a follow-up candidate, not fixed
  here (same gap exists for Phase-2 nutrition).

## BLOCKED
- **Lane D and Lane T subagents both hit "Connection error" notifications
  but actually completed** — their diffs were recovered via `read_subagent`
  retry and reviewed normally. No work lost; counted as recovered errors,
  not failures.
- **`wallet_page_test` snackbar flake**: the 3s floating success snackbar
  covers the last tile row; fixed by letting it expire in the test helper.
- **`home_page_test` fold-boundary flake**: taller 2x2 header put the
  second habit card at the lazy list's edge (built but offstage ~40% of
  runs); fixed by scrolling to it — real layout side effect, now covered.
- **`app_shortcuts_test` needed updating** for the 5th tab (digit 5/6).
- **Skipped tests (2)**: same environmental DST skips as Phase 2
  (`dst_test.dart` needs a clock that changes; unrelated to Phase 3).
- **Device install**: `adb devices` returned an empty list — no phone
  attached, so the release APK was not installed. Exact output:
  `List of devices attached` (empty). Per the device-install rule, logged
  here and continuing; no retry loop.

## Device test checklist
- [ ] Wallet tab (position 4, wallet icon) opens; month header chevrons
      walk backwards only; "This month" jump returns.
- [ ] "+" FAB → keypad entry under 5 s for a typical expense; category
      required; note optional; date defaults today; save snackbar shows.
- [ ] Edit a transaction (tap row) and delete (trash → confirm dialog).
- [ ] "Left this month" card: set budget, watch bar % and remaining;
      over-budget shows negative in danger colour; income never inflates it.
- [ ] Transactions grouped by day; month navigation shows correct totals.
- [ ] Category prefs: rename/hide/reorder; hidden category not pickable
      but old rows keep labels.
- [ ] Budget alerts: enable in settings, cross 80%/100% → one notification
      each per month; tap notification opens Wallet tab.
- [ ] Today 2x2 grid in all three styles + narrow/express compact rows;
      honest empty states (no budget / no weigh-in / nothing logged).
- [ ] Insights → Wallet section: category totals, month-vs-month, income
      separate, empty state; tap opens Wallet.
- [ ] Backup → restore round-trips all three wallet boxes; folder sync
      merges without clobbering (incl. alert dedup keys).

## Verification output (tails)

`flutter analyze`:
```
Analyzing streak-plus...
No issues found! (ran in 10.1s)
```

`flutter test`:
```
03:25 +828 ~2: All tests passed!
```
(828 passed, 2 skipped — DST/environment skips noted above.)

`flutter build apk --release --split-per-abi`:
```
√ Built build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk (41.6MB)
√ Built build\app\outputs\flutter-apk\app-arm64-v8a-release.apk (43.0MB)
√ Built build\app\outputs\flutter-apk\app-x86_64-release.apk (44.4MB)
```

`adb devices` (device install attempt):
```
List of devices attached
```
(empty — no device reachable; install skipped per rule, not retried.)
