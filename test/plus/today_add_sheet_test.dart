import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/habits/pages/habit_form_page.dart';
import 'package:streak/features/habits/pages/home_page.dart';
import 'package:streak/features/todos/pages/todo_editor_page.dart';

import '../support/app_harness.dart';

// plus: the Today "+" FAB opens a chooser — New habit or New to-do —
// in a bottom sheet that dismisses on swipe or outside tap.

void main() {
  useEmptyStore();

  Future<void> openToday(WidgetTester tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(tester, const HomePage());
    await tester.pumpAndSettle();
  }

  testWidgets('tapping + offers New habit and New to-do', (tester) async {
    await openToday(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('New habit'), findsOneWidget);
    expect(find.text('New to-do'), findsOneWidget);

    // Dismiss by tapping outside the sheet.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('New to-do'), findsNothing);
    expect(find.byType(TodoEditorPage), findsNothing);
  });

  testWidgets('New to-do opens the to-do editor', (tester) async {
    await openToday(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New to-do'));
    await tester.pumpAndSettle();

    expect(find.byType(TodoEditorPage), findsOneWidget);
  });

  testWidgets('New habit opens the habit form', (tester) async {
    await openToday(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New habit'));
    await tester.pumpAndSettle();

    expect(find.byType(HabitFormPage), findsOneWidget);
  });
}
