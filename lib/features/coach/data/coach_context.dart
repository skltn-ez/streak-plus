import 'dart:convert';

import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/coach/data/coach_weight_trend.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';

/// AI-coach context builder (Streak+ phase-coach §3, FLIGHTDECK
/// COACH-PLAN §3).
///
/// **Pure Dart**: no Flutter widgets, no Hive/LocalStore, no
/// BuildContext, no network. Callers snapshot controller state into
/// [CoachContextInput] and pass `today` (usually `AppClock.today()`).

/// Hard cap on the serialized context, per spec ~16 KB (context
/// expansion — habits/todos/calendar/focus joined the older sections).
const coachContextMaxBytes = 16 * 1024;

/// Context schema version sent to the model. v2 added the habits
/// detail/notes, todos, calendar and focus sections plus per-section
/// sharing toggles.
const coachContextVersion = 2;

/// Bounds that keep the serialized context small.
const _maxHabits = 12;
const _maxCategories = 8;
const _maxNameChars = 40;
const _maxDescriptionChars = 120;
const _maxNoteChars = 160;
const _maxTodoTitleChars = 60;
const _maxTodoBodyChars = 160;
const _maxTodoTags = 4;
const _maxOpenTodos = 25;
const _maxDoneTodos = 10;
const _maxDayEvents = 8;
const _maxHabitNotes = 5;
const _nutritionWindowDays = 7;

/// One day's nutrition snapshot for the context. [marked] mirrors
/// `NutritionController.isDayComplete(localDate)` — only marked days may
/// carry totals into averages; unmarked days are reported as
/// `"not_marked"`, never zero.
class CoachDayNutrition {
  const CoachDayNutrition({
    required this.localDate,
    required this.marked,
    this.kcal = 0,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.waterMl = 0,
  });

  /// 'YYYY-MM-DD'.
  final String localDate;

  /// True when the user marked the day fully logged.
  final bool marked;

  /// Day totals — meaningful only when [marked] is true (a marked day
  /// with no meals is a real zero; an unmarked day is "not marked").
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;

  /// Water logged that day, ml. Water is tracked independently of the
  /// day-complete mark.
  final int waterMl;
}

/// One day note attached to a habit (Streak+ context expansion). The
/// builder keeps only notes whose [date] falls inside the 7-day window
/// ending at `today`, newest first, capped at [_maxHabitNotes].
class CoachHabitNoteInput {
  const CoachHabitNoteInput({required this.date, required this.text});

  /// 'YYYY-MM-DD' local date of the note.
  final String date;

  /// Note body (clipped to [_maxNoteChars] in the output).
  final String text;
}

/// One habit's weekly completion signal plus the detail the coach needs
/// to talk about it (context expansion). The caller adapts `Habit` into
/// this; the builder converts each 'YYYY-MM-DD' window day to a
/// [DateTime] and calls [isDoneOn] — habit `completions` keys are
/// 'DD-MM-YYYY', a different format the caller never has to handle.
class CoachHabitInput {
  const CoachHabitInput({
    required this.name,
    required this.isDoneOn,
    this.description = '',
    this.category = '',
    this.schedule = '',
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.notes = const [],
  });

  /// Display name (truncated to [_maxNameChars] in the output).
  final String name;

  /// `habit.isCompletedOn(date)` — returns whether the habit counts as
  /// done on that calendar day.
  final bool Function(DateTime date) isDoneOn;

  /// `habit.description` — clipped to [_maxDescriptionChars].
  final String description;

  /// `habit.category` label/id as stored — clipped in the output.
  final String category;

  /// Free-text schedule label computed by the caller ('daily',
  /// 'Mon, Wed', 'every 3 days'…) — emitted verbatim, clipped.
  final String schedule;

  /// `habit.currentStreak` / `habit.longestStreak`.
  final int currentStreak;
  final int bestStreak;

  /// Recent day notes; filtered to the 7-day window by the builder.
  final List<CoachHabitNoteInput> notes;
}

