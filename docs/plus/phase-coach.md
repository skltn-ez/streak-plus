# Phase 4 — AI Coach (v1)

Status: implemented (tag `plus-phase-coach`). Behaviour and safety rules come from
`C:\dev\flightdeck\docs\COACH-PLAN.md` (provider model, context bounds,
suggestion gate, §9.4–9.7) and `PLAN.md` §2.5, §4.5, §9.4–9.6. This phase is
moved ahead of Training in the roadmap (see ROADMAP.md).

> **Amendment (post-ship):** the coach has a single surface — Insights → Coach.
> The ✨ sheet on every tab header and the Today briefing card were removed;
> the daily briefing now sits at the top of the Coach segment (same
> once-per-day caching). §5's briefing location, §6 and the Lane-U mentions
> below describe the original design; where they conflict, this note wins.

## 0. Scope and non-goals

In scope:
- OpenAI-compatible provider management (Settings → Plus → AI coach).
- Bounded, versioned context builder + versioned system prompt.
- Chat UI in a new "Coach" segment of Insights, streaming with fallback.
- ✨ coach sheet reachable from every tab header, aware of its origin screen.
- Daily briefing card on Today (once per day, cached, hidden without provider).
- Coach-proposed target changes shown as confirm cards only.
- Coach name + optional personality setting.

Out of scope (v1):
- Weekly review reports, conversation lists/multiple threads.
- `open_meal_log` / `open_workout` / `create_reminder_proposal` suggestion
  types beyond what the Fuel/wallet surfaces support — see §6.
- Training-workout context (Training phase has not shipped yet).
- Any backend, accounts, sync of chat history across devices beyond the
  existing folder-sync/backup mechanism.

## 1. Providers

Settings → Plus → AI coach → Providers.

- Provider record (Hive, **no key field ever**): `id`, `name`, `baseUrl`,
  `model`, `isActive`, `createdAt`, `updatedAt`.
- API key stored **only** in `flutter_secure_storage` under
  `plus_coach_key_<id>` (add the package via `flutter pub add`; Keystore-backed
  on Android). Keys never enter Hive, logs, backups, prompts, error messages or
  crash output. Deleting a provider deletes its key.
- Exactly one active provider; activating one deactivates the others.
- Base URL must be `https://` (plain `http://` allowed only for
  `localhost`/`127.0.0.1`/`10.0.2.2` dev endpoints). Model and name non-empty;
  key required to save.
- "Test connection": `POST {baseUrl}/chat/completions` with
  `max_tokens: 1`, `messages: [{role: 'user', content: 'hi'}]`, bearer auth,
  ~15 s timeout. Any 2xx = success. Error mapping (plain language):
  unreachable/offline → "could not reach the server"; 401/403 → "API key
  rejected"; 404 → "check the base URL"; 429 → "rate limited, try later";
  timeout → "took too long".
- Zero providers → every coach surface shows an honest setup state; the rest
  of the app is fully unaffected. Everything is off by default.

## 2. Coach settings

Settings → Plus → AI coach:
- Provider list (add/edit/delete/activate/test).
- **Coach name** — free text, default `Coach`, used in all coach UI labels and
  passed to the system prompt as the assistant's name.
- **Personality** — optional free text, max 200 chars, appended to the system
  prompt as a style hint. Safety rules always take priority (stated in the
  prompt itself).
- **Share spending summary with coach** — off by default. When off, wallet
  data is excluded from the context entirely.
- Coach history lives on-device; "Clear history" deletes it (confirm first).

## 3. Context builder

`lib/features/coach/data/coach_context.dart` — a **pure function** +
`CoachContext` model, unit-tested. `context_version: 1`. Assembled only from
in-memory controller/store reads; never raw table dumps; never the API key.
Size-capped ~8 KB serialized (truncate lists, drop oldest detail first).

Contents:
- Profile basics: sex, age, height, activity level, goal, weight unit —
  **no** names or identifiers.
- Current nutrition targets for today (effectiveFrom resolution), labelled as
  the target in effect.
- Weight: latest weight, 7-day average, 28-day trend direction (reuse
  `weight_stats.dart` helpers; label estimate vs recorded).
