import 'package:streak/features/fuel/data/profile.dart';

/// Mifflin-St Jeor metabolism estimate (FLIGHTDECK PLAN §2.1).
///
/// Pure functions — no Flutter imports, safe to unit test.
///
/// ```
/// Male BMR   = 10·kg + 6.25·cm − 5·age + 5
/// Female BMR = 10·kg + 6.25·cm − 5·age − 161
/// TDEE       = BMR · activityMultiplier
/// ```
///
/// Everything here is an *estimate*, never a measurement; the UI must label
/// it as such and the user confirms before any target is saved.

/// Activity multipliers keyed by `PlusProfile.activityKey`.
const activityMultipliers = <String, double>{
  PlusProfile.activitySedentary: 1.2,
  PlusProfile.activityLight: 1.375,
  PlusProfile.activityModerate: 1.55,
  PlusProfile.activityVery: 1.725,
  PlusProfile.activityExtra: 1.9,
};

/// Whole years old on [on] (defaults to today). The birthday counts: a
/// person born on [on]'s month/day is already a year older.
int ageOn(DateTime birthDate, [DateTime? on]) {
  final day = on ?? DateTime.now();
  var age = day.year - birthDate.year;
  if (day.month < birthDate.month ||
      (day.month == birthDate.month && day.day < birthDate.day)) {
    age--;
  }
  return age;
}

/// Basal metabolic rate in kcal/day.
double basalMetabolicRate({
  required String sex,
  required double weightKg,
  required double heightCm,
  required int age,
}) {
  final base = 10 * weightKg + 6.25 * heightCm - 5 * age;
  return sex == PlusProfile.sexFemale ? base - 161 : base + 5;
}

/// Multiplier for an activity key; unknown keys fall back to sedentary.
double activityMultiplier(String activityKey) =>
    activityMultipliers[activityKey] ?? activityMultipliers[PlusProfile.activitySedentary]!;

/// A computed BMR/TDEE pair plus the inputs it used.
class MetabolismEstimate {
  const MetabolismEstimate({
    required this.sex,
    required this.age,
    required this.weightKg,
    required this.heightCm,
    required this.activityKey,
    required this.bmr,
    required this.tdee,
  });

  final String sex;
  final int age;
  final double weightKg;
  final double heightCm;
  final String activityKey;
  final double bmr;
  final double tdee;
}

/// Computes the estimate for a complete [profile] at [weightKg]
/// (typically the latest weigh-in). Returns null when the profile is
/// incomplete — the UI hides the estimate card then.
MetabolismEstimate? estimateMetabolism(
  PlusProfile profile, {
  required double weightKg,
  DateTime? now,
}) {
  if (!profile.isComplete) return null;
  final birth = DateTime.tryParse(profile.birthDate!);
  if (birth == null) return null;
  final age = ageOn(birth, now);
  final bmr = basalMetabolicRate(
    sex: profile.sex!,
    weightKg: weightKg,
    heightCm: profile.heightCm!,
    age: age,
  );
  return MetabolismEstimate(
    sex: profile.sex!,
    age: age,
    weightKg: weightKg,
    heightCm: profile.heightCm!,
    activityKey: profile.activityKey!,
    bmr: bmr,
    tdee: bmr * activityMultiplier(profile.activityKey!),
  );
}

/// Suggested daily targets derived from a [MetabolismEstimate] — a starting
/// point the user reviews and confirms; never auto-saved.
///
/// calories = TDEE rounded to the nearest 50;
/// protein  = 1.75 g/kg rounded;
/// fat      = 25% of calories ÷ 9 g rounded;
/// carbs    = remaining kcal ÷ 4 g rounded (floored at 0).
class SuggestedTargets {
  const SuggestedTargets({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;
}

SuggestedTargets suggestTargets(MetabolismEstimate estimate) {
  final calories = (estimate.tdee / 50).round() * 50;
  final proteinG = (1.75 * estimate.weightKg).round();
  final fatG = (0.25 * calories / 9).round();
  final remainingKcal = calories - proteinG * 4 - fatG * 9;
  final carbsG = remainingKcal <= 0 ? 0 : (remainingKcal / 4).round();
  return SuggestedTargets(
    calories: calories,
    proteinG: proteinG,
    carbsG: carbsG,
    fatG: fatG,
  );
}