/// One to-do for the context (context expansion). The builder splits
/// [done] items into "completed in the last 7 days" (titles only) and
/// open items (title + notes + due + tags).
class CoachTodoInput {
  const CoachTodoInput({
    required this.title,
    this.notes = '',
    this.dueDate,
    this.tags = const [],
    this.done = false,
    this.doneAt,
  });

  /// `Todo.title` — first line of the text.
  final String title;

  /// `Todo.body` — the remaining lines (the item's notes/description).
  final String notes;

  /// `Todo.due` as 'YYYY-MM-DD', or null when the item has no due date.
  final String? dueDate;

  /// `Todo.tags` — clipped and capped at [_maxTodoTags].
  final List<String> tags;

  /// `Todo.done`.
  final bool done;

  /// `Todo.doneAt` — only completions inside the 7-day window are
  /// reported (titles only).
  final DateTime? doneAt;
}

/// One calendar event for the context (context expansion). The caller
/// supplies events overlapping today/tomorrow from the SELECTED
/// calendars only; the builder buckets them into `today`/`tomorrow`.
class CoachCalendarEventInput {
  const CoachCalendarEventInput({
    required this.title,
    required this.start,
    required this.end,
    this.allDay = false,
    this.location = '',
  });

  /// `Event.title`.
  final String title;

  /// `Event.startDate` (local).
  final DateTime start;

  /// `Event.endDate` (local, half-open).
  final DateTime end;

  /// `Event.isAllDay` — all-day events report no clock times.
  final bool allDay;

  /// `Event.location`.
  final String location;
}

/// One focus session for the context (context expansion). The builder
/// keeps sessions whose local start date falls inside the same week
/// window as `habits_week` and reports count + total minutes.
class CoachFocusSessionInput {
  const CoachFocusSessionInput({
    required this.startedAt,
    required this.seconds,
  });

  /// `FocusSession.startedAt` (local).
  final DateTime startedAt;

  /// `FocusSession.seconds`.
  final int seconds;
}

/// Per-section sharing toggles from coach settings ("What the coach can
/// see"). The caller maps `CoachSettings` onto this; the builder drops a
/// section entirely when its flag is false even if the input carries
/// data. All default ON — spending is the historical opt-in and stays
/// gated by [CoachContextInput.wallet] being null as well.
class CoachContextSections {
  const CoachContextSections({
    this.habits = true,
    this.todos = true,
    this.calendar = true,
    this.focus = true,
    this.spending = true,
  });

  /// Habits & notes (`habits_week`).
  final bool habits;

  /// To-dos (`todos`).
  final bool todos;

  /// Calendar events (`calendar`).
  final bool calendar;

  /// Focus sessions (`focus_week`).
  final bool focus;

  /// Spending summary (`wallet`) — AND-ed with `wallet != null`.
  final bool spending;
}

/// One wallet category total for the spending summary.
class CoachWalletCategory {
  const CoachWalletCategory({required this.label, required this.total});

  /// Category label supplied by the caller (already localized); truncated
  /// in the output. Never an internal id.
  final String label;

  /// Expense total for the month, whole NPR.
  final int total;
}

/// Optional spending summary — populated by the caller ONLY when the
/// user enabled "Share spending summary with coach". When null the wallet
/// section is absent from the context entirely.
class CoachWalletInput {
  const CoachWalletInput({
    required this.month,
    required this.budget,
    required this.spent,
    this.categories = const [],
  });

  /// 'YYYY-MM' the figures cover.
  final String month;

  /// `WalletController.monthlyBudget` (0 = unset).
  final int budget;

  /// `WalletController.spentForMonth(month)`.
  final int spent;

  /// Top category totals, already sorted desc by the caller
  /// (`categoryTotalsForMonth`). Capped at [_maxCategories].
  final List<CoachWalletCategory> categories;
}

/// Immutable bundle of controller snapshots the builder needs. Every
/// field is plain data or a pure predicate — nothing here touches Hive,
/// widgets or the network.
class CoachContextInput {
  const CoachContextInput({
    this.profile,
    this.latestWeight,
    this.average7dKg,
    this.weightUnit = PlusProfile.weightUnitKg,
    this.dailyWeights = const {},
    this.targets = const [],
    this.nutritionDays = const [],
    this.habits = const [],
    this.habitWeekStart = DateTime.monday,
    this.wallet,
    this.sections = const CoachContextSections(),
    this.todos = const [],
    this.calendarEvents,
    this.focusSessions = const [],
  });