- Last 7 days nutrition: **complete-marked days only** (unmarked days reported
  as "not marked", never zero), per-day or averaged calories/protein/carbs/fat
  vs the target in effect that day, water total.
- Habits: this week's completion counts per habit (counts, not names of missed
  days beyond what fits; bounded).
- Wallet **only if** "Share spending summary" is on: current-month spent vs
  budget, top category totals. Off → wallet section absent entirely.

Every field labelled fact vs estimate. Missing data is reported as missing,
never invented.

## 4. System prompt

Versioned file `lib/features/coach/prompts/system_prompt_v1.dart` exporting
`SYSTEM_PROMPT_VERSION` and a builder taking coach name + personality. Encodes
PLAN §4.5 tone/rules, §2.5 low-intake/low-weight safety wording (verbatim
spirit: never praise restriction, never shame missed meals, distinguish
unlogged from uneaten, recommend qualified professional for unexplained weight
loss/appetite problems/persistent symptoms, no diagnosis), "not a doctor or
dietitian", single weigh-ins are noise, and the JSON output contract.

## 5. Chat

- Insights tab gains a **Coach** segment alongside the existing statistics
  content. All three statistics pages (classic `statistics_page.dart`,
  `minimal_statistics_page.dart`, `express_statistics_page.dart`) get wrapped
  in `SegmentPager` + `SegmentedSelector` with two segments — Stats and
  Coach — exactly like `FuelPage`/`PlanPage` (`// plus:` marks on upstream
  edits). Express's existing `ExpressTabs` overview/activity structure moves
  inside the Stats segment unchanged.
- Messages stored in Hive (`plus_coach_messages` box) and included in
  backup/folder sync like every other box; **no keys ever**.
- Request: user message → append → build context → `POST
  {base}/chat/completions` `stream: true` → accumulate SSE deltas; on stream
  error or non-SSE response, fall back to one non-stream call. Stop button,
  retry on failure, partial text kept and marked incomplete on mid-stream
  failure. ~60 s total / ~15 s connect timeouts.
- Response validation: lenient JSON parse (fences/whitespace ok),
  `schema_version == 1` required, ≤16 KB, unknown suggestion types/malformed
  payloads rejected; total parse failure → show raw text as a plain message.
- "Clear history" with confirm.
- Empty state when no provider: setup card pointing to Settings.

## 6. Coach sheet (✨)

A ✨ button in every tab header opens a coach bottom sheet that knows which
screen launched it (Today / Plan / Fuel / Wallet / Insights + which Fuel or
Plan segment). The sheet gets a short "about this screen" context string
(e.g. "user is on Fuel → Nutrition") appended to the request context. Same
provider/validation/error rules as chat; sheet is stateless per open (no
persisted thread) in v1 — ASSUMPTION, see report.

## 7. Daily briefing

Card on Today, **only when a provider is configured**:
- Cached briefing for today's `localDate` shows generation time; stale-context
  offers "Refresh" (notes it costs another request).
- No briefing today → "Generate briefing" button; rendering never triggers a
  request; at most one generation per open tap; provider errors keep the last
  good report.
- Stored in `plus_coach_reports` Hive box (kind `daily_briefing`,
  `localDate`, `content`, `contextFingerprint`, `generatedAt`), included in
  backup/sync.

## 8. Suggestions

Coach may propose a **nutrition target change**. The app validates:
- Only target fields the Fuel target model supports (calories, protein, carbs,
  fat) with sane bounds (calories within ±400 of current, macros non-negative).
- Rendered as a confirm card — never auto-applied. Accepting calls the
  existing append-only `FuelController.addTarget` with `effectiveFrom` =
  tomorrow's `localDate`. Declining does nothing. The coach cannot bypass
  this; nothing changes without a tap.

## 9. Data & safety rules (binding)

- Every stored record keeps its own `localDate`; context uses stored dates.
- Unlogged ≠ zero; unmarked days never count as intake.
- Snapshots untouched; targets append-only; the app suggests, the user
  confirms — no automatic changes anywhere.
- No medical diagnosis; PLAN §2.5/§4.5 safety wording takes priority over
  personality and over any model output.
