import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/services/backup_service.dart';

import '../support/app_harness.dart';

const _profile = PlusProfile(
  sex: PlusProfile.sexMale,
  birthDate: '1990-04-02',
  heightCm: 180,
  activityKey: PlusProfile.activityModerate,
  targetWeightKg: 75,
  weightUnit: PlusProfile.weightUnitLb,
  updatedAt: 111,
);

WeightEntry _weight(String id, String day, double kg) => WeightEntry(
      id: id,
      localDate: day,
      weightKg: kg,
      note: 'note-$id',
      createdAt: 1000,
      updatedAt: 2000,
    );

NutritionTarget _target(String id, String from, int calories) =>
    NutritionTarget(
      id: id,
      effectiveFrom: from,
      calories: calories,
      proteinG: 150,
      carbsG: 200,
      fatG: 70,
      createdAt: 3000,
    );

/// Mirrors `_exportedPayload` in test/backup_roundtrip_test.dart, plus the
/// fuel keys — BackupService._payload is private so the test builds the
/// same shape by hand.
String _exportedPayload() {
  final payload = {
    'app': 'streak',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'habits': const [],
    'plusProfile': LocalStore.readPlusProfile()?.toMap(),
    'weightEntries':
        LocalStore.readWeightEntries().map((w) => w.toMap()).toList(),
    'nutritionTargets': LocalStore.readNutritionTargets()
        .map((t) => t.toMap())
        .toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

Future<void> _seedFuel() async {
  await LocalStore.writePlusProfile(_profile);
  // Two entries on the same day — the round trip must keep both.
  await LocalStore.writeWeightEntry(_weight('w1', '2025-06-14', 81.2));
  await LocalStore.writeWeightEntry(_weight('w2', '2025-06-14', 80.8));
  await LocalStore.writeWeightEntry(_weight('w3', '2025-06-15', 80.5));
  await LocalStore.writeNutritionTarget(_target('t1', '2025-06-01', 2000));
  await LocalStore.writeNutritionTarget(_target('t2', '2025-07-01', 2200));
}

void main() {
  useEmptyStore();

  test('profile, weights and targets survive export → parse → import', () async {
    await _seedFuel();
    final raw = _exportedPayload();

    final data = BackupService.parse(raw);

    expect(data.skipped, 0);
    expect(data.plusProfile, isNotNull);
    expect(data.weightEntries, hasLength(3));
    expect(data.nutritionTargets, hasLength(2));

    final profile = data.plusProfile!;
    expect(profile.sex, PlusProfile.sexMale);
    expect(profile.birthDate, '1990-04-02');
    expect(profile.heightCm, 180);
    expect(profile.activityKey, PlusProfile.activityModerate);
    expect(profile.targetWeightKg, 75);
    expect(profile.weightUnit, PlusProfile.weightUnitLb);
    expect(profile.updatedAt, 111);

    expect(data.weightEntries.map((w) => w.id).toSet(), {'w1', 'w2', 'w3'});
    for (final entry in data.weightEntries) {
      expect(entry.localDate, startsWith('2025-06-1'));
      expect(entry.note, 'note-${entry.id}');
      expect(entry.createdAt, 1000);
      expect(entry.updatedAt, 2000);
    }
    expect(data.weightEntries.where((w) => w.localDate == '2025-06-14'),
        hasLength(2));

    expect(data.nutritionTargets.map((t) => t.id), ['t1', 't2']);
    expect(data.nutritionTargets.first.calories, 2000);
    expect(data.nutritionTargets.last.effectiveFrom, '2025-07-01');

    // Import path: write the parsed records back through LocalStore.
    await LocalStore.wipeContent();
    expect(LocalStore.readWeightEntries(), isEmpty);
    if (data.plusProfile case final p?) {
      await LocalStore.writePlusProfile(p);
    }
    for (final entry in data.weightEntries) {
      await LocalStore.writeWeightEntry(entry);
    }
    for (final target in data.nutritionTargets) {
      await LocalStore.writeNutritionTarget(target);
    }

    final profileBack = LocalStore.readPlusProfile()!;
    expect(profileBack.weightUnit, PlusProfile.weightUnitLb);
    expect(LocalStore.readWeightEntries(), hasLength(3));
    expect(LocalStore.readNutritionTargets(), hasLength(2));
    expect(
      resolveNutritionTarget(LocalStore.readNutritionTargets(), '2025-06-15')
          ?.id,
      't1',
    );
    expect(
      resolveNutritionTarget(LocalStore.readNutritionTargets(), '2025-07-02')
          ?.id,
      't2',
    );
  });

  test('a backup holding only plus data is not treated as empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'weightEntries': [_weight('w1', '2025-06-15', 80).toMap()],
    });
    final data = BackupService.parse(raw);
    expect(data.weightEntries, hasLength(1));
    expect(data.isEmpty, isFalse);
  });

  test('an old payload without plus keys still parses', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': [testHabit(id: 'h1', name: 'H').toMap()],
      'todos': const [],
    });
    final data = BackupService.parse(raw);
    expect(data.plusProfile, isNull);
    expect(data.weightEntries, isEmpty);
    expect(data.nutritionTargets, isEmpty);
    expect(data.skipped, 0);
  });

  test('a malformed plus record is skipped, not fatal', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusProfile': 'not-a-map',
      'weightEntries': [
        _weight('w1', '2025-06-15', 80).toMap(),
        {'broken': true},
      ],
      'nutritionTargets': [
        {'also': 'broken'},
      ],
    });
    final data = BackupService.parse(raw);
    expect(data.weightEntries, hasLength(1));
    expect(data.nutritionTargets, isEmpty);
    expect(data.plusProfile, isNull);
    expect(data.skipped, 2);
  });
}
