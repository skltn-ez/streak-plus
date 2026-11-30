import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/habits/widgets/today_wallet_card.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

import '../support/app_harness.dart';

// plus: the Today "Budget left" mini card must never truncate its label
// or value — at the default scale or at 1.3x font.

void main() {
  useEmptyStore();

  Widget host(Widget card) => Scaffold(
        body: Center(
          child: SizedBox(width: 170, child: card),
        ),
      );

  Future<void> seedSpent(WidgetTester tester) async {
    await tester.runAsync(() async {
      await LocalStore.writeWalletTransactions([
        WalletTransaction(
          id: 't1',
          kind: WalletKind.expense,
          amount: 50,
          categoryId: 'food',
          localDate: fuelDayKey(AppClock.today()),
          createdAt: DateTime(2024),
          updatedAt: DateTime(2024),
        ),
      ]);
    });
  }

  Future<void> setBudget(WidgetTester tester, int amount) async {
    final wallet = tester
        .element(find.byType(TodayWalletCard))
        .read<WalletController>();
    await tester.runAsync(() => wallet.setMonthlyBudget(amount));
    await tester.pumpAndSettle();
  }

  for (final scale in [1.0, 1.3]) {
    testWidgets('full card does not truncate at ${scale}x font',
        (tester) async {
      await seedSpent(tester);
      await pumpScreen(
        tester,
        host(const TodayWalletCard()),
        textScale: scale,
      );
      await setBudget(tester, 5000);

      expect(tester.takeException(), isNull);
      expect(find.text('Budget left'), findsOneWidget);
      expect(find.text('4,950'), findsOneWidget);
    });

    testWidgets('compact card does not truncate at ${scale}x font',
        (tester) async {
      await seedSpent(tester);
      await pumpScreen(
        tester,
        host(const TodayWalletCard(compact: true)),
        textScale: scale,
      );
      await setBudget(tester, 5000);

      expect(tester.takeException(), isNull);
      expect(find.text('Budget left'), findsOneWidget);
      expect(find.text('4,950'), findsOneWidget);
    });
  }
}
