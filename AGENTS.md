# Streak+ — Agent Rules

Streak+ is a **personal fork** of [Streak](https://github.com/InlitX/streak) by InlitX
(GPL-3.0 + attribution term, see `ADDITIONAL_TERMS.md`). It keeps everything Streak
does and adds fitness, nutrition, a wallet and an AI coach.

## Hard rules
- **Never** open pull requests, issues or comments on `InlitX/streak`, and never push to `upstream`.
  Push to `origin` (skltn-ez/streak-plus) only when the owner asks.
- Keep `LICENSE`, `ADDITIONAL_TERMS.md` and all copyright notices. The About screen must show
  **"Based on Streak by InlitX"**.
- Never commit secrets: API keys, keystores, `key.properties`, personal exports or backups.
- You are the worker. Do not delegate to external CLI agents (codex, opencode, agy, claude)
  unless the owner explicitly asks.

## Toolchain (Windows 11, PowerShell, repo at `C:\dev\streak-plus`)
- Flutter is **pinned to upstream's version**: `FLUTTER_VERSION` in `.github/workflows/build-apk.yml`
  (currently 3.41.9). Never upgrade Flutter, Gradle, AGP, Kotlin or plugin versions yourself.
- Checks after every change, all must be green:
  - `flutter analyze` → no issues
  - `flutter test` → all passing
- Release build: `flutter build apk --release --split-per-abi`;
  the phone uses `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`.
- Run `flutter clean` after any Kotlin/Glance change, or you will test the old widget code.
- App id is `com.sira.streakplus` (installs beside the original Streak). The Kotlin
  `namespace`/package stays `com.streak.app` — do not rename it.

## Device install
- After `flutter analyze` + `flutter test` are green and the release APK is built, install it
  on the owner's phone:
  - `adb devices` → pick the physical phone (never `emulator-*`), then
    `adb -s <phone-serial> install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`
- Only `install -r`. NEVER run `adb uninstall`, `pm clear`, or any command that removes app
  data — not even if install fails with a signature mismatch.
- Never install an APK from a red build.
- If the phone is unreachable or the install fails, log the exact error in the phase report
  and continue; do not retry in a loop.
- Mention the install result (success / error) in every phase report.
- Every finished task/phase ends with: analyze + test green → release APK → device install
  attempt → push to `origin`.

## GitHub Releases
- After analyze + FULL test green and the release APK is built, publish the arm64 APK as a
  prerelease on **skltn-ez/streak-plus** (never InlitX/streak):
  `gh release create plus-<YYYYMMDD-HHMM> build\app\outputs\flutter-apk\app-arm64-v8a-release.apk --repo skltn-ez/streak-plus --title "Streak+ <YYYY-MM-DD HH:MM>" --notes "<3–6 line summary>" --prerelease`
- Release-signed APKs from green builds only. Publish even if the phone install fails —
  log the install error in the report and still create the release.

## Fork discipline (keeps upstream merges painless)
- New features live in their own folders: `lib/features/<feature>/{data,state,pages,widgets}`,
  new services in `lib/services/plus/`, tests in `test/plus/`.
- Edit upstream files only when unavoidable (navigation, settings entry points, LocalStore
  registration, backup, manifest). Keep those edits small and mark each with a `// plus:` comment
  so they are easy to find during merges.
- New user-visible strings: add keys to `lib/l10n/app_en.arb` only, prefixed `plus_`, used via
  `context.l10n.plus_xxx`. Never rename or remove existing keys. Don't touch other languages.
- Syncing upstream (owner-triggered): `git fetch upstream; git merge upstream/main`. If
  `FLUTTER_VERSION` changed, stop and tell the owner to switch Flutter before building.

## Follow upstream's architecture (read CONTRIBUTING.md first)
- State: `provider` + `ChangeNotifier` controllers. Storage: `hive_ce` boxes registered in
  `lib/core/database/local_store.dart`. Charts: `fl_chart`. Icons: Lucide. Widgets: Kotlin + Glance.
- Every new Hive box must be included in backup/restore (`services/backup_archive.dart`,
  `backup_service.dart`) **and** folder sync, with a round-trip test.
- UI: reuse the shared kits in `lib/core` (`express/`, `minimal/`, `widgets/`, `app/theme`).
  Streak has several design styles; every new screen must render correctly in all of them.
  No new colour/size constants outside the theme tokens.
- Segmented tab controls (Plan, Fuel, any future segment pages) must be swipeable: wrap the
  pages in `SegmentPager` (`lib/core/widgets/segment_pager.dart`) so a horizontal swipe
  switches segments, the control tracks the finger, taps still work, inner horizontal
  scrollers keep their own gestures, and reduce-motion jumps instantly. Mark edits `// plus:`.
- Reuse the shared segmented control (`SegmentedSelector` /
  `lib/core/widgets/view_selector.dart` / `MinimalSegmented` / `ExpressTabs`) and the
  shared floating action button (`AddFab` / `lib/core/widgets/add_fab.dart`); never create
  new variants.
- Upstream's known traps (CONTRIBUTING.md "Good to know") apply to new code too: bounded
  date walks, no disposing controllers after `await showDialog`, keep `com.dexterous.**` in
  proguard, schedule reminders before syncing widgets, Glance renders max 10 children per Row/Column.
- Add tests for anything touching dates, streaks, completions, schedules, importers, or numbers
  derived from user data. Those are where silent corruption happens.

## Data rules carried over from FLIGHTDECK (apply to all Plus features)
- Every record stores its own `localDate` (YYYY-MM-DD in the user's time zone at the time of
  logging). Never derive it later from a UTC timestamp.
- Unlogged ≠ zero. A day counts toward nutrition averages only if the user marked it complete.
- Snapshots: a logged meal/workout copies the food/template values it used; editing a food,
  recipe or template never changes past logs.
- Targets are append-only with an effective date; history keeps the target that applied then.
- The app may suggest (target changes, progression, coach advice) but never applies a change
  without the user confirming it.
- No medical diagnosis anywhere; safety wording per the FLIGHTDECK spec.

## Network
- Upstream Streak has no INTERNET permission. Plus adds it **once**, in its own commit, for
  opt-in features only (AI coach, SMS parsing fallback). Every network feature is
  off by default, works only after the user enables it, and the rest of the app works offline.
- API keys live in Android secure storage (Keystore-backed), never in Hive, logs, backups or prompts.
- AI lives only in Insights → Coach; no AI entry points on other screens (no ✨ buttons, no
  briefing cards outside that segment).
- No analytics, ads or tracking.

## Live LLM tests
- A disposable test provider is available ONLY via env vars `STREAKPLUS_LLM_BASE`,
  `STREAKPLUS_LLM_MODEL`, `STREAKPLUS_LLM_KEY`.
- Live integration tests live in `test/plus/coach_live_test.dart`, tagged `live`, and skip
  themselves automatically when the env vars are missing. Run them with
  `flutter test --tags live`; a normal `flutter test` must not need the key.
- **NEVER** write the key into any file, test, fixture, log, report or commit message, and
  never print it (mask as `sk-...last4`). Before every push run
  `git grep -n "$env:STREAKPLUS_LLM_KEY"` (PowerShell) — if it matches anything, stop and
  remove it.
- Keep live calls minimal (a few short requests per run) to stay inside the free quota. The
  harness paces requests ~10 s apart; on 429 it waits once (honouring `Retry-After`, max 60 s)
  and retries that single request — a second 429 marks the test skipped as "rate-limited",
  never failed. Do not add more live calls without need.

## Reference specs (read-only)
`C:\dev\flightdeck\docs\` holds the previous app's proven specs: `PLAN.md`, `FEATURES-v1.1.md`,
`FEATURES-v1.2.md`, `FEATURES-v1.3.md`, `COACH-PLAN.md`, `DATABASE.md`. Read them for behaviour and
rules. **Never edit anything in `C:\dev\flightdeck`.** Plus specs live in `docs/plus/` here.

## Workflow and reporting
- Spec first: before building a phase from `docs/plus/ROADMAP.md`, write `docs/plus/<phase>.md`
  and commit it.
- Small tasks, one commit per task, `git add` specific paths (never `git add -A`). Never rewrite
  history or force-push.
- If something fails twice, log it in `docs/plus/TODO.md` as BLOCKED with the error and move on.
- End every report with the pasted last lines of `flutter analyze` and `flutter test`.
