import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';

void main() {
  group('PlusProfile', () {
    test('toMap → fromMap round-trips every field', () {
      const profile = PlusProfile(
        sex: PlusProfile.sexFemale,
        birthDate: '1990-04-02',
        heightCm: 170.5,
        activityKey: PlusProfile.activityLight,
        targetWeightKg: 65,
        weightUnit: PlusProfile.weightUnitLb,
        updatedAt: 123456789,
      );
      final back = PlusProfile.fromMap(profile.toMap());
      expect(back.sex, profile.sex);
      expect(back.birthDate, profile.birthDate);
      expect(back.heightCm, profile.heightCm);
      expect(back.activityKey, profile.activityKey);
      expect(back.targetWeightKg, profile.targetWeightKg);
      expect(back.weightUnit, profile.weightUnit);
      expect(back.updatedAt, profile.updatedAt);
      expect(back.isComplete, isTrue);
    });

    test('partial profile parses with nulls and isComplete false', () {
      final back = PlusProfile.fromMap({'sex': 'male', 'updatedAt': 5});
      expect(back.birthDate, isNull);
      expect(back.heightCm, isNull);
      expect(back.isComplete, isFalse);
      expect(back.weightUnit, PlusProfile.weightUnitKg);
    });

    test('unknown enum-ish values degrade to null/default', () {
      final back = PlusProfile.fromMap({
        'sex': 'other',
        'activityKey': 'marathon',
        'weightUnit': 'stone',
        'updatedAt': 1,
      });
      expect(back.sex, isNull);
      expect(back.activityKey, isNull);
      expect(back.weightUnit, PlusProfile.weightUnitKg);
    });

    test('malformed birthDate throws so the reader skips the record', () {
      expect(
        () => PlusProfile.fromMap({'birthDate': 'garbage'}),
        throwsA(anything),
      );
    });
  });

  group('WeightEntry', () {
    test('toMap → fromMap round-trips', () {
      const entry = WeightEntry(
        id: 'w1',
        localDate: '2025-06-15',
        weightKg: 80.25,
        note: 'morning',
        createdAt: 1000,
        updatedAt: 2000,
      );
      final back = WeightEntry.fromMap(entry.toMap());
      expect(back.id, entry.id);
      expect(back.localDate, entry.localDate);
      expect(back.weightKg, entry.weightKg);
      expect(back.note, entry.note);
      expect(back.createdAt, entry.createdAt);
      expect(back.updatedAt, entry.updatedAt);
    });

    test('missing weightKg or bad localDate throws', () {
      expect(
        () => WeightEntry.fromMap({'id': 'x', 'localDate': '2025-06-15'}),
        throwsA(anything),
      );
      expect(
        () => WeightEntry.fromMap({
          'id': 'x',
          'localDate': 'not-a-date',
          'weightKg': 80,
        }),
        throwsA(anything),
      );
    });
  });

  group('NutritionTarget', () {
    test('toMap → fromMap round-trips', () {
      const target = NutritionTarget(
        id: 't1',
        effectiveFrom: '2025-06-01',
        calories: 2200,
        proteinG: 160,
        carbsG: 210,
        fatG: 75,
        createdAt: 42,
      );
      final back = NutritionTarget.fromMap(target.toMap());
      expect(back.id, target.id);
      expect(back.effectiveFrom, target.effectiveFrom);
      expect(back.calories, target.calories);
      expect(back.proteinG, target.proteinG);
      expect(back.carbsG, target.carbsG);
      expect(back.fatG, target.fatG);
      expect(back.createdAt, target.createdAt);
    });
  });
}