  /// `FuelController.profile` (null until the user sets one up).
  final PlusProfile? profile;

  /// `FuelController.latestWeight`.
  final WeightEntry? latestWeight;

  /// `FuelController.average7d`.
  final double? average7dKg;

  /// `FuelController.weightUnit` ('kg'|'lb').
  final String weightUnit;

  /// `FuelController.dailyWeights` ('YYYY-MM-DD' → kg) for the 28-day
  /// trend.
  final Map<String, double> dailyWeights;

  /// `FuelController.targets` — the builder resolves which row applies
  /// to each reported day via [resolveNutritionTarget].
  final List<NutritionTarget> targets;

  /// Per-day nutrition for the window around `today`; days missing from
  /// this list are reported as "not_marked".
  final List<CoachDayNutrition> nutritionDays;

  /// Habits to summarize for the current week.
  final List<CoachHabitInput> habits;

  /// First weekday of the habit week (1 = Monday … 7 = Sunday), matching
  /// `Habit.weekStart`.
  final int habitWeekStart;

  /// Spending summary — null unless the user shares it.
  final CoachWalletInput? wallet;

  /// Per-section sharing toggles; a false flag drops that section from
  /// the output entirely.
  final CoachContextSections sections;

  /// To-dos snapshot (context expansion) — open items plus items
  /// completed inside the 7-day window. Empty when the user has none.
  final List<CoachTodoInput> todos;

  /// Calendar events overlapping today/tomorrow from the SELECTED
  /// calendars — null when calendar sync is disabled or permission is
  /// not granted (the `calendar` section is then absent entirely).
  final List<CoachCalendarEventInput>? calendarEvents;

  /// Focus sessions (context expansion); the builder keeps the ones
  /// inside the week window and reports count + total minutes.
  final List<CoachFocusSessionInput> focusSessions;
}

/// The built context: a JSON-serializable map guaranteed ≤
/// [coachContextMaxBytes] when encoded.
class CoachContext {
  CoachContext._(this._map);

  final Map<String, Object?> _map;

  /// The serializable context object (`context_version`,
  /// `generated_for_local_date`, sections). Send this to the model.
  Map<String, Object?> toMap() => _map;

  /// `jsonEncode(toMap())`.
  String toJson() => jsonEncode(_map);

  /// UTF-8 byte length of [toJson] — always ≤ [coachContextMaxBytes].
  int get utf8Length => utf8.encode(toJson()).length;
}

int _ageYears(String birthDate, DateTime today) {
  final birth = fuelDayDate(birthDate);
  var age = today.year - birth.year;
  final beforeBirthday = today.month < birth.month ||
      (today.month == birth.month && today.day < birth.day);
  if (beforeBirthday) age--;
  return age;
}

String _clip(String value, [int max = _maxNameChars]) =>
    value.length <= max ? value : value.substring(0, max);

/// plus: audit D1 — day keys reach the coach boundary in BOTH stored
/// formats: Plus fuel records use 'YYYY-MM-DD' while upstream habit
/// notes/completions use 'DD-MM-YYYY'. Everything the model sees is
/// normalized to ISO here — callers may pass either, and unparseable
/// values normalize to null so they are dropped rather than leaked.
final _upstreamDayKeyPattern = RegExp(r'^\d{2}-\d{2}-\d{4}$');

