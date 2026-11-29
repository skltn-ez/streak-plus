import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/features/fuel/pages/goals_page.dart';

import '../support/app_harness.dart';

// plus: the estimate hint must name the first missing input, with a button
// that fixes it — one case per required field plus the no-profile state.

PlusProfile _profile({
  String? sex,
  String? birthDate,
  double? heightCm,
  String? activityKey,
}) =>
    PlusProfile(
      sex: sex,
      birthDate: birthDate,
      heightCm: heightCm,
      activityKey: activityKey,
      updatedAt: 1,
    );

const _complete = PlusProfile(
  sex: PlusProfile.sexMale,
  birthDate: '1990-01-15',
  heightCm: 180,
  activityKey: PlusProfile.activityModerate,
  updatedAt: 1,
);

Future<void> _seed(
  WidgetTester tester,
  PlusProfile? profile, {
  bool weight = false,
}) =>
    tester.runAsync(() async {
      if (profile != null) await LocalStore.writePlusProfile(profile);
      if (weight) {
        await LocalStore.writeWeightEntry(
          const WeightEntry(
            id: 'w1',
            localDate: '2025-06-01',
            weightKg: 80,
            createdAt: 1,
            updatedAt: 1,
          ),
        );
      }
    });

void main() {
  useEmptyStore();

  testWidgets('no profile asks to set one up', (tester) async {
    await pumpScreen(tester, const GoalsPage());

    // plus_profile_empty shows in both the profile card and the estimate hint.
    expect(find.text('Set up your profile to see estimates.'), findsWidgets);
    expect(find.text('Set up profile'), findsOneWidget);
  });

  testWidgets('missing sex names sex and offers the profile form',
      (tester) async {
    await _seed(tester, _profile(birthDate: '1990-01-15', heightCm: 180,
        activityKey: PlusProfile.activityModerate));
    await pumpScreen(tester, const GoalsPage());

    expect(find.text('Add your sex to see estimates.'), findsOneWidget);
    expect(find.text('Complete profile'), findsOneWidget);
  });

  testWidgets('missing birth date names it', (tester) async {
    await _seed(tester, _profile(sex: PlusProfile.sexMale, heightCm: 180,
        activityKey: PlusProfile.activityModerate));
    await pumpScreen(tester, const GoalsPage());

    expect(find.text('Add your birth date to see estimates.'), findsOneWidget);
  });

  testWidgets('missing height names it', (tester) async {
    await _seed(tester, _profile(sex: PlusProfile.sexMale, birthDate: '1990-01-15',
        activityKey: PlusProfile.activityModerate));
    await pumpScreen(tester, const GoalsPage());

    expect(find.text('Add your height to see estimates.'), findsOneWidget);
  });

  testWidgets('missing activity names it', (tester) async {
    await _seed(tester, _profile(sex: PlusProfile.sexMale, birthDate: '1990-01-15',
        heightCm: 180));
    await pumpScreen(tester, const GoalsPage());

    expect(
      find.text('Add your activity level to see estimates.'),
      findsOneWidget,
    );
  });

  testWidgets('complete profile without a weigh-in asks for weight',
      (tester) async {
    await _seed(tester, _complete);
    await pumpScreen(tester, const GoalsPage());

    expect(find.text('Log your weight to see estimates.'), findsOneWidget);
    expect(find.text('Log weight'), findsOneWidget);
  });

  testWidgets('complete profile plus a weigh-in shows the estimate',
      (tester) async {
    await _seed(tester, _complete, weight: true);
    await pumpScreen(tester, const GoalsPage());

    expect(find.text('Estimate'), findsWidgets);
    expect(find.text('Log your weight to see estimates.'), findsNothing);
  });
}
