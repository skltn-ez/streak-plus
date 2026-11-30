import 'dart:convert';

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

/// Hard cap on the serialized context, per spec ~8 KB.
const coachContextMaxBytes = 8 * 1024;

/// Context schema version sent to the model.
const coachContextVersion = 1;

/// Bounds that keep the serialized context small.
const _maxHabits = 12;
const _maxCategories = 8;
const _maxNameChars = 40;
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

/// One habit's weekly completion signal. The caller adapts
/// `Habit.isCompletedOn` into [isDoneOn]; the builder converts each
/// 'YYYY-MM-DD' window day to a [DateTime] and calls the predicate —
/// habit `completions` keys are 'DD-MM-YYYY', a different format the
/// caller never has to handle.
class CoachHabitInput {
  const CoachHabitInput({required this.name, required this.isDoneOn});

  /// Display name (truncated to [_maxNameChars] in the output).
  final String name;

  /// `habit.isCompletedOn(date)` — returns whether the habit counts as
  /// done on that calendar day.
  final bool Function(DateTime date) isDoneOn;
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
/// - `habits_week` — per-habit done-day count + 7 booleans for the week
///   containing [today].
/// - `wallet` — present ONLY when [CoachContextInput.wallet] is set.
/// - `flags` — `low_intake` (≥3 marked days under 75% of that day's
///   target) and `weight_falling` for the prompt's neutral check-in rule.
///
/// Missing data is reported as missing/absent — never invented. The
/// result is trimmed until its JSON encoding fits [coachContextMaxBytes]
/// (drops per-day detail first, then habit day arrays, then category
/// detail).
CoachContext buildCoachContext({
  required CoachContextInput input,
  required DateTime today,
}) {
  final todayKey = fuelDayKey(today);
  final base = DateTime(today.year, today.month, today.day);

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

  final currentTarget = resolveNutritionTarget(input.targets, todayKey);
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
        'local_date': input.latestWeight!.localDate,
      },
    if (input.average7dKg != null)
      'average_7d_kg': {'basis': 'recorded', 'value': input.average7dKg},
    'trend_28d': () {
      final trend = analyzeWeightTrend(input.dailyWeights, today: base);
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
  final byDay = {for (final d in input.nutritionDays) d.localDate: d};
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
    final dayTarget = resolveNutritionTarget(input.targets, key);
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
  final trend = analyzeWeightTrend(input.dailyWeights, today: base);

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

  // ---- habits: week containing today -------------------------------------
  // Monday(1)…Sunday(7) start, matching Habit.weekStart.
  final weekStartOffset = (base.weekday - input.habitWeekStart + 7) % 7;
  final weekStart = DateTime(
    base.year,
    base.month,
    base.day - weekStartOffset,
  );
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
    habitEntries.add({
      'name': _clip(habit.name),
      'done_days': done,
      'days': doneDays,
    });
  }
  final habitsWeek = <String, Object?>{
    'basis': 'recorded',
    'week_start': fuelDayKey(weekStart),
    'week_end': fuelDayKey(
      DateTime(weekStart.year, weekStart.month, weekStart.day + 6),
    ),
    'habits': habitEntries,
  };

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
        'habits_week': habitsWeek,
        if (wallet != null) 'wallet': wallet,
        'flags': {
          'low_intake': lowIntake,
          'weight_falling': trend.direction == WeightTrendDirection.falling,
        },
      };

  // ---- size cap: trim detail before dropping sections ---------------------
  var map = full();
  if (_bytes(map) > coachContextMaxBytes) {
    // Level 1: drop per-day nutrition detail, keep the summary.
    final nut =
        (map['nutrition_7d'] as Map).cast<String, Object?>();
    nut.remove('days');
    map = {...map, 'nutrition_7d': nut};
  }
  if (_bytes(map) > coachContextMaxBytes) {
    // Level 2: habits keep counts only (no per-day booleans).
    final hab =
        (map['habits_week'] as Map).cast<String, Object?>();
    hab['habits'] = [
      for (final h in habitEntries)
        {'name': h['name'], 'done_days': h['done_days']},
    ];
    map = {...map, 'habits_week': hab};
  }
  if (_bytes(map) > coachContextMaxBytes) {
    // Level 3: wallet keeps spent/budget only.
    if (wallet != null) {
      map = {
        ...map,
        'wallet': {
          'basis': 'recorded',
          'month': w!.month,
          'budget': w.budget,
          'spent': w.spent,
          'left': w.budget > 0 ? w.budget - w.spent : null,
        },
      };
    }
  }
  if (_bytes(map) > coachContextMaxBytes) {
    // Level 4: drop optional sections entirely — context_version +
    // generated_for + weight + flags always survive.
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

int _bytes(Map<String, Object?> map) => utf8.encode(jsonEncode(map)).length;
