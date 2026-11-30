# Streak+ — Deep Repo Audit

Read-only audit of the whole codebase, focused on everything Plus added
(`lib/features/{fuel,wallet,coach,calendar}`, `lib/services/plus`,
Plus edits inside upstream files, `test/plus`). Compared against
`AGENTS.md`, `CONTRIBUTING.md` and `docs/plus/*.md`.

Scope note: this audit changed no code. Findings cite `file:line` as of
commit `d94d615`.

---

## TL;DR — top 5 risks

1. **P2 — Merge-risk concentration.** ~410 `// plus:` markers are spread over
   ~68 upstream files. Two files carry the load: `local_store.dart` (62
   markers, 1623 lines) and `backup_service.dart` (52 markers, 682 lines).
   Every upstream refactor of storage or backup will collide here. This is
   the single biggest long-term maintenance risk.
2. **P2 — God files.** `local_store.dart` (1623), `home_shell.dart` (1103),
   `coach_settings_page.dart` (1110), `coach_chat_controller.dart` (1082),
   `timetable_page.dart` (1018), `coach_context.dart` (918),
   `nutrition_page.dart` (919). Several mix unrelated responsibilities.
3. **P2 — Two day-key formats coexist.** Fuel uses `YYYY-MM-DD`
   (`fuel_dates.dart`), upstream habit notes and `dayKey` use `DD-MM-YYYY`.
   The coach context now serializes *both* formats into one JSON payload —
   the LLM sees inconsistent dates, and any future code that mixes the two
   helper families corrupts ordering silently.
4. **P2 — `CoachChatController` has no dispose guards.** Zero
   `dispose`/`_disposed`/`mounted` checks in a 1082-line controller that
   awaits network streams and writes to Hive. Provider switches, page pops
   and folder-sync reloads can all land `notifyListeners()` on a dead
   controller.
5. **P2 — Unbounded in-memory loads.** `WalletController`,
   `NutritionController` and `FuelController` load *entire* Hive boxes
   (`readWalletTransactions`, `readMeals`, `readFoodLogDays`,
   `readWaterEntries`) into memory on init and every reload, then sort.
   Growth is linear forever; nothing bounds it.

---

## 1. Architecture & structure

### A1 — P2 — `local_store.dart` is a merge epicentre
`lib/core/database/local_store.dart:41-114` — 17 Plus box constants, 17
`late Box` fields, and ~62 `// plus:` markers inside one 1623-line upstream
file. Every Plus feature funnels its storage through it, so every upstream
storage change risks a conflict, and the file is now hard to review.
**Why it matters:** upstream merges are owner-triggered but inevitable;
this file will produce the most conflicts.
**Fix:** extract a `PlusStore` (e.g. `lib/core/database/plus_store.dart`)
that owns the plus boxes and exposes the same static API surface
(`LocalStore.readFoods()` → delegate). `local_store.dart` keeps upstream
boxes only. **Effort: L** (mechanical but touches ~62 call sites'
declarations; call sites can keep using `LocalStore` names via
forwarding, so real effort is M–L).

### A2 — P2 — `coach_chat_controller.dart` does too much
`lib/features/coach/state/coach_chat_controller.dart` (1082 lines):
context snapshotting, provider/conversation selection, streaming send,
message persistence, briefing cache + fingerprinting, suggestion
application. Six responsibilities in one `ChangeNotifier`.
**Fix:** extract `CoachSession` (conversation + message list + send/stream)
from the controller; keep the controller as thin wiring to providers.
**Effort: M.**

### A3 — P2 — `home_shell.dart` absorbed the whole tab-preview system
`lib/app/home_shell.dart` (1103 lines, 23 `// plus:` markers): tab model,
page stacks, `TickerMode` keep-alive, carousel animation, dwell timers,
haptic ticks, preview-cancel logic, plus both nav-bar variants' callbacks.
**Fix:** move the preview carousel + dwell state machine into
`lib/core/widgets/` or `lib/app/nav_preview.dart`; shell keeps only tab
selection. **Effort: M.**

### A4 — P3 — `BackupData` is a 30+-field god class
`lib/services/backup_service.dart:50-135` — every feature appends fields to
one constructor/`toJson`/`fromJson`/`isEmpty`. Works, but each new feature
touches the same 4 places (52 `// plus:` markers in this file).
**Fix:** per-feature payload sections (`'plus': {...}` nested map) or a
`Map<String, List<Map>>` registry keyed by feature. **Effort: M.**

### A5 — P3 — Feature kits partially duplicate shared patterns
`wallet_kit.dart` and `fuel_kit.dart` each define local section/card/style
helpers alongside the shared kits in `lib/core`. They do reuse `AddFab`,
`SegmentedSelector`, `SegmentPager` correctly — the duplication is in
small styling helpers, not components. **Effort: S** to consolidate later;
low priority.

