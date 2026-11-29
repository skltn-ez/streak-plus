import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';

import '../support/app_harness.dart';

NutritionTarget _target(
  String id,
  String effectiveFrom, {
  int calories = 2000,
  int createdAt = 0,
}) =>
    NutritionTarget(
      id: id,
      effectiveFrom: effectiveFrom,
      calories: calories,
      proteinG: 150,
      carbsG: 200,
      fatG: 70,
      createdAt: createdAt,
    );

void main() {
  group('resolveNutritionTarget (pure)', () {
    final targets = [
      _target('old', '2025-01-01', calories: 1800, createdAt: 1),
      _target('mid', '2025-06-01', calories: 2000, createdAt: 2),
      _target('new', '2025-06-10', calories: 2200, createdAt: 3),
    ];

    test('latest effectiveFrom <= date wins', () {
      expect(resolveNutritionTarget(targets, '2025-06-15')!.id, 'new');
      expect(resolveNutritionTarget(targets, '2025-06-05')!.id, 'mid');
      expect(resolveNutritionTarget(targets, '2025-01-01')!.id, 'old');
    });

    test('rows effective in the future are invisible', () {
      // 'mid' starts 2025-06-01 and 'new' 2025-06-10 — neither covers May.
      expect(resolveNutritionTarget(targets, '2025-05-31')!.id, 'old');
      expect(resolveNutritionTarget(targets, '2024-12-31'), isNull);
    });

    test('same effectiveFrom ties break on createdAt', () {
      final tied = [
        _target('first', '2025-06-01', calories: 100, createdAt: 1),
        _target('second', '2025-06-01', calories: 200, createdAt: 2),
      ];
      expect(resolveNutritionTarget(tied, '2025-06-02')!.id, 'second');
      expect(resolveNutritionTarget(tied, '2025-06-02')!.calories, 200);
    });
  });

  group('FuelController targets', () {
    useEmptyStore();

    test('loads empty stores without crashing', () {
      final controller = FuelController();
      expect(controller.profile, isNull);
      expect(controller.weights, isEmpty);
      expect(controller.targets, isEmpty);
      expect(controller.latestWeight, isNull);
      expect(controller.average7d, isNull);
      expect(controller.currentTarget, isNull);
      expect(controller.metabolism, isNull);
      expect(controller.suggestedTargets, isNull);
    });

    test('addTarget appends and resolves for the right dates', () async {
      final controller = FuelController();
      await controller.addTarget(
        effectiveFrom: '2025-06-01',
        calories: 2000,
        proteinG: 150,
        carbsG: 200,
        fatG: 70,
      );
      await controller.addTarget(
        effectiveFrom: '2025-06-10',
        calories: 2200,
        proteinG: 160,
        carbsG: 210,
        fatG: 75,
      );

      expect(controller.targets, hasLength(2));
      expect(controller.currentTargetFor('2025-06-05')!.calories, 2000);
      expect(controller.currentTargetFor('2025-06-10')!.calories, 2200);
      expect(controller.currentTargetFor('2025-05-31'), isNull);

      // Rows survive a store round-trip and stay append-only.
      final reloaded = FuelController();
      expect(reloaded.targets, hasLength(2));
      expect(reloaded.currentTargetFor('2025-06-15')!.calories, 2200);
    });
  });
}
