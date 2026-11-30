import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/todos/pages/todo_editor_page.dart';

import '../support/app_harness.dart';

// plus: the to-do editor autosaves — debounced while typing, on close
// (back/swipe/background) — with no Save button. A new to-do is created
// on the first non-empty title and discarded if left title-less.

void main() {
  useEmptyStore();

  // plus: creating a to-do schedules a reminder, which initializes
  // NotificationService → FlutterTimezone.getLocalTimezone(). That
  // channel has no plugin in widget tests and pends forever; answer it
  // so the (caught) MissingPlugin path is reached instead.
  const tzChannel = MethodChannel('flutter_timezone');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tzChannel, (call) async {
      return call.method == 'getLocalTimezone' ? 'Asia/Kathmandu' : null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tzChannel, null);
  });

  Future<void> openNew(WidgetTester tester) async {
    await pumpScreen(tester, const TodoEditorPage());
    await tester.pumpAndSettle();
    expect(find.byType(TodoEditorPage), findsOneWidget);
  }

  // The debounce is a fake-async timer; the Hive write behind it is real
  // async, so give the event loop a turn before asserting on the store.
  Future<void> settleIo(WidgetTester tester) => tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );

  // Flush the 700 ms widget-sync timer every store write arms.
  Future<void> flushSync(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 800));

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byIcon(LucideIcons.arrowLeft));
    await tester.pumpAndSettle();
  }

  testWidgets('autosaves after typing and shows Saved', (tester) async {
    await openNew(tester);

    await tester.enterText(find.byType(TextField).first, 'Buy milk');
    await tester.pump(const Duration(milliseconds: 600));
    await settleIo(tester);
    await tester.pumpAndSettle();

    final todos = LocalStore.readTodos();
    expect(todos, hasLength(1));
    expect(todos.single.text, 'Buy milk');
    // The store write can land a beat before _markSaved flips the
    // indicator; give the real event loop another turn under load.
    await settleIo(tester);
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    await flushSync(tester);
  });

  testWidgets('keeps editing the same to-do — no duplicates',
      (tester) async {
    await openNew(tester);

    await tester.enterText(find.byType(TextField).first, 'Buy milk');
    await tester.pump(const Duration(milliseconds: 600));
    await settleIo(tester);
    await tester.enterText(find.byType(TextField).first, 'Buy oat milk');
    await tester.pump(const Duration(milliseconds: 600));
    await settleIo(tester);
    await tester.pumpAndSettle();

    final todos = LocalStore.readTodos();
    expect(todos, hasLength(1));
    expect(todos.single.text, 'Buy oat milk');
    await flushSync(tester);
  });

  testWidgets('saves on close even before the debounce fires',
      (tester) async {
    await openNew(tester);

    await tester.enterText(find.byType(TextField).first, 'Write report');
    await back(tester);
    await settleIo(tester);
    await tester.pumpAndSettle();
    await flushSync(tester);

    expect(find.byType(TodoEditorPage), findsNothing);
    expect(LocalStore.readTodos().single.text, 'Write report');
  });

  testWidgets('an empty new to-do is discarded on close', (tester) async {
    await openNew(tester);
    await back(tester);
    await settleIo(tester);
    await tester.pumpAndSettle();

    expect(LocalStore.readTodos(), isEmpty);
  });

  testWidgets('a created to-do is discarded when its title is emptied',
      (tester) async {
    await openNew(tester);

    await tester.enterText(find.byType(TextField).first, 'Temp');
    await tester.pump(const Duration(milliseconds: 600));
    await settleIo(tester);
    expect(LocalStore.readTodos(), hasLength(1));

    await tester.enterText(find.byType(TextField).first, '');
    await back(tester);
    await settleIo(tester);
    await tester.pumpAndSettle();
    await flushSync(tester);

    expect(LocalStore.readTodos(), isEmpty);
  });
}
