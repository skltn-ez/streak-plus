# Streak+ Roadmap

Goal: one personal app for habits (Streak), body, food, training, an AI coach and a personal
inbox. Order is chosen so it becomes useful daily as early as possible.
Behaviour and rules come from `C:\dev\flightdeck\docs` (read-only). Each phase starts with a
spec in `docs/plus/<phase>.md`.

**Navigation (decided):** bottom bar = **Today · Plan · Fuel · Inbox · Insights** (max 5).
- Today: Streak habits unchanged + mini cards (calories left, today's workout, weight).
- Plan: Streak's Plan timeline and To-Do merged as two segments; workouts and meal slots show in the timeline.
- Fuel: Nutrition · Training · Weight · Progress segments. Icon: flame.
- Inbox: added in Phase 6 (until then the bar has 4 tabs; no placeholder tab).
- Insights: Streak's Stats now; the AI coach joins in Phase 5.
- Settings moves to a gear button top-right; Coach gets a sparkle button top-right on every screen (Phase 5).
- Every tab must work in all of Streak's design styles.
- Wireframes: https://claude.ai/artifact/U9teZpGAFDUYxLjU9frnde

| # | Phase | What ships | Notes |
|---|---|---|---|
| 0 | Foundation | About screen attribution "Based on Streak by InlitX"; new navigation (above); `test/plus/` and `lib/services/plus/` scaffolding; Plus settings section | Keep shell edits isolated and marked `// plus:` |
| 1 | Profile & weight (Fuel) | Profile (sex, age, height, activity, goal), BMR/TDEE estimates labelled as estimates, weight log with kg/lb, 7-day average and trend chart, targets append-only | PLAN §2.1–2.4 |
| 2 | Nutrition | Food library with seeds, meal logging with snapshots, mark day complete, macros vs targets, water, recipes, quick add, favourites/recent, copy meals | PLAN §4.4, FEATURES-v1.1. Consider linking water/meals to existing amount habits instead of duplicating |
| 3 | Training | Beginner programme, template editor with revisions and per-exercise rest, session logging with snapshots, rest timer, progression suggestions (user-confirmed) | PLAN §4.3, FEATURES-v1.1 |
| 4 | Progress | Weekly checks (28-day slope, bands), target proposals, low-intake check-in, maintenance estimate, body measurements | PLAN §2.3–2.6, §4.6, FEATURES-v1.3 |
| 5 | AI coach | OpenAI-compatible providers (base URL, key, model), test connection, context summary (no raw data, no keys), chat + daily briefing, suggestions as confirm cards | COACH-PLAN.md. First phase that adds INTERNET permission |
| 6 | Inbox | Android share target (text, links, images from Instagram etc.), optional screenshot-folder import, local storage, tags/search, AI analysis and summaries via the coach provider | New spec; all processing opt-in |
| 7 | Widgets & polish | Glance widgets for calories/macros and next workout, shareable progress card, final UI pass | Reuse upstream widget plumbing |

## Later (not planned)

- Local-only progress photos (Phase 4).
- Barcode lookup via Open Food Facts, opt-in (Phase 7).

Rules for every phase: follow `AGENTS.md`; Hive boxes + backup + folder sync + round-trip test for
all new data; tests for every date/number rule; `flutter analyze` and `flutter test` green;
release APK builds.
