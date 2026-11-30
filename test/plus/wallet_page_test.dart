import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/pages/wallet_page.dart';

import '../support/app_harness.dart';

// plus: phase 3 Lane D widget tests — empty state, keypad entry flow,
// edit/delete, budget card, month navigation, hidden categories.

String _today() => fuelDayKey(AppClock.today());

String _prevMonthDay(int day) {
  final now = AppClock.today();
  return fuelDayKey(DateTime(now.year, now.month - 1, day));
}

Future<void> _flush(WidgetTester tester) => tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );

/// Waits for an open sheet to finish its real async save and dismiss.
/// The sheet pops only after the Hive write lands, which `pump` cannot
/// see — under suite load a single [_flush] is sometimes too short, so
/// keep flushing real time until no BottomSheet remains in the tree.
Future<void> _waitSheetClosed(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    if (find.byType(BottomSheet).evaluate().isEmpty) break;
    await _flush(tester);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Types [digits] on the open sheet's keypad. The keypad sits after the
/// amount readout in the tree, so `.last` always hits a key, never the
/// readout's formatted text.
Future<void> _typeAmount(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.text(d).last);
    await tester.pump();
  }
}

/// Finds [text] inside the open bottom sheet only — the page behind the
/// sheet shows the same labels (e.g. 'Income', 'Food').
Finder _inSheet(String text) => find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text(text),
    );

