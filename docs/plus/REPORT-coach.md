# Phase 4 Report — AI Coach

## TL;DR
Phase 4 (AI coach) is complete and green: `flutter analyze` reports no
issues and `flutter test` passes 933 tests (2 skipped — the same
DST/environment skips as before). Release APKs built for all three ABIs.
The coach is fully opt-in: with zero providers configured every surface
shows an honest setup state and the rest of the app is untouched. API
keys live only in `flutter_secure_storage` (Keystore-backed) — never in
Hive, logs, backups, prompts or crash output. First phase to add the
INTERNET permission (its own commit, coach-only).

## Commits (oldest → newest)
- `15f36b8` docs(plus): phase-4 AI coach spec; coach moves ahead of Training
- `6081d2e` plus: INTERNET permission for opt-in AI coach only
- `612f0d8` plus: coach deps — http + flutter_secure_storage
- `54fe8a5` plus: coach l10n strings
- `bb6ca9c` docs(plus): coach spec — lane file ownership and integration facts
- `e98eda2` feat(plus): coach context builder, prompt v1 and suggestion validation (Lane X)
- `b1ee11a` feat(plus): coach providers, secure key store, chat client, settings UI (Lane N)
- `bf0815b` feat(plus): coach chat controller, message/report stores, disclosure gate (Lane U)
- `a6e7cda` feat(plus): coach chat UI, Insights segment, sparkle sheet, Today briefing (Lane U)
- `59627f1` plus: pin flutter_secure_storage 9.2.4 — 10.x needs Java 17, toolchain is 11

## What each lane did

### Pre-work (orchestrator)
1. `ROADMAP.md`: AI coach moved to Phase 4 (before Training); phases
   renumbered 5–8; nav notes updated (coach joins Insights + sparkle in
   Phase 4).
2. `docs/plus/phase-coach.md`: full spec — providers, settings, context
   builder, prompt, chat, sheet, briefing, suggestions, data rules, lane
   file ownership.
3. INTERNET permission in `AndroidManifest.xml`, its own commit, `// plus:`
   comment; `ACCESS_NETWORK_STATE` stays removed.
4. `flutter pub add http flutter_secure_storage` (http 1.6.0,
   flutter_secure_storage 10.3.4) + ~80 `plus_coach_*` strings in
   `app_en.arb` only.

