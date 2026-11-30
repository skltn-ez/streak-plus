# Test stability pass — root causes and fixes

The suite had a recurring set of intermittent failures: `HiveError: Box has
already been closed` surfacing in `celebration_test`, `app_shortcuts_test`,
`focus_controller_test`, `wallet_page_test`, `duplicate_habit_test` and
`day_timeline_test` (timing scattered by ±8 s under parallel load), plus
FocusManager "used after being disposed" and `focus_controller` elapsed-time
drift. This pass fixes the root causes — no longer timeouts, no retries.

## 1. Hive "Box has already been closed"

**Root cause.** `LocalStore` writes are fire-and-forget: dozens of call
sites do `unawaited(LocalStore.writeX(...))` or kick off `guardWrites`
without awaiting. A write whose future completes *after* the test's
`Hive.close()` either throws inside a still-open async gap (surfacing as an
unhandled async error → test failure) or lands on a closed box. Widget-sync
jobs made it visible: `HomeWidgetService.syncSoon` /
`TodosWidgetService.syncSoon` fire a real 700 ms `Timer` that reads
`LocalStore` inside `_encode`, so a timer scheduled by test N could run
after test N's teardown — the "Widget sync failed: HiveError" warnings.

**Fixes.**

- `lib/core/database/local_store.dart`
  - Every box `LocalStore` opens is wrapped in `_TrackedBox`, which counts
    each mutating call (`put`, `delete`, `clear`, `compact`, `flush`,
    `close`, …) as an in-flight write via `_trackWrite`.
  - `_trackWrite` schedules the completion on the **root zone**
    (`Zone.root.run`). This is load-bearing: a write started inside a
    widget test's `FakeAsync` zone would otherwise hold its completion
    hostage until the next `pump`, and `idle()` would never observe the
    count reach zero — `app_shortcuts_test` deadlocked >5 min this way
    before the fix.
  - `idle()` loops until `_writing` is really zero, because a finishing
    write can chain into another one.
  - `boxesOpen` lets background jobs check store liveness before reading.
- `test/support/app_harness.dart`
  - `useEmptyStore()` tearDown awaits `LocalStore.idle()` (2 s cap) before
    `Hive.close()`, so no tracked write is still in flight at close.
  - `coldStart()` drains pending writes the same way before close + init.
  - Each test already gets an isolated temp Hive dir
    (`Directory.systemTemp.createTemp` per `setUp`) — kept as is.
- `lib/services/home_widget_service.dart`,
  `lib/services/todos_widget_service.dart` — `// plus:` guards skip
  `_encode` (which reads `LocalStore`) when the boxes closed during the
  preceding `await`, eliminating the post-teardown sync warnings.

## 2. FocusManager "used after being disposed"

**Root cause.** `flutter_test`'s `postTest` disposes the `FocusManager`.
A widget tree left mounted at test end detaches its `FocusNode`s on the
*next* test's first frame — after the manager is already disposed — and
the detach notification throws. Whether it fired depended on frame timing,
hence the flake.

**Fix.** `pumpScreen` (`test/support/app_harness.dart`) registers a
tearDown that pumps an empty `SizedBox` and one frame **while the
FocusManager is still alive**, so nodes detach cleanly inside the same
test. `scrolling_text_test` mounts no focusables and is unaffected.

## 3. `focus_controller` elapsed-time drift

**Root cause.** `FocusController` read `DateTime.now()` at ~14 sites
(elapsed, phase end, restore, pause/stop banking). Under parallel suite
load real time kept moving between a test's arrange and assert, so
banked-seconds assertions drifted.

**Fix.** `FocusController.clock` — a pinnable
`static DateTime Function() = DateTime.now` (`@visibleForTesting`); every
internal read goes through it. `focus_controller_test` pins it to a fixed
`DateTime` and restores `DateTime.now` in `tearDown`. No production
behaviour change — the default is still wall-clock time.

## 4. `app_shortcuts_test` fixed-delay settle

**Root cause.** `settle()` waited a fixed `Future.delayed(400 ms)` inside
`runAsync`. Under load the save's box writes could still be in flight when
the next chord/assertion ran.

**Fix.** `settle()` now awaits `LocalStore.idle()` (2 s cap) inside
`runAsync` — the write completions live on the real event loop, not the
fake test clock, so `runAsync` is required. Deterministic, and faster when
the store is already idle.

## 5. `nutrition_controller_test` water ordering

**Root cause.** `addWater` stamps `createdAt` with
`DateTime.now().millisecondsSinceEpoch`. Two quick adds can share a
millisecond; `_waterOrder` then falls back to `id.compareTo`, and UUIDs
are random — so `waterOn(day).first` was not reliably the first-added
entry and `removeWater(first)` could remove the 500 ml one (expected 500
remaining, got 250).

**Fix.** The test now removes the entry returned by `addWater` instead of
indexing `waterOn(day).first` — deterministic regardless of same-ms
ordering. Display order for identical timestamps is arbitrary by design
(they are, for all intents, the same moment).

## Verification

- `flutter analyze` → `No issues found!`
- Previously flaky files (`focus_controller_test`, `celebration_test`,
  `day_timeline_test`, `app_shortcuts_test`, `duplicate_habit_test`,
  `island_test`, `test/plus/wallet_page_test.dart`) all green, no
  "Box has already been closed" output.
- Full `flutter test` run 3× consecutively: all green (see phase report).