/// Opens the add-transaction sheet via the classic FAB, types [amount],
/// picks [kindSegment] ('Expense'/'Income') and [categoryLabel], saves.
Future<void> _addTransaction(
  WidgetTester tester, {
  required int amount,
  required String kindSegment,
  required String categoryLabel,
}) async {
  await tester.tap(find.byType(FloatingActionButton));
  await tester.pumpAndSettle();
  if (kindSegment != 'Expense') {
    await tester.tap(_inSheet(kindSegment));
    await tester.pumpAndSettle();
  }
  await _typeAmount(tester, amount.toString());
  await tester.tap(_inSheet(categoryLabel));
  await tester.pumpAndSettle();
  await tester.tap(_inSheet('Save'));
  await _waitSheetClosed(tester);
  // The success snackbar floats above the FAB for ~3s and can cover the
  // last tile row; let it expire so later taps never hit it.
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

void main() {
  useEmptyStore();

  testWidgets('empty state shows honest prompts', (tester) async {
    await pumpScreen(tester, const WalletPage());

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(
      find.text('Tap + to add your first expense or income.'),
      findsOneWidget,
    );
    expect(find.text('No budget set'), findsOneWidget);
    expect(find.text('Set budget'), findsWidgets);
    expect(find.text('Spent'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('No spending recorded this month.'), findsOneWidget);
  });

  testWidgets('add expense via keypad appears grouped by day',
      (tester) async {
    await pumpScreen(tester, const WalletPage());

    await _addTransaction(
      tester,
      amount: 500,
      kindSegment: 'Expense',
      categoryLabel: 'Food',
    );

    // Day section + signed amount.
    expect(find.text('Food'), findsWidgets);
    expect(find.text('-500'), findsOneWidget);
    // Entries counter + top-category row (100% of the 500 spend).
    expect(find.text('1 entries'), findsOneWidget);
    expect(find.text('500'), findsWidgets);
    expect(find.text('100%'), findsWidgets);
    // Honest spend figure on the stat card.
    expect(find.text('Spent'), findsOneWidget);
  });

  testWidgets('edit changes the amount in place', (tester) async {
    await pumpScreen(tester, const WalletPage());
    await _addTransaction(
      tester,
      amount: 500,
      kindSegment: 'Expense',
      categoryLabel: 'Food',
    );
    expect(find.text('-500'), findsOneWidget);

    // Tap the amount (inside the tappable row) → edit sheet prefilled.
    await tester.tap(find.text('-500'));
    await tester.pumpAndSettle();
    expect(find.text('Edit transaction'), findsOneWidget);

    // Clear the keypad (eraser), type 750, save.
    await tester.tap(find.byIcon(LucideIcons.eraser));
    await tester.pump();
    await _typeAmount(tester, '750');
    await tester.tap(_inSheet('Save'));
    await _waitSheetClosed(tester);

    expect(find.text('-750'), findsOneWidget);
    expect(find.text('-500'), findsNothing);
    final txns = await tester
        .runAsync(() async => LocalStore.readWalletTransactions());
    expect(txns, hasLength(1));
    expect(txns!.single.amount, 750);
  });

  testWidgets('delete asks for confirmation then removes the row',
      (tester) async {
    await pumpScreen(tester, const WalletPage());
    await _addTransaction(
      tester,
      amount: 500,
      kindSegment: 'Expense',
      categoryLabel: 'Food',
    );
    expect(find.text('-500'), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.trash2));
    await tester.pumpAndSettle();
    expect(find.text('Delete this transaction?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    // The delete is a real async write; give it room before settling so
    // the confirmation snackbar is actually on screen for the expects.
    await _flush(tester);
    await _flush(tester);
    await tester.pumpAndSettle();

    expect(find.text('-500'), findsNothing);
    expect(find.text('Transaction deleted'), findsOneWidget);
    expect(find.text('No transactions yet'), findsOneWidget);
  });

  testWidgets('budget card shows left-this-month; income stays separate',
      (tester) async {
    await pumpScreen(tester, const WalletPage());
    await _addTransaction(
      tester,
      amount: 500,
      kindSegment: 'Expense',
      categoryLabel: 'Food',
    );

    // Set a 10,000 budget through the sheet.
    await tester.tap(find.text('Set budget'));
    await tester.pumpAndSettle();
    await _typeAmount(tester, '10000');
    await tester.tap(_inSheet('Save'));
    await _waitSheetClosed(tester);

    expect(find.text('Budget saved'), findsOneWidget);
    // left = 10,000 − 500 = 9,500; bar text "500 of 10,000" at 5%.
    expect(find.text('9,500'), findsOneWidget);
    expect(find.text('Left this month'), findsOneWidget);
    expect(find.text('500 of 10,000'), findsOneWidget);
    expect(find.text('5%'), findsOneWidget);

    // Income adds to the Income card, never to "Left this month".
    await _addTransaction(
      tester,
      amount: 20000,
      kindSegment: 'Income',
      categoryLabel: 'Salary',
    );

    expect(find.text('+20,000'), findsOneWidget);
    expect(find.text('9,500'), findsOneWidget); // left unchanged
    expect(find.text('20,000'), findsWidgets); // income stat + category row
  });

  testWidgets('month navigation changes the viewed totals', (tester) async {
    // Seed one expense last month and one today.
    await tester.runAsync(() async {
      await LocalStore.writeWalletTransaction(
        WalletTransaction(
          id: 'old',
          kind: WalletKind.expense,
          amount: 300,
          categoryId: 'rent',
          localDate: _prevMonthDay(10),
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );
      await LocalStore.writeWalletTransaction(
        WalletTransaction(
          id: 'now',
          kind: WalletKind.expense,
          amount: 100,
          categoryId: 'food',
          localDate: _today(),
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );
    });
    await pumpScreen(tester, const WalletPage());

    // Current month shows only this month's 100; no "This month" jump.
    expect(find.text('-100'), findsOneWidget);
    expect(find.text('This month'), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.chevronLeft));
    await tester.pumpAndSettle();

    // Previous month: only the 300 rent row; jump button appears.
    expect(find.text('-300'), findsOneWidget);
    expect(find.text('-100'), findsNothing);
    expect(find.text('This month'), findsOneWidget);

    await tester.tap(find.text('This month'));
    await tester.pumpAndSettle();
    expect(find.text('-100'), findsOneWidget);
    expect(find.text('-300'), findsNothing);
  });

  testWidgets('hidden category is not pickable but old rows keep labels',
      (tester) async {
    // Hide 'transport' and log one transport expense before pumping.
    await tester.runAsync(() async {
      await LocalStore.writeWalletCategoryPref(
        const WalletCategoryPref(id: 'transport', hidden: true),
      );
      await LocalStore.writeWalletTransaction(
        WalletTransaction(
          id: 't1',
          kind: WalletKind.expense,
          amount: 250,
          categoryId: 'transport',
          localDate: _today(),
          createdAt: DateTime(2020),
          updatedAt: DateTime(2020),
        ),
      );
    });
    await pumpScreen(tester, const WalletPage());

    // Old transaction still renders its resolved label (row + summary).
    expect(find.text('Transport'), findsWidgets);
    expect(find.text('-250'), findsOneWidget);

    // The picker no longer offers it.
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(_inSheet('Transport'), findsNothing);
    expect(_inSheet('Food'), findsWidgets);
  });
}