### Verified good
- Feature folders follow `data/state/pages/widgets` consistently across
  fuel, wallet, coach, calendar.
- Backup coverage is complete: all 17 Plus boxes appear in
  `BackupData` export (`backup_service.dart:181-220`) and import
  (`:561-625`), and folder-sync merges every Plus record type
  (`folder_sync.dart:187-263`). Round-trip tests exist per feature
  (`test/plus/backup_roundtrip_*_test.dart`).

---

## 2. Data integrity

### D1 — P2 — Two day-key formats in one codebase, both reach the coach
`lib/features/fuel/data/fuel_dates.dart:9-46` defines `fuelDayKey` =
`YYYY-MM-DD` and explicitly warns "do not mix them with `dayKey`". Upstream
`dayKey` is `DD-MM-YYYY` and habit notes still use it. `coach_context.dart`
now emits habit-note dates (upstream format) next to `food_log_days`
`localDate` and `effectiveFrom` (fuel format) in the same JSON.
**Why it matters:** the LLM must parse two date formats; worse, any future
Plus code that reaches for the wrong helper gets silently wrong ordering
(`'2025-01-09' < '2025-01-10'` lexicographically, but `'09-01-2025'` does
not sort the same way).
**Fix:** normalize all dates to ISO `YYYY-MM-DD` inside
`buildCoachContext` output (one formatter at the boundary), and add a
unit test asserting every date-like field in the context JSON matches
`^\d{4}-\d{2}-\d{2}$`. Longer term, consider migrating habit-note `dayKey`
usage behind one helper. **Effort: S** for the context boundary; M for a
codebase-wide convention.

### D2 — P3 — Malformed records are skipped silently on restore
`fuel_dates.dart:44` (`requireFuelDayKey` throws inside `fromMap`) and the
store readers' `collect`-style pattern mean one corrupt record is dropped
without surfacing a count the way upstream `skipped` does for habits.
**Fix:** have Plus `fromMap` failures increment a skipped counter exposed
on the restore result. **Effort: S.**

### D3 — P3 — No schema-version convention for Plus Hive records
Plus models serialize plain maps with no `v` field. `fromMap` tolerates
unknown keys (forward-compatible), but there is no documented way to
change a field's semantics later. `context_version` exists only for the
coach context.
**Fix:** document (in `docs/plus/`) that Plus record shapes are
append-only fields; bump a per-model `v` only when semantics change.
**Effort: S.**

### D4 — P3 — `NutritionController` mixes wall clock and `AppClock`
`lib/features/fuel/state/nutrition_controller.dart` uses
`DateTime.now().millisecondsSinceEpoch` for `markedAt`/`updatedAt` (11
sites) but `fuelDayKey(AppClock.today())` for day keys. Timestamps are not
day keys so risk is low, but `FocusController` got a pinnable `clock`
during the stability pass and nutrition did not — its tests can't pin
"now" for ordering assertions.
**Fix:** route the timestamp sites through the same pinnable clock pattern
if tests ever need it. **Effort: S.**

### Verified good
- Every record stores its own `localDate`/`effectiveFrom` in the user's
  zone at write time (`fuel_controller.dart:147`, nutrition `:472-474`).
- Nutrition targets are append-only with `effectiveFrom`; resolution picks
  the latest target ≤ day (`fuel_controller.dart:77`).
- Wallet amounts are integers, range-validated
  (`wallet_transaction.dart:14-27`) — no float money.
- Unlogged ≠ zero respected via `FoodLogDay.markedAt` gating averages.
- Coach context never contains API keys (verified by recursive test in
  `coach_context_test.dart`).

---

## 3. Security & privacy

### S1 — P2 — `http.Client` leak: one per chat message, never closed
`lib/features/coach/state/coach_providers_controller.dart:237-245` —
`clientFor()` constructs a new `CoachClient` (which creates its own
`http.Client`, `coach_client.dart:96`) on every call. `CoachClient` has no
`close()`/`dispose`. Every sent message leaves a connection pool to GC.
**Fix:** add `CoachClient.close()`, cache one client per provider (keyed
by provider id + updatedAt), close on provider delete/switch. **Effort: S.**

### S2 — P3 — `debugPrint` of raw exceptions
`wallet_controller.dart:263`, `wallet_alert_service.dart:24` print `$e`.
Wallet alert errors are local, but the same pattern near network code
would leak response bodies. Keep the pattern network-free or sanitize.
**Effort: S.**