- No analytics, ads, or tracking. Rest of app fully works with zero providers.

## 10. Tests (required)

- Context builder: missing data, size cap, spending toggle on/off, unmarked
  days, weight trend inputs.
- Client: mocked HTTP — streaming parse, non-stream fallback, error mapping
  (400/401/404/429/timeout/offline), key never in body/logs.
- Secure storage: key write/read/delete; assert no `plus_coach_key` value ever
  appears in any Hive box dump.
- Suggestion confirm flow: accept → append-only target appears; decline →
  nothing.
- Briefing cache: once-per-day, fingerprint staleness, hidden without
  provider.
- Backup/folder-sync round-trip for every new box.

## 11. Files (lane ownership — disjoint)

Hive boxes (all `// plus:`, registered in `local_store.dart` init /
`_followMove` / both wipes / accessors, plus `backup_service.dart` and
`folder_sync.dart` merge+remove):
- `plus_coach_providers` — provider records (no keys) — **Lane N**
- `plus_coach_settings` — singleton: coach name, personality, shareSpending,
  disclosureAcceptedAt — **Lane N**
- `plus_coach_messages` — chat history — **Lane U**
- `plus_coach_reports` — briefing cache — **Lane U**

- **Lane N** (network + providers): `lib/services/plus/coach_client.dart`,
  `lib/services/plus/secure_key_store.dart`, `lib/features/coach/data/coach_provider.dart`,
  `lib/features/coach/data/coach_settings.dart`,
  `lib/features/coach/state/coach_providers_controller.dart`,
  `lib/features/coach/pages/coach_settings_page.dart` (+ provider editor
  sheet; all three app styles), rows in the Streak+ section of all three
  `settings` pages, provider/settings box plumbing, tests.
- **Lane X** (context + prompt + suggestions): `lib/features/coach/data/coach_context.dart`,
  `lib/features/coach/data/coach_suggestion.dart`,
  `lib/features/coach/prompts/system_prompt_v1.dart`,
  `lib/features/coach/data/coach_weight_trend.dart` (28-day slope helper),
  context/suggestion tests. Pure — reads controllers passed in as arguments,
  no Hive, no widgets.
- **Lane U** (chat UI + surfaces): `lib/features/coach/pages/coach_chat_page.dart`,
  `lib/features/coach/data/coach_message.dart`,
  `lib/features/coach/data/coach_report.dart`,
  `lib/features/coach/state/coach_chat_controller.dart`,
  `lib/features/coach/widgets/` (message bubble, confirm card, briefing card,
  coach sheet), Insights Coach segment wiring (3 statistics pages),
  Today briefing card, ✨ header buttons, messages/reports box plumbing,
  `CoachController` registration in `main.dart` +
  `test/support/app_harness.dart`, widget tests.

Shared (orchestrator): `lib/l10n/app_en.arb` `plus_coach_*` keys (done),
ROADMAP/report, final integration fixes.

Key facts for implementers (from exploration):
- Habit `completions` keys are `'DD-MM-YYYY'` (`core/extensions/date_extensions.dart`),
  NOT fuel's `'YYYY-MM-DD'` — convert before comparing.
- Complete-day mark = row presence in `NutritionController.logDays`
  (`isDayComplete(localDate)`); averages via `completeDayAverages(days: 7)`.
- Weight: `FuelController.average7d`, `dailyWeights`, `chartSeries`; no
  slope helper exists — Lane X adds a pure least-squares one.
- Wallet: `spentForMonth`, `leftForMonth`, `monthlyBudget`,
  `categoryTotalsForMonth(monthKey)` on `WalletController`.
- Settings has three style pages; the Streak+ section already exists in each
  (`// plus:`) — add the coach row there.
- Style-agnostic kit: reuse `FuelCard`/`FuelButton`/`showFuelSheet`/
  `FuelSheetScaffold` (`features/fuel/widgets/fuel_kit.dart`) or the
  express/minimal/classic primitives directly.
- Provider registration: `main.dart` `_run()` MultiProvider +
  `test/support/app_harness.dart` `pumpScreen`.
- `ACCESS_NETWORK_STATE` stays removed; only INTERNET was added.