String? _isoDayKey(String raw) {
  if (isFuelDayKey(raw)) return raw;
  if (_upstreamDayKeyPattern.hasMatch(raw)) {
    try {
      return fuelDayKey(parseDayKey(raw));
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// Returns [target] with [NutritionTarget.effectiveFrom] normalized to
/// ISO, or the same instance when it already is.
NutritionTarget _isoTarget(NutritionTarget target) {
  final iso = _isoDayKey(target.effectiveFrom);
  if (iso == null || iso == target.effectiveFrom) return target;
  return NutritionTarget(
    id: target.id,
    effectiveFrom: iso,
    calories: target.calories,
    proteinG: target.proteinG,
    carbsG: target.carbsG,
    fatG: target.fatG,
    createdAt: target.createdAt,
  );
}

/// Builds the bounded, versioned coach context.
///
/// Sections (each leaf group carries `"basis": "recorded" | "estimate"`):
/// - `profile` — sex, age, height, activity, weight unit, goal weight.
///   No names or identifiers. Absent when no profile exists.
/// - `targets` — the nutrition target in effect today. Absent when none.
/// - `weight` — latest weigh-in + 7-day average (recorded) and the
///   28-day least-squares trend (estimate).
/// - `nutrition_7d` — the last 7 days ending [today]: marked days carry
///   kcal/protein/carbs/fat + water; unmarked days say `"not_marked"`.
///   Includes marked-day averages and the §2.5 low-intake flag.
/// - `habits_week` — per-habit detail (name, description, category,
///   schedule, streaks), done-day count + 7 booleans for the week
///   containing [today], and day notes from the last 7 days. Present
///   only when `sections.habits` is on.
/// - `todos` — open items (title, notes, due, tags) plus titles of
///   items completed in the last 7 days. Present only when
///   `sections.todos` is on.
/// - `calendar` — today's and tomorrow's events from the selected
///   calendars (title, time, location). Present only when
///   `sections.calendar` is on AND [CoachContextInput.calendarEvents]
///   is non-null (sync enabled + permission granted).
/// - `focus_week` — focus session count + total minutes for the week
///   containing [today]. Present only when `sections.focus` is on.
/// - `wallet` — present ONLY when [CoachContextInput.wallet] is set AND
///   `sections.spending` is on.
/// - `flags` — `low_intake` (≥3 marked days under 75% of that day's
///   target) and `weight_falling` for the prompt's neutral check-in rule.
///
/// Missing data is reported as missing/absent — never invented. The
/// result is trimmed until its JSON encoding fits [coachContextMaxBytes]
/// — today/this-week data survives longest; habit notes are trimmed
/// oldest-first before any title or summary is dropped.
CoachContext buildCoachContext({
  required CoachContextInput input,
  required DateTime today,
}) {
  final todayKey = fuelDayKey(today);
  final base = DateTime(today.year, today.month, today.day);

  // plus: audit D1 — normalize every caller-supplied day key to ISO
  // once, up front, so resolution, window matching, sorting and the
  // emitted JSON all agree regardless of which format the caller read
  // from storage.
  final nutritionTargets = [
    for (final t in input.targets) _isoTarget(t),
  ];
  final dailyWeights = {
    for (final e in input.dailyWeights.entries)
      if (_isoDayKey(e.key) case final key?) key: e.value,
  };

  Map<String, Object?>? profile;
  final p = input.profile;
  if (p != null) {
    profile = {
      'basis': 'recorded',
      'sex': p.sex,
      'age_years': p.birthDate == null ? null : _ageYears(p.birthDate!, base),
      'height_cm': p.heightCm,
      'activity_key': p.activityKey,
      'weight_unit': input.weightUnit,
      if (p.targetWeightKg != null) 'target_weight_kg': p.targetWeightKg,
    };
  }

  final currentTarget =
      resolveNutritionTarget(nutritionTargets, todayKey);
  final targets = currentTarget == null
      ? null
      : {
          'basis': 'recorded_target',
          'effective_from': currentTarget.effectiveFrom,
          'calories': currentTarget.calories,
          'protein_g': currentTarget.proteinG,
          'carbs_g': currentTarget.carbsG,
          'fat_g': currentTarget.fatG,
        };

  // ---- weight -----------------------------------------------------------
  final weight = <String, Object?>{
    if (input.latestWeight != null)
      'latest_weigh_in': {
        'basis': 'recorded',
        'kg': input.latestWeight!.weightKg,
        'local_date':
            _isoDayKey(input.latestWeight!.localDate) ??
                input.latestWeight!.localDate,
      },
    if (input.average7dKg != null)
      'average_7d_kg': {'basis': 'recorded', 'value': input.average7dKg},
    'trend_28d': () {
      final trend = analyzeWeightTrend(dailyWeights, today: base);
      return {
        'basis': 'estimate',
        'slope_kg_per_week': trend.slopeKgPerWeek,
        'direction': trend.direction.name,
        'logged_days': trend.loggedDays,
        'has_enough_data': trend.hasEnoughData,
      };
    }(),
    'unit': input.weightUnit,
  };

  // ---- nutrition: last 7 days -------------------------------------------
  final byDay = {
    for (final d in input.nutritionDays)
      _isoDayKey(d.localDate) ?? d.localDate: d,
  };
  final windowKeys = [
    for (var i = _nutritionWindowDays - 1; i >= 0; i--)
      fuelDayKey(DateTime(base.year, base.month, base.day - i)),
  ];

  var markedCount = 0;
  var lowIntakeDays = 0;
  var sumKcal = 0.0;
  var sumProtein = 0.0;
  var sumCarbs = 0.0;
  var sumFat = 0.0;
  final dayEntries = <Map<String, Object?>>[];

  for (final key in windowKeys) {
    final day = byDay[key];
    final marked = day?.marked ?? false;
    if (!marked) {
      dayEntries.add({'date': key, 'status': 'not_marked'});
      continue;
    }
    markedCount++;
    sumKcal += day!.kcal;
    sumProtein += day.proteinG;
    sumCarbs += day.carbsG;
    sumFat += day.fatG;

    // §2.5: each marked day is compared with the target in effect THAT
    // day, not today's target.
    final dayTarget =
        resolveNutritionTarget(nutritionTargets, key);
    if (dayTarget != null && dayTarget.calories > 0) {
      if (day.kcal < dayTarget.calories * 0.75) lowIntakeDays++;
    }

    dayEntries.add({
      'date': key,
      'status': 'marked',
      'kcal': day.kcal.round(),
      'protein_g': day.proteinG.round(),
      'carbs_g': day.carbsG.round(),
      'fat_g': day.fatG.round(),
      'water_ml': day.waterMl,
      if (dayTarget != null) 'target_kcal': dayTarget.calories,
    });
  }

  final lowIntake = lowIntakeDays >= 3;
  final trend = analyzeWeightTrend(dailyWeights, today: base);

  final nutrition = <String, Object?>{
    'basis': 'recorded',
    'window_end': todayKey,
    'days_marked': markedCount,
    'days': dayEntries,
    'averages': markedCount == 0
        ? null
        : {
            'basis': 'estimate',
            'kcal': (sumKcal / markedCount).round(),
            'protein_g': (sumProtein / markedCount).round(),
            'carbs_g': (sumCarbs / markedCount).round(),
            'fat_g': (sumFat / markedCount).round(),
            'over_marked_days': markedCount,
          },
    'low_intake_flag': lowIntake,
  };

  final windowSet = windowKeys.toSet();

  // ---- habits: week containing today -------------------------------------
  // Monday(1)…Sunday(7) start, matching Habit.weekStart.
  final weekStartOffset = (base.weekday - input.habitWeekStart + 7) % 7;
  final weekStart = DateTime(
    base.year,
    base.month,
    base.day - weekStartOffset,
  );
  final weekEnd = DateTime(
    weekStart.year,
    weekStart.month,
    weekStart.day + 7,
  );

  Map<String, Object?>? habitsWeek;
  if (input.sections.habits) {
    final habitEntries = <Map<String, Object?>>[];
    for (final habit in input.habits.take(_maxHabits)) {
      final doneDays = <bool>[];
      var done = 0;
      for (var i = 0; i < 7; i++) {
        final day = DateTime(
          weekStart.year,
          weekStart.month,
          weekStart.day + i,
        );
        final isDone = habit.isDoneOn(day);
        doneDays.add(isDone);
        if (isDone) done++;
      }
      // Day notes inside the same 7-day window, newest first — the cap
      // trims the oldest notes before anything else gives way. Note
      // dates arrive in either stored format; _isoDayKey normalizes
      // once so filter, sort and the emitted 'date' all agree (D1).
      final noteDates = [
        for (final n in habit.notes) _isoDayKey(n.date),
      ];
      final noted = [
        for (var i = 0; i < habit.notes.length; i++)
          if (noteDates[i] != null && windowSet.contains(noteDates[i]!)) i,
      ]..sort((a, b) {
          final byDate = noteDates[b]!.compareTo(noteDates[a]!);
          return byDate != 0 ? byDate : a.compareTo(b);
        });
      habitEntries.add({
        'name': _clip(habit.name),
        'done_days': done,
        'days': doneDays,
        if (habit.description.trim().isNotEmpty)
          'description': _clip(habit.description.trim(), _maxDescriptionChars),
        if (habit.category.isNotEmpty) 'category': _clip(habit.category),
        if (habit.schedule.isNotEmpty)
          'schedule': _clip(habit.schedule, 32),
        'current_streak': habit.currentStreak,
        'best_streak': habit.bestStreak,
        if (noted.isNotEmpty)
          'notes': [
            for (final i in noted.take(_maxHabitNotes))
              {'date': noteDates[i], 'text': _clip(habit.notes[i].text, _maxNoteChars)},
          ],
      });
    }
    habitsWeek = <String, Object?>{
      'basis': 'recorded',
      'week_start': fuelDayKey(weekStart),
      'week_end': fuelDayKey(
        DateTime(weekStart.year, weekStart.month, weekStart.day + 6),
      ),
      'habits': habitEntries,
    };
  }

  // ---- todos (context expansion) ------------------------------------------
  // Open items carry title/notes/due/tags; completions inside the same
  // 7-day window report titles only.
  Map<String, Object?>? todosSection;
  if (input.sections.todos) {
    final open = <Map<String, Object?>>[];
    final doneTitles = <String>[];
    for (final todo in input.todos) {
      if (todo.done) {
        final at = todo.doneAt;
        if (at != null &&
            windowSet.contains(fuelDayKey(at)) &&
            doneTitles.length < _maxDoneTodos) {
          doneTitles.add(_clip(todo.title, _maxTodoTitleChars));
        }
        continue;
      }
      if (open.length >= _maxOpenTodos) continue;
      final due = todo.dueDate == null ? null : _isoDayKey(todo.dueDate!);
      open.add({
        'title': _clip(todo.title, _maxTodoTitleChars),
        if (todo.notes.trim().isNotEmpty)
          'notes': _clip(todo.notes.trim(), _maxTodoBodyChars),
        if (due != null && due.isNotEmpty) 'due': due,
        if (todo.tags.isNotEmpty)
          'tags': [
            for (final tag in todo.tags.take(_maxTodoTags)) _clip(tag, 24),
          ],
      });
    }
    todosSection = <String, Object?>{
      'basis': 'recorded',
      'open': open,
      'completed_last_7d': doneTitles,
    };
  }

  // ---- calendar: today + tomorrow (context expansion) ----------------------
  // Timed events bucket by day overlap; all-day events match their
  // floating start date. Sorted by start so the cap keeps the earliest.
  Map<String, Object?>? calendarSection;
  if (input.sections.calendar && input.calendarEvents != null) {
    List<Map<String, Object?>> dayEvents(DateTime day) {
      final dayStart = DateTime(day.year, day.month, day.day);
      final dayEnd = dayStart.add(const Duration(days: 1));
      final dayKey = fuelDayKey(day);
      final matching = [
        for (final e in input.calendarEvents!)
          if (e.allDay
              ? fuelDayKey(e.start) == dayKey
              : e.start.isBefore(dayEnd) && e.end.isAfter(dayStart))
            e,
      ]..sort((a, b) => a.start.compareTo(b.start));
      return [
        for (final e in matching.take(_maxDayEvents))
          {
            'title': _clip(e.title, _maxTodoTitleChars),
            if (e.allDay)
              'all_day': true
            else ...{
              'start': _hhmm(e.start),
              'end': _hhmm(e.end),
            },
            if (e.location.trim().isNotEmpty)
              'location': _clip(e.location.trim()),
          },
      ];
    }

    calendarSection = <String, Object?>{
      'basis': 'recorded',
      'today': dayEvents(base),
      'tomorrow': dayEvents(
        DateTime(base.year, base.month, base.day + 1),
      ),
    };
  }

  // ---- focus: sessions inside the habits week (context expansion) ---------
  Map<String, Object?>? focusWeek;
  if (input.sections.focus) {
    var sessions = 0;
    var seconds = 0;
    for (final s in input.focusSessions) {
      final started = s.startedAt;
      final day = DateTime(started.year, started.month, started.day);
      if (day.isBefore(weekStart) || !day.isBefore(weekEnd)) continue;
      sessions++;
      seconds += s.seconds;
    }
    focusWeek = <String, Object?>{
      'basis': 'recorded',
      'week_start': fuelDayKey(weekStart),
      'sessions': sessions,
      'minutes': (seconds / 60).round(),
    };
  }

  // ---- wallet (only when the user shares it) ------------------------------
  Map<String, Object?>? wallet;
  final w = input.wallet;
  if (w != null) {
    wallet = {
      'basis': 'recorded',
      'month': w.month,
      'budget': w.budget,
      'spent': w.spent,
      'left': w.budget > 0 ? w.budget - w.spent : null,
      'top_categories': [
        for (final c in w.categories.take(_maxCategories))
          {'label': _clip(c.label), 'total': c.total},
      ],
    };
  }

  Map<String, Object?> full() => {
        'context_version': coachContextVersion,
        'generated_for_local_date': todayKey,
        if (profile != null) 'profile': profile,
        if (targets != null) 'targets': targets,
        'weight': weight,
        'nutrition_7d': nutrition,
        if (habitsWeek != null) 'habits_week': habitsWeek,
        if (todosSection != null) 'todos': todosSection,
        if (calendarSection != null) 'calendar': calendarSection,
        if (focusWeek != null) 'focus_week': focusWeek,
        if (wallet != null && input.sections.spending) 'wallet': wallet,
        'flags': {
          'low_intake': lowIntake,
          'weight_falling': trend.direction == WeightTrendDirection.falling,
        },
      };

  // ---- size cap: priority trimming ----------------------------------------
  // Today/this-week data survives longest. Order: habit notes (oldest
  // first — the explicit spec rule), todo bodies + done titles, calendar
  // locations, nutrition per-day detail, habit day arrays, wallet
  // categories, tomorrow's events, then whole optional sections, and
  // finally the minimal core.
  var map = full();
  final trims = <Map<String, Object?> Function(Map<String, Object?>)>[
    (m) => _habitNotesKept(m, 3),
    (m) => _habitNotesKept(m, 0),
    (m) => _todosDetail(m, bodies: false, doneTitles: false),
    (m) => _calendarDetail(m, locations: false),
    (m) => _nutritionDaysDropped(m),
    (m) => _habitDaysDropped(m),
    (m) => _walletCategoriesDropped(m),
    (m) => _calendarTomorrowDropped(m),
    (m) => _optionalSectionsDropped(m),
  ];
  for (final trim in trims) {
    if (_bytes(map) <= coachContextMaxBytes) break;
    map = trim(map);
  }
  if (_bytes(map) > coachContextMaxBytes) {
    // Last resort: version + date + weight + flags always survive.
    map = {
      'context_version': coachContextVersion,
      'generated_for_local_date': todayKey,
      'weight': weight,
      'flags': map['flags'],
      'truncated': true,
    };
  }

  return CoachContext._(map);
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

Map<String, Object?> _section(
  Map<String, Object?> map,
  String key,
  Map<String, Object?> value,
) =>
    {...map, key: value};

/// Keeps only the newest [keep] notes per habit (notes are stored
/// newest-first); `keep <= 0` removes the `notes` key entirely.
Map<String, Object?> _habitNotesKept(
  Map<String, Object?> map,
  int keep,
) {
  final habits = map['habits_week'];
  if (habits is! Map) return map;
  final habitsMap = habits.cast<String, Object?>();
  final list = (habitsMap['habits'] as List?) ?? const [];
  final out = <Object?>[];
  for (final entry in list) {
    if (entry is! Map) {
      out.add(entry);
      continue;
    }
    final habit = entry.cast<String, Object?>();
    final notes = habit['notes'];
    if (notes is List) {
      if (keep <= 0) {
        habit.remove('notes');
      } else if (notes.length > keep) {
        habit['notes'] = notes.take(keep).toList();
      }
    }
    out.add(habit);
  }
  return _section(map, 'habits_week', {
    ...habitsMap,
    'habits': out,
  });
}

/// Drops todo `notes` bodies and/or the `completed_last_7d` titles —
/// open titles, due dates and tags survive.
Map<String, Object?> _todosDetail(
  Map<String, Object?> map, {
  required bool bodies,
  required bool doneTitles,
}) {
  final todos = map['todos'];
  if (todos is! Map) return map;
  final todosMap = todos.cast<String, Object?>();
  final open = (todosMap['open'] as List?) ?? const [];
  final next = <String, Object?>{
    ...todosMap,
    'open': [
      for (final item in open)
        if (item is Map && !bodies)
          (item.cast<String, Object?>()..remove('notes'))
        else
          item,
    ],
  };
  if (!doneTitles) next.remove('completed_last_7d');
  return _section(map, 'todos', next);
}

/// Drops `location` from every calendar event (today + tomorrow).
Map<String, Object?> _calendarDetail(
  Map<String, Object?> map, {
  required bool locations,
}) {
  if (locations) return map;
  final calendar = map['calendar'];
  if (calendar is! Map) return map;
  final calendarMap = calendar.cast<String, Object?>();
  // Rebuild each day list without locations.
  return _section(map, 'calendar', {
    ...calendarMap,
    if (calendarMap['today'] != null) 'today': [
      for (final e in calendarMap['today'] as List)
        if (e is Map) (e.cast<String, Object?>()..remove('location')) else e,
    ],
    if (calendarMap['tomorrow'] != null) 'tomorrow': [
      for (final e in calendarMap['tomorrow'] as List)
        if (e is Map) (e.cast<String, Object?>()..remove('location')) else e,
    ],
  });
}

/// Drops the per-day nutrition detail, keeping the summary.
Map<String, Object?> _nutritionDaysDropped(Map<String, Object?> map) {
  final nut = map['nutrition_7d'];
  if (nut is! Map) return map;
  final nutMap = nut.cast<String, Object?>()..remove('days');
  return _section(map, 'nutrition_7d', nutMap);
}

/// Drops the per-day habit booleans; names, counts, streaks and
/// descriptions survive (this-week data is the priority).
Map<String, Object?> _habitDaysDropped(Map<String, Object?> map) {
  final habits = map['habits_week'];
  if (habits is! Map) return map;
  final habitsMap = habits.cast<String, Object?>();
  final list = (habitsMap['habits'] as List?) ?? const [];
  return _section(map, 'habits_week', {
    ...habitsMap,
    'habits': [
      for (final entry in list)
        if (entry is Map) (entry.cast<String, Object?>()..remove('days')) else entry,
    ],
  });
}

/// Wallet keeps spent/budget only.
Map<String, Object?> _walletCategoriesDropped(Map<String, Object?> map) {
  final wallet = map['wallet'];
  if (wallet is! Map) return map;
  final w = wallet.cast<String, Object?>();
  return _section(map, 'wallet', {
    'basis': w['basis'],
    'month': w['month'],
    'budget': w['budget'],
    'spent': w['spent'],
    'left': w['left'],
  });
}

/// Calendar keeps today only — tomorrow is the first day-detail to go.
Map<String, Object?> _calendarTomorrowDropped(Map<String, Object?> map) {
  final calendar = map['calendar'];
  if (calendar is! Map) return map;
  final calendarMap = calendar.cast<String, Object?>()..remove('tomorrow');
  return _section(map, 'calendar', calendarMap);
}

/// Drops the remaining optional sections entirely — profile, targets,
/// weight, nutrition summary, habits_week and flags survive.
Map<String, Object?> _optionalSectionsDropped(Map<String, Object?> map) {
  final next = {...map}
    ..remove('todos')
    ..remove('calendar')
    ..remove('focus_week')
    ..remove('wallet');
  return next;
}

int _bytes(Map<String, Object?> map) => utf8.encode(jsonEncode(map)).length;
