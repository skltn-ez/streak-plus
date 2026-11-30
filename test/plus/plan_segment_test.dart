import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/app/classic_nav_bar.dart';
import 'package:streak/app/home_shell.dart';
import 'package:streak/app/plan_page.dart';
import 'package:streak/core/widgets/view_selector.dart';
// plus: phase 4 coach — the ✨ sheet button shares the selector row.
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/habits/pages/day_timeline_page.dart';
import 'package:streak/features/todos/pages/todos_page.dart';

import '../support/app_harness.dart';

// plus: the Plan segment control reuses Today's Week/Month/Year switcher —
// full width, and switching segments swaps the body.
void main() {
  useEmptyStore();

  Finder navIcon(IconData icon) => find.descendant(
        of: find.byType(ClassicNavBar),
        matching: find.byIcon(icon),
      );

  testWidgets('plan segment control is full width and switches segments',
      (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(
      tester,
      const HomeShell(),
      settings: {'todosEnabled': true},
    );

    await tester.tap(navIcon(LucideIcons.calendarClock));
    await tester.pumpAndSettle();
    expect(find.byType(PlanPage), findsOneWidget);

    final selector = find.byType(ViewSelector);
    expect(selector, findsOneWidget);
    final screenWidth = tester.view.physicalSize.width /
        tester.view.devicePixelRatio;
    // plus: the ✨ coach button sits beside the selector — the track keeps
    // all remaining width (16px padding each side + 8px gap + button).
    final coachButton = tester.getSize(find.byType(CoachSheetButton)).width;
    expect(
      tester.getSize(selector).width,
      closeTo(screenWidth - 32 - 8 - coachButton, 0.5),
      reason: '16px padding, 8px gap and the coach button on the right',
    );

    expect(find.byType(DayTimelinePage), findsOneWidget);
    await tester.tap(find.text('To-Do'));
    await tester.pumpAndSettle();
    expect(find.byType(TodosPage), findsOneWidget);
  });

  testWidgets('express plan uses the same tabs control as today',
      (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(
      tester,
      const PlanPage(),
      settings: {'todosEnabled': true, 'appStyle': 2},
    );

    expect(find.byType(PlanPage), findsOneWidget);
    expect(find.text('Timeline'), findsWidgets);
    expect(find.text('To-Do'), findsWidgets);
  });
}