### S3 — Verified good
- API keys live only in Keystore-backed secure storage
  (`secure_key_store.dart`); provider records "carry no API keys by design"
  (`backup_service.dart` comment) and keys are absent from Hive, backups,
  folder sync and prompts.
- `validateCoachProvider` (`coach_provider.dart:128-146`) requires https
  except localhost/127.0.0.1/10.0.2.2, rejects embedded credentials.
- `Authorization: Bearer` header only; no request/response logging of
  context or keys in `coach_client.dart`.
- Permissions are all used: `INTERNET` (coach), `READ_CALENDAR` +
  `WRITE_CALENDAR` (event editor + timetable→calendar sync,
  `event_editor_page.dart`, `calendar_controller.dart:388-519`),
  `health.READ_STEPS`. `ACCESS_NETWORK_STATE` explicitly removed.
- Context toggles give per-section opt-out; spending stays opt-in.

---

## 4. Correctness risks

### C1 — P2 — `CoachChatController`: async work with zero lifecycle guards
`lib/features/coach/state/coach_chat_controller.dart` — no
`dispose`/`_disposed`/`mounted` anywhere in 1082 lines, yet it awaits
network streams (`coach_client.dart:258` `await for`), Hive writes and
provider reads, then calls `notifyListeners()`. Scenarios: user pops the
chat page mid-stream; user switches provider/conversation mid-send;
folder-sync `reload()` lands during a send. Any of these can notify a
disposed controller or apply a stale result over a newer one.
**Fix:** add `_disposed` flag + `notifyListeners` guard; sequence sends
with a request token so a stale stream can't overwrite a newer
conversation's state. **Effort: M.**

### C2 — P2 — `CalendarController` async chains can interleave
`lib/features/calendar/state/calendar_controller.dart:171-291` —
`setEnabled`, `retryAccess`, `refresh`, `ensureProbed` all `await` then
`notifyListeners()` with no request sequencing. Rapid enable→disable→
enable, or `refresh()` from home-shell resume overlapping a manual retry,
can land out of order (an older `listEvents` result repopulating state
after a newer one started).
**Fix:** monotonic `_requestSeq` token checked after each await before
applying results. **Effort: S.**

### C3 — P3 — Stream timeout covers whole reply, not idle gaps
`coach_client.dart:184-188` — `run.timeout(...)` wraps the streamed call;
a slow-but-alive stream is bounded by total duration (good), but there is
no per-chunk idle watchdog, so a connection that trickles bytes can hold a
send open until the total timeout. Acceptable; note for long replies.
**Effort: S** if an idle watchdog is wanted.

### C4 — Verified good
- Overnight calendar events bucket into both days deliberately.
- `retryAccess` re-reads OS state before re-requesting (the calendar bug
  fix) — no stale-flag trust remains.
- `isFuelDayKey` rejects impossible dates (`2025-02-30`).
- Error kinds map to `CoachException` types rather than raw throws.

---

## 5. Tests

### T1 — P2 — Live-path coverage gap for the coach wire format
`test/plus/coach_live_test.dart` self-skips without env vars, so in normal
`flutter test` runs (~6 skips) nothing exercises the actual HTTP request
shape, SSE parsing, or a real provider response. Unit tests cover the
client with a fake `http.Client`, which is good — but prompt+context+wire
integration is only proven live.
**Fix:** keep live tests minimal (per AGENTS.md) but add one recorded-fixture
test: a canned SSE byte stream through `_chatStreamed` asserting delta
assembly and `[DONE]` handling. **Effort: S.**

### T2 — P3 — Folder-sync merge rules for Plus orphans under-tested
`folder_sync.dart:245-256` folds orphaned coach conversations/messages
after merge — the subtlest Plus sync logic — but `test/plus` coverage
focuses on backup round-trips; I found no dedicated folder-sync merge test
for the orphan-fold path.
**Fix:** add a folder-sync test: local conversation deleted remotely,
remote messages arrive → assert fold/re-attach behaviour. **Effort: M.**

### T3 — P3 — Some large pages have thin widget coverage
`timetable_page.dart` (1018), `coach_settings_page.dart` (1110),
`nutrition_page.dart` (919) each have a test file, but the settings page's
new `_ContextSectionsCard` toggles are covered at controller level, not
widget level (tap → persisted flag). **Effort: S.**

### Verified good
- ~39 `test/plus` files; backup round-trip per feature; calendar fake
  repository tests for granted/denied/retry/empty-selection/stale-reset;
  3× consecutive green suite runs documented in `TEST-STABILITY.md`.
- Flaky patterns were root-caused and fixed (tracked boxes, awaited
  teardown, pinnable clock) — no retry/timeout hacks.

---

## 6. Performance

