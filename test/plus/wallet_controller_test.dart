import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

import '../support/app_harness.dart';

String _today() => fuelDayKey(AppClock.today());
String _daysAgo(int n) =>
    fuelDayKey(AppClock.today().subtract(Duration(days: n)));

Future<WalletController> _controller({
  Future<bool> Function()? permissionRequester,
  Future<bool> Function(String title, String body)? alertSink,
}) async {
  final controller = WalletController(
    permissionRequester: permissionRequester,
    alertSink: alertSink,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  useEmptyStore();

  group('transactions CRUD', () {
    test('addTransaction stores bounds-checked rows with own localDate',
        () async {
      final c = await _controller();
      final day = _daysAgo(2);
      final txn = await c.addTransaction(
        kind: WalletKind.expense,
        amount: 450,
        categoryId: 'food',
        note: '  momo  ',
        localDate: day,
      );
      expect(txn.localDate, day);
      expect(txn.note, 'momo');
      expect(txn.kind, WalletKind.expense);
      expect(c.transactions, hasLength(1));
      expect(LocalStore.readWalletTransactions(), hasLength(1));
    });

    test('amount bounds are enforced on add and update', () async {
      final c = await _controller();
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 0,
          categoryId: 'food',
          localDate: _today(),
        ),
        throwsArgumentError,
      );
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 10000001,
          categoryId: 'food',
          localDate: _today(),
        ),
        throwsArgumentError,
      );
      final txn = await c.addTransaction(
        kind: WalletKind.expense,
        amount: 100,
        categoryId: 'food',
        localDate: _today(),
      );
      await expectLater(
        c.updateTransaction(txn.copyWith(amount: 0)),
        throwsArgumentError,
      );
    });

    test('note over 140 chars and future dates are rejected', () async {
      final c = await _controller();
      final future = fuelDayKey(AppClock.today().add(const Duration(days: 1)));
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 10,
          categoryId: 'food',
          note: 'x' * 141,
          localDate: _today(),
        ),
        throwsArgumentError,
      );
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 10,
          categoryId: 'food',
          localDate: future,
        ),
        throwsArgumentError,
      );
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 10,
          categoryId: 'food',
          localDate: 'not-a-date',
        ),
        throwsArgumentError,
      );
    });

    test('category must be a preset matching the transaction kind',
        () async {
      final c = await _controller();
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 10,
          categoryId: 'salary', // income preset
          localDate: _today(),
        ),
        throwsArgumentError,
      );
      await expectLater(
        c.addTransaction(
          kind: WalletKind.expense,
          amount: 10,
          categoryId: 'bogus',
          localDate: _today(),
        ),
        throwsArgumentError,
      );
      final income = await c.addTransaction(
        kind: WalletKind.income,
        amount: 50000,
        categoryId: 'salary',
        localDate: _today(),
      );
      expect(income.categoryId, 'salary');
    });

    test('updateTransaction rewrites in place; deleteTransaction removes',
        () async {
      final c = await _controller();
      final txn = await c.addTransaction(
        kind: WalletKind.expense,
        amount: 200,
        categoryId: 'transport',
        localDate: _today(),
      );
      await c.updateTransaction(txn.copyWith(amount: 350, note: 'taxi'));
      expect(c.transactions.single.amount, 350);
      expect(c.transactions.single.note, 'taxi');
      expect(LocalStore.walletTransaction(txn.id)!.amount, 350);
      await c.deleteTransaction(txn.id);
      expect(c.transactions, isEmpty);
      expect(LocalStore.readWalletTransactions(), isEmpty);
    });
  });

  group('month aggregates', () {
    test('month boundary: last day of month counts there, year rolls over',
        () async {
      final c = await _controller();
      // Dynamic past dates: last day of last month vs first day of this
      // month — always in the past and always consecutive months (Dec→Jan
      // when the test runs in January).
      final now = AppClock.today();
      final lastOfPrev = fuelDayKey(DateTime(now.year, now.month, 0));
      final firstOfThis = fuelDayKey(DateTime(now.year, now.month, 1));
      final midPrev = fuelDayKey(DateTime(now.year, now.month - 1, 15));
      final prevMonth = WalletController.monthKeyOf(lastOfPrev);
      final thisMonth = WalletController.monthKeyOf(firstOfThis);
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 100,
        categoryId: 'food',
        localDate: lastOfPrev,
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 200,
        categoryId: 'food',
        localDate: midPrev,
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 300,
        categoryId: 'food',
        localDate: firstOfThis,
      );
      await c.addTransaction(
        kind: WalletKind.income,
        amount: 5000,
        categoryId: 'salary',
        localDate: firstOfThis,
      );
      expect(c.spentForMonth(prevMonth), 300);
      expect(c.spentForMonth(thisMonth), 300);
      expect(c.incomeForMonth(thisMonth), 5000);
      expect(c.spentForPreviousMonth(thisMonth), 300);
      expect(c.spentForPreviousMonth(prevMonth), 0);
    });

    test('leftForMonth is null unset and goes negative over budget',
        () async {
      final c = await _controller();
      final month = WalletController.monthKeyOf(_today());
      expect(c.leftForMonth(month), isNull);
      await c.setMonthlyBudget(1000);
      expect(c.leftForMonth(month), 1000);
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 400,
        categoryId: 'food',
        localDate: _today(),
      );
      expect(c.leftForMonth(month), 600);
      // Income does NOT inflate the budget.
      await c.addTransaction(
        kind: WalletKind.income,
        amount: 99999,
        categoryId: 'salary',
        localDate: _today(),
      );
      expect(c.leftForMonth(month), 600);
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 700,
        categoryId: 'food',
        localDate: _today(),
      );
      expect(c.leftForMonth(month), -100);
    });

    test('setMonthlyBudget bounds: 0 or 1..10,000,000', () async {
      final c = await _controller();
      await c.setMonthlyBudget(0);
      expect(c.monthlyBudget, 0);
      await expectLater(c.setMonthlyBudget(-1), throwsArgumentError);
      await expectLater(c.setMonthlyBudget(10000001), throwsArgumentError);
      await c.setMonthlyBudget(250000);
      expect(c.monthlyBudget, 250000);
      expect(LocalStore.readWalletSettings()!.monthlyBudget, 250000);
    });

    test('transactionsForMonth groups days descending', () async {
      final c = await _controller();
      // Two days inside last month (always past, same month) plus one in
      // this month that must not leak into last month's groups.
      final now = AppClock.today();
      final d1 = fuelDayKey(DateTime(now.year, now.month - 1, 10));
      final d3 = fuelDayKey(DateTime(now.year, now.month - 1, 20));
      final thisMonthDay = fuelDayKey(DateTime(now.year, now.month, 1));
      final month = WalletController.monthKeyOf(d1);
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 10,
        categoryId: 'food',
        localDate: d1,
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 20,
        categoryId: 'food',
        localDate: d3,
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 30,
        categoryId: 'food',
        localDate: d1,
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 999,
        categoryId: 'food',
        localDate: thisMonthDay,
      );
      final groups = c.transactionsForMonth(month);
      expect(groups.map((g) => g.dayKey), [d3, d1]);
      expect(groups.last.transactions, hasLength(2));
      expect(groups.last.transactions.fold<int>(
          0, (s, t) => s + t.amount), 40);
      expect(c.transactionsForMonth(WalletController.monthKeyOf(thisMonthDay))
          .single
          .transactions
          .single
          .amount, 999);
    });

    test('categoryTotalsForMonth sorts expenses desc; hidden still counts',
        () async {
      final c = await _controller();
      final month = WalletController.monthKeyOf(_today());
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 100,
        categoryId: 'food',
        localDate: _today(),
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 300,
        categoryId: 'rent',
        localDate: _today(),
      );
      await c.addTransaction(
        kind: WalletKind.expense,
        amount: 50,
        categoryId: 'food',
        localDate: _today(),
      );
      await c.addTransaction(
        kind: WalletKind.income,
        amount: 9999,
        categoryId: 'salary',
        localDate: _today(),
      );
      var totals = c.categoryTotalsForMonth(month);
      expect(totals.map((t) => t.categoryId), ['rent', 'food']);
      expect(totals.first.total, 300);
      expect(totals.last.total, 150);
      expect(totals.last.count, 2);
      // Income side is separate.
      totals = c.categoryTotalsForMonth(month, income: true);
      expect(totals.single.categoryId, 'salary');
      expect(totals.single.total, 9999);
      // Hide 'food' — old transactions still count toward totals.
      await c.setCategoryHidden('food', true);
      totals = c.categoryTotalsForMonth(month);
      expect(totals.firstWhere((t) => t.categoryId == 'food').total, 150);
    });
  });

  group('formatNpr + monthKeyOf', () {
    test('Indian digit grouping', () {
      expect(WalletController.formatNpr(0), '0');
      expect(WalletController.formatNpr(999), '999');
      expect(WalletController.formatNpr(1000), '1,000');
      expect(WalletController.formatNpr(125000), '1,25,000');
      expect(WalletController.formatNpr(10000000), '1,00,00,000');
      expect(WalletController.formatNpr(-1200), '-1,200');
    });

    test('monthKeyOf takes the YYYY-MM prefix', () {
      expect(WalletController.monthKeyOf('2025-12-31'), '2025-12');
      expect(WalletController.monthKeyOf('2026-01-01'), '2026-01');
    });
  });

  group('persistence', () {
    test('transactions, prefs and settings survive a reload', () async {
      final first = WalletController();
      await first.addTransaction(
        kind: WalletKind.expense,
        amount: 123,
        categoryId: 'bills',
        localDate: _today(),
      );
      await first.setMonthlyBudget(5000);
      await first.renameCategory('bills', 'Utilities');
      await first.setCategoryHidden('shopping', true);
      await first.reorderCategory('other', 0);
      first.dispose();
      final second = WalletController();
      addTearDown(second.dispose);
      expect(second.transactions, hasLength(1));
      expect(second.monthlyBudget, 5000);
      expect(second.categoryById('bills')!.label, 'Utilities');
      // Hidden categories leave the pickers but stay resolvable.
      final visible = second.expenseCategories.map((c) => c.id).toList();
      expect(visible, isNot(contains('shopping')));
      expect(second.categoryById('shopping')!.hidden, isTrue);
      expect(second.allCategories.map((c) => c.id), contains('shopping'));
      // 'other' moved from last to right after 'food' (order 0 ties with
      // food's default; preset position breaks the tie).
      expect(visible.take(2), ['food', 'other']);
    });
  });
}
