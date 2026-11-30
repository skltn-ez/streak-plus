import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/classic_nav_bar.dart';
import 'package:streak/app/home_shell.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/features/habits/pages/home_page.dart';
import 'package:streak/features/habits/widgets/today_wallet_card.dart';
import 'package:streak/features/habits/widgets/today_weight_card.dart';
import 'package:streak/features/statistics/pages/statistics_page.dart';
import 'package:streak/features/statistics/widgets/wallet_insights.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/pages/wallet_page.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';
import 'package:streak/services/notification_service.dart';

import '../support/app_harness.dart';

// plus: Lane T phase-3 integration tests — Wallet tab wiring, the Today
// 2x2 mini-card grid and the Insights wallet section.

Finder navIcon(IconData icon) => find.descendant(
      of: find.byType(ClassicNavBar),
      matching: find.byIcon(icon),
    );

WalletTransaction _txn({
  required String id,
  required WalletKind kind,
  required int amount,
  required String categoryId,
  required String localDate,
}) =>
    WalletTransaction(
      id: id,
      kind: kind,
      amount: amount,
      categoryId: categoryId,
      localDate: localDate,
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    );

String _today() => fuelDayKey(AppClock.today());

String _prevMonthDay() {
  final now = AppClock.today();
  return fuelDayKey(DateTime(now.year, now.month - 1, 15));
}

Future<void> _seedTxns(
  WidgetTester tester,
  List<WalletTransaction> txns,
) =>
    tester.runAsync(() async {
      await LocalStore.writeWalletTransactions(txns);
    });

Future<void> _seedWeight(WidgetTester tester, WeightEntry entry) =>
    tester.runAsync(() async {
      await LocalStore.writeWeightEntry(entry);
    });

void main() {
  useEmptyStore();

  group('Wallet tab', () {
    testWidgets('nav shows Wallet between Fuel and Insights and opens it',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await pumpScreen(
        tester,
        const HomeShell(),
        settings: {'todosEnabled': true},
      );

      // Today · Plan · Fuel · Wallet · Insights
      expect(find.text('Wallet'), findsWidgets);
      await tester.tap(navIcon(LucideIcons.wallet));
      await tester.pumpAndSettle();
      expect(find.byType(WalletPage), findsOneWidget);
    });

    testWidgets('NotificationService.onOpenWallet selects the Wallet tab',
        (tester) async {
      addTearDown(() => NotificationService.onOpenWallet = null);
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await pumpScreen(tester, const HomeShell());

      expect(NotificationService.onOpenWallet, isNotNull);
      NotificationService.onOpenWallet!();
      await tester.pumpAndSettle();
      expect(find.byType(WalletPage), findsOneWidget);
    });
  });

  group('Today 2x2 grid', () {
    testWidgets('wide header shows all four mini cards with live values',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await _seedTxns(tester, [
        _txn(
          id: 't1',
          kind: WalletKind.expense,
          amount: 1200,
          categoryId: 'food',
          localDate: _today(),
        ),
      ]);
      await _seedWeight(
        tester,
        WeightEntry(
          id: 'w1',
          localDate: _today(),
          weightKg: 72.5,
          createdAt: 1,
          updatedAt: 1,
        ),
      );
      await pumpScreen(tester, const HomePage());

      // Widen the surface so TodayHeaderSwitch picks the wide variant
      // (todayWideWidth = 660 logical px).
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();

      final wallet = tester.element(find.byType(HomePage)).read<WalletController>();
      await tester.runAsync(() => wallet.setMonthlyBudget(5000));
      await tester.pumpAndSettle();

      expect(find.byType(TodayWeightCard), findsOneWidget);
      expect(find.byType(TodayWalletCard), findsOneWidget);
      expect(find.text('Calories left'), findsOneWidget);
      expect(find.text('Weight'), findsOneWidget);
      expect(find.text('Left this month'), findsOneWidget);
      // 5000 budget − 1200 spent = 3800 → '3,800' with '1,200 of 5,000'.
      expect(find.text('3,800'), findsOneWidget);
      expect(find.text('1,200 of 5,000'), findsOneWidget);
      expect(find.text('72.5 kg'), findsOneWidget);
    });

    testWidgets('unset budget shows the honest no-budget state',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await pumpScreen(tester, const HomePage());
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();

      expect(find.byType(TodayWalletCard), findsOneWidget);
      expect(find.text('Left this month'), findsOneWidget);
      expect(find.text('No budget set'), findsOneWidget);
    });
  });

  group('Insights wallet section', () {
    testWidgets('spending by category shows month totals and vs-last-month',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await _seedTxns(tester, [
        _txn(
          id: 't1',
          kind: WalletKind.expense,
          amount: 1200,
          categoryId: 'food',
          localDate: _today(),
        ),
        _txn(
          id: 't2',
          kind: WalletKind.expense,
          amount: 800,
          categoryId: 'transport',
          localDate: _today(),
        ),
        _txn(
          id: 't3',
          kind: WalletKind.expense,
          amount: 1000,
          categoryId: 'food',
          localDate: _prevMonthDay(),
        ),
        _txn(
          id: 't4',
          kind: WalletKind.income,
          amount: 50000,
          categoryId: 'salary',
          localDate: _today(),
        ),
      ]);
      await pumpScreen(tester, const StatisticsPage());
      await scrollToEnd(tester);

      // Wallet section + category rows with amounts and % (classic card
      // renders pct and amount as separate texts).
      final section = find.byType(WalletInsightsSection);
      expect(section, findsOneWidget);
      expect(
        find.descendant(of: section, matching: find.text('Wallet')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('Food')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('Transport')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('1,200')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('60%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('800')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('40%')),
        findsOneWidget,
      );
      // This month 2,000 vs previous 1,000 → +100%.
      expect(
        find.descendant(
          of: section,
          matching: find.textContaining('100% vs last month'),
        ),
        findsOneWidget,
      );
      // Income group lists salary separately from expenses.
      expect(
        find.descendant(of: section, matching: find.text('Salary')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: section, matching: find.text('50,000')),
        findsWidgets,
      );
    });

    testWidgets('empty month shows the honest no-spending state',
        (tester) async {
      await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
      await pumpScreen(tester, const StatisticsPage());
      await scrollToEnd(tester);

      expect(
        find.descendant(
          of: find.byType(WalletInsightsSection),
          matching: find.text('No spending recorded this month.'),
        ),
        findsOneWidget,
      );
    });
  });
}