### Lane X — context + prompt + suggestions (`e98eda2`)
- `coach_context.dart`: pure `buildCoachContext` → versioned (`context_version: 1`)
  JSON ≤ 8 KB. Sections: profile (no identifiers), today's target,
  weight (latest + 7-day avg + 28-day least-squares trend, fact vs
  estimate labels), last-7-day nutrition (**marked days only** — unmarked
  reported `"not_marked"`, never zero; per-day target resolved for THAT
  day), habits week (Monday-start, `isDoneOn` predicate so the
  'DD-MM-YYYY'↔'YYYY-MM-DD' conversion is tested), wallet ONLY when the
  caller passes it (share-spending gate). §2.5 `low_intake` (≥3 marked
  days <75% of that day's target) and `weight_falling` flags emitted.
  Progressive trimming enforces the 8 KB cap.
- `coach_weight_trend.dart`: least-squares slope kg/week over 28 days,
  ±0.10 deadband, ≥2 logged days required.
- `coach_suggestion.dart`: `parseCoachJson` (lenient fences, 16 KB cap,
  `schema_version==1`, plain-message fallback) + `target_change`
  validation (calories ±400 of current, macros 0–500 g, ≥1 field).
- `system_prompt_v1.dart`: `SYSTEM_PROMPT_VERSION=1`,
  `buildSystemPromptV1(coachName, personality)` — PLAN §4.5 tone, §2.5
  safety wording, no diagnosis, personality appended after safety with
  explicit priority note, JSON output contract.
- 43 tests.

### Lane N — providers + client (`b1ee11a`)
- `secure_key_store.dart`: `FlutterSecureStorage` wrapper, keys under
  `plus_coach_key_<id>`, injectable for tests.
- `coach_provider.dart` / `coach_settings.dart`: Hive models (no key
  field ever); https-only validation (http allowed for
  localhost/127.0.0.1/10.0.2.2).
- `coach_client.dart`: injectable `http.Client`; `chat()` streams SSE
  deltas via `onDelta` with one non-stream fallback (partial kept +
  `incomplete` on mid-stream failure); `testConnection()` 1-token ping;
  typed `CoachException` kinds mapped to plain-language l10n; ~60 s/15 s
  timeouts; key never in body/logs/errors.
- `CoachProvidersController`: CRUD, single-active invariant, key
  write/delete through secure store only, `clientFor()` reads the key at
  call time, coach settings (name/personality/share-spending/disclosure).
- `coach_settings_page.dart` in all three styles + "AI coach" row in the
  Streak+ section of all three settings pages; provider editor sheet with
  test-connection inline errors.
- Boxes `plus_coach_providers` + `plus_coach_settings` registered in
  `local_store.dart` (+ init/_followMove/wipes/accessors), backup +
  folder-sync (providers per-id merge, settings LWW by updatedAt).
- Tests: client (mocked HTTP: stream, fallback, all error kinds,
  key-never-in-errors), controller (CRUD, single-active, secret asserted
  absent from all Hive boxes), backup round-trip.

### Lane U — chat + surfaces (`bf0815b`, `a6e7cda`)
- `coach_message.dart`/`coach_report.dart` models; `CoachChatController`
  (726 lines): shared instance for segment + sheet + briefing; send →
  context snapshot → system prompt + context JSON (+ `current_screen`
  from the sheet) → stream → `parseCoachJson` → stored assistant message
  with validated suggestions; stop/retry/clear-history; §9.7 disclosure
  gate before the first-ever request; briefing once-per-day cache with
  sha256 context fingerprint + stale→Refresh; provider errors never
  delete stored data.
- Suggestions: confirm card only; accept → append-only
  `FuelController.addTarget` effective TOMORROW (unchanged macros filled
  from current target); decline persisted on the message.
- Insights: all three statistics pages wrapped in `SegmentPager` +
  `SegmentedSelector` — Stats | Coach (`// plus:`).
- ✨ `CoachSheetButton` in every tab header (Today, Plan per-segment,
  Fuel per-segment, Wallet, Insights) → `showCoachSheet` with origin
  screen; ephemeral per-open controller (`persist:false`).
- Today: `CoachBriefingCard` under the header — hidden without a
  provider, generate-on-tap only, cached + stale refresh, error keeps
  last report.
- Boxes `plus_coach_messages` + `plus_coach_reports` in local_store +
  backup + folder-sync; `CoachProvidersController` +
  `CoachChatController` registered in `main.dart` and the test harness.
- Tests: chat controller (17), widgets/briefing/sheet (7), extended
  backup round-trip for the two new boxes.

## ASSUMPTIONS
- **Coach sheet shares the main conversation** — v1 spec left this open;
  the sheet uses an ephemeral in-memory controller (`persist:false`) so
  sheet chats don't pollute history, while the Insights segment keeps the
  persisted thread. `current_screen` still rides in every context.
- **Briefing asks for plain text, not JSON** — the briefing prompt
  requests prose; `parseCoachJson` still runs so a JSON envelope degrades
  gracefully to its `message` field.
- **First provider auto-activates** — honest default for single-provider
  setup; user can switch/deactivate.
- **Secure keys survive `wipeEverything`** — wipes cover Hive only;
  orphaned keys are removed on provider delete / folder-sync removal.
  Logged for a possible future "reset coach data" action.
- **No History section on the settings page** — "Clear history" lives in
  the chat page app bar (confirm dialog), which satisfies the spec.
- **Personality >200 chars** is rejected at save with the l10n error
  (AppTextField has no maxLength; enforced in the controller too).
- **`http` kept as a direct dependency** (was transitive); streaming uses
  `http.StreamedResponse` + `onDelta` callback rather than a Stream API —
  documented in `coach_client.dart`.
- **Insights segment retrofit**: express statistics' inner
  overview/activity `ExpressTabs` stays inside the Stats segment
  unchanged; the shared `SegmentedSelector` is the segment control in
  all three styles per AGENTS.md.

## BLOCKED
- None remaining. (Recovered errors: Lane N/X subagents reported transient
  connection notifications but completed; diffs reviewed normally.)
- Resolved: first release build failed — `flutter_secure_storage` 10.3.4
  uses Java 17 features but `android/build.gradle.kts` pins all
  subprojects to Java 11. Fixed by pinning `flutter_secure_storage:
  9.2.4` (`59627f1`); rebuild green.

## Flaky tests (explained)
- `large_font_test "today classic fits"` failed once on a real 3.5 px
  AppBar overflow caused by the ✨ button — FIXED by tightening the
  spacing around it (commit included in `a6e7cda`).
- Three full-suite runs each showed ONE different random failure
  (`celebration_test` post-teardown HiveError, `focus_controller_test`
  timing ±8 s, `wallet_page_test` snackbar timing, `duplicate_habit_test`
  finder timing). Every one passes in isolation and the final full run
  is fully green — pre-existing suite-load flakes, not coach-related.
  The recurring "Box has already been closed" warnings after teardown
  are pre-existing async-write noise also present before this phase.
- **Skipped tests (2)**: same environmental DST skips as Phase 3
  (`dst_test.dart` needs a clock that changes; unrelated).

## Device test checklist
- [ ] Settings → Streak+ → AI coach: add provider (name, https base URL,
      model, key), Test connection → success; bad URL / wrong key /
      rate-limit / offline show the plain-language errors.
- [ ] Coach name + personality save; share-spending toggle off by
      default; over-200 personality rejected.
- [ ] Insights → Coach segment (swipeable Stats|Coach): first send shows
      the disclosure dialog; accept → message streams; stop button;
      retry on failure; history persists across restart; Clear history
      confirms and empties.
- [ ] ✨ button on Today/Plan/Fuel/Wallet/Insights opens the sheet naming
      the origin screen (incl. Fuel/Plan sub-segments).
- [ ] Today briefing card: hidden with no provider; Generate once,
      cached with timestamp, Refresh when data changed, error keeps
      last report.
- [ ] Coach `target_change` suggestion → confirm card → Accept adds an
      append-only target effective tomorrow; Decline persists.
- [ ] Spending summary absent from context when toggle off.
- [ ] API key never appears in Hive boxes, backups, or logs (verify via
      backup export inspection).
- [ ] Whole app works with zero providers configured.

## Verification output (tails)

`flutter analyze`:
```
Analyzing streak-plus...
No issues found! (ran in 9.4s)
```

`flutter test`:
```
04:11 +933 ~2: All tests passed!
```
(933 passed, 2 skipped — DST/environment skips noted above.)

`flutter build apk --release --split-per-abi`:
```
√ Built build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk (42.4MB)
√ Built build\app\outputs\flutter-apk\app-arm64-v8a-release.apk (43.8MB)
√ Built build\app\outputs\flutter-apk\app-x86_64-release.apk (45.1MB)
```

`adb devices` (device install attempt):
```
List of devices attached
adb-RZ8W40GBDSA-9WxFDU (2)._adb-tls-connect._tcp	device
adb-RZ8W40GBDSA-9WxFDU._adb-tls-connect._tcp	device
```

`adb -s adb-RZ8W40GBDSA-9WxFDU._adb-tls-connect._tcp install -r …\app-arm64-v8a-release.apk`:
```
Performing Streamed Install
Success
```
