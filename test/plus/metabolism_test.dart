import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/fuel/data/metabolism.dart';
import 'package:streak/features/fuel/data/profile.dart';

PlusProfile _profile({
  String sex = PlusProfile.sexMale,
  String birthDate = '2003-06-15',
  double heightCm = 168,
  String activityKey = PlusProfile.activitySedentary,
}) =>
    PlusProfile(
      sex: sex,
      birthDate: birthDate,
      heightCm: heightCm,
      activityKey: activityKey,
      weightUnit: PlusProfile.weightUnitKg,
      updatedAt: 1,
    );

void main() {
  group('basalMetabolicRate', () {
    test('male reference: 52 kg, 168 cm, age 22 → BMR 1465', () {
      expect(
        basalMetabolicRate(
          sex: PlusProfile.sexMale,
          weightKg: 52,
          heightCm: 168,
          age: 22,
        ),
        closeTo(1465, 0.001),
      );
    });

    test('female formula subtracts 161 instead of adding 5', () {
      // 10·60 + 6.25·165 − 5·30 − 161 = 600 + 1031.25 − 150 − 161
      expect(
        basalMetabolicRate(
          sex: PlusProfile.sexFemale,
          weightKg: 60,
          heightCm: 165,
          age: 30,
        ),
        closeTo(1320.25, 0.001),
      );
    });
  });

  group('activityMultiplier', () {
    test('matches the spec table', () {
      expect(activityMultiplier('sedentary'), 1.2);
      expect(activityMultiplier('light'), 1.375);
      expect(activityMultiplier('moderate'), 1.55);
      expect(activityMultiplier('very'), 1.725);
      expect(activityMultiplier('extra'), 1.9);
    });

    test('unknown key falls back to sedentary', () {
      expect(activityMultiplier('bogus'), 1.2);
    });
  });

  group('ageOn', () {
    final on = DateTime(2025, 6, 15);

    test('birthday today already counts as a year older', () {
      expect(ageOn(DateTime(2003, 6, 15), on), 22);
    });

    test('day before the birthday is still the younger age', () {
      expect(ageOn(DateTime(2003, 6, 16), on), 21);
      expect(ageOn(DateTime(2003, 6, 14), on), 22);
    });
  });

  group('estimateMetabolism', () {
    test('PLAN reference: male 52 kg, 168 cm, 22 y → TDEE 1758 at 1.2', () {
      final estimate = estimateMetabolism(
        _profile(),
        weightKg: 52,
        now: DateTime(2025, 6, 15),
      )!;
      expect(estimate.bmr, closeTo(1465, 0.001));
      expect(estimate.tdee, closeTo(1758, 0.001));
      expect(estimate.age, 22);
    });

    test('returns null for an incomplete profile', () {
      final incomplete = PlusProfile(updatedAt: 1, sex: PlusProfile.sexMale);
      expect(estimateMetabolism(incomplete, weightKg: 70), isNull);
    });
  });

  group('suggestTargets', () {
    test('rounds calories to 50, protein to 1.75 g/kg, fat 25%, carbs rest', () {
      final estimate = estimateMetabolism(
        _profile(),
        weightKg: 52,
        now: DateTime(2025, 6, 15),
      )!;
      final suggested = suggestTargets(estimate);
      // TDEE 1758 → 1750 kcal; protein 91 g; fat 49 g; carbs 236 g.
      expect(suggested.calories, 1750);
      expect(suggested.proteinG, 91);
      expect(suggested.fatG, 49);
      expect(suggested.carbsG, 236);
    });
  });
}
