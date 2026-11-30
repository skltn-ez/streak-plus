# Streak+ Roadmap

Goal: one personal app for habits (Streak), body, food, training, an AI coach and a personal
inbox. Order is chosen so it becomes useful daily as early as possible.
Behaviour and rules come from `C:\dev\flightdeck\docs` (read-only). Each phase starts with a
spec in `docs/plus/<phase>.md`.

**Navigation (decided):** bottom bar = **Today · Plan · Fuel · Wallet · Insights** (max 5).
- Today: Streak habits unchanged + mini cards in a 2x2 grid (calories left, today's workout, weight, left this month).
- Plan: Streak's Plan timeline and To-Do merged as two segments; workouts and meal slots show in the timeline.
- Fuel: Nutrition · Training · Weight · Progress segments. Icon: flame.
- Wallet: expenses/income vs a monthly budget (Phase 3). Icon: wallet.
- Insights: Streak's Stats now; the AI coach joins in Phase 6.
- Inbox is NOT a tab: it gets an icon with an unread badge in the Today header (Phase 7).
- Settings moves to a gear button top-right; Coach gets a sparkle button top-right on every screen (Phase 6).
- Every tab must work in all of Streak's design styles. Tabs with a segmented control swipe between
  segments via the shared `SegmentPager` (`lib/core/widgets/segment_pager.dart`).
- Wireframes: https://claude.ai/artifact/U9teZpGAFDUYxLjU9frnde

| # | Phase | What ships | Notes |
|---|---|---|---|
| 0 | Foundation | About screen attribution "Based on Streak by InlitX"; new navigation (above); `test/plus/` and `lib/services/plus/` scaffolding; Plus settings section | Keep shell edits isolated and marked `// plus:` |
| 1 | Profile & weight (Fuel) | Profile (sex, age, height, activity, goal), BMR/TDEE estimates labelled as estimates, weight log with kg/lb, 7-day average and trend chart, targets append-only | PLAN §2.1–2.4 |
| 2 | Nutrition | Food library with seeds, meal logging with snapshots, mark day complete, macros vs targets, water, recipes, quick add, favourites/recent, copy meals | PLAN §4.4, FEATURES-v1.1. Done |
| 3 | Wallet | Expense/income transactions with preset categories, "Left this month" vs one monthly budget, budget notifications at 80%/100%, Today 2x2 mini cards, Insights spending segment | New spec `docs/plus/phase-3.md` |
| 4 | Training | Beginner programme, template editor with revisions and per-exercise rest, session logging with snapshots, rest timer, progression suggestions (user-confirmed) | PLAN §4.3, FEATURES-v1.1 |
| 5 | Progress | Weekly checks (28-day slope, bands), target proposals, low-intake check-in, maintenance estimate, body measurements | PLAN §2.3–2.6, §4.6, FEATURES-v1.3 |
| 6 | AI coach | OpenAI-compatible providers (base URL, key, model), test connection, context summary (no raw data, no keys), chat + daily briefing, suggestions as confirm cards, opt-in spending summary (category totals only) | COACH-PLAN.md. First phase that adds INTERNET permission |
| 7 | Inbox | Android share target (text, links, images from Instagram etc.), optional screenshot-folder import, local storage, tags/search, AI analysis and summaries via the coach provider; icon + unread badge in Today header (not a tab) | New spec; all processing opt-in |
| 8 | Widgets & polish | Glance widgets for calories/macros and next workout, shareable progress card, final UI pass | Reuse upstream widget plumbing |
| 9 | SMS reader + accounts | READ_SMS opt-in, on-device pattern parsing for Nepali banks/wallets (eSewa, Khalti, IME Pay etc.), optional AI fallback (opt-in, sends text off-device), review queue (never auto-save), ignore OTP/promo SMS; small accounts section with income/expense by source | Final phase; SMS permission added in its own commit |

## Later (not planned)

- Local-only progress photos (Phase 4).
- Barcode lookup via Open Food Facts, opt-in (Phase 7).

Rules for every phase: follow `AGENTS.md`; Hive boxes + backup + folder sync + round-trip test for
all new data; tests for every date/number rule; `flutter analyze` and `flutter test` green;
release APK builds.