### PF1 — P2 — Whole-box loads on every controller init/reload
`wallet_controller.dart:61,517`, `nutrition_controller.dart:24-28,140-144`,
`fuel_controller.dart` — `LocalStore.readWalletTransactions()`,
`readMeals()`, `readFoodLogDays()`, `readWaterEntries()` deserialize every
record in the box, then `.sort()`. A year of daily food logs + water +
meals is thousands of records re-parsed on every tab init and every
folder-sync reload.
**Fix:** date-bounded reads (`readMealsForDays`, `readWaterSince`) for
page data; keep totals via cached aggregates or a bounded window. At
minimum, only reload the affected slice after a write instead of the
whole box. **Effort: M.**

### PF2 — P3 — All tabs stay mounted; every store write notifies all
`home_shell.dart` keeps every tab alive (by design, for scroll position).
Each `ChangeNotifier` `notifyListeners()` rebuilds its page even when the
tab is offstage — `TickerMode` stops animations but not rebuilds.
Coach/calendar/fuel controllers all listen to `LocalStore`-driven
reloads, so a wallet write can cascade rebuilds on hidden tabs.
**Fix:** cheap now; if profiling shows jank, gate rebuilds on
`TickerMode`/visibility or move to lazy `AutomaticKeepAlive`. **Effort: M.**

### PF3 — P3 — `coach_context` rebuilds on every send
`buildCoachContext` walks habits (≤12), notes (7-day window), todos,
calendar, focus, wallet — bounded and capped at 16 KB, so cost is fine,
but it re-reads all source boxes per send. Acceptable; note only.

### Verified good
- Context cap + trim ladder prevents unbounded prompt size.
- Habit streak getters bounded to the builder's 12-habit cap.
- `SegmentPager` + carousel reuse one page stack — no duplicate page
  instances during preview.

---

## 7. UI consistency

### U1 — P3 — A few hard-coded colours outside theme tokens
`fuel_kit.dart:76` `Colors.black.withValues(alpha: 0.05)` (shimmer/
skeleton), `wallet_kit.dart:398` `Colors.transparent` (fine), scattered
`Colors.transparent` are acceptable; the `black@5%` should be a theme
scrim/shimmer token to survive theme changes. **Effort: S.**

### U2 — Verified good
- `AddFab` reused everywhere (`WalletAddFab` wraps it, calendar +
nutrition use it directly).
- `SegmentedSelector`/`SegmentPager` used for Plan/Fuel/Insights;
  swipeable segments per AGENTS.md.
- All three design styles render (statistics pages ×3 covered by tests).
- New strings all `plus_`-prefixed in `app_en.arb` only.

---

## 8. Code quality

### Q1 — P2 — (folds into A1/A2/A3) God files are the dominant quality issue
See A1–A3. `coach_settings_page.dart` (1110) is the worst page file —
four cards + disclosure + section toggles in one file; extract each card.
**Effort: M.**

### Q2 — P3 — Marker-comment convention is working but heavy
410 `// plus:` comments is honest bookkeeping, but files like
`local_store.dart` (62) mean a reviewer can't tell Plus logic from
upstream at a glance. The `PlusStore` extraction (A1) would make the
boundary self-evident. **Effort: covered by A1.**

### Q3 — Verified good
- No `TODO`/`FIXME`/`HACK` in Plus dirs; no `print()` (only two
  `debugPrint`s, see S2).
- Naming is consistent within features; `fuelDayKey` vs `dayKey`
  divergence is documented (see D1).
- Error handling uses typed `CoachException`/`CoachErrorKind`, not bare
  throws, at the coach boundary.

---

## Proposed fix order

**Phase A — correctness & leaks (small, high value):**
1. C1 — dispose guards + send sequencing in `CoachChatController` (M).
2. S1 — `CoachClient.close()` + client reuse (S).
3. C2 — request-sequence token in `CalendarController` (S).
4. D1 — normalize coach-context dates to ISO + boundary test (S).

**Phase B — performance:**
5. PF1 — bounded/batched reads for wallet + nutrition + fuel (M).
6. PF2 — defer offstage rebuilds if profiling warrants (M).

**Phase C — structure (merge-proofing, do before next upstream sync):**
7. A1 — extract `PlusStore` out of `local_store.dart` (L).
8. A2 — split `CoachSession` out of `coach_chat_controller.dart` (M).
9. A3 — extract nav-preview carousel from `home_shell.dart` (M).
10. A4 — sectioned `BackupData` payload (M).

**Phase D — polish:**
11. T1/T2/T3 — fixture SSE test, folder-sync orphan test, settings-toggle
    widget test (S–M each).
12. U1, D2, D3, D4, S2, Q3-docs — small cleanups (S each).
