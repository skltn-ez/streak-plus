import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

import '../support/app_harness.dart';

String _today() => fuelDayKey(AppClock.today());

class _Alerts {
  final shown = <(String title, String body)>[];
  var permissionRequests = 0;
  var sinkResult = true;
}

Future<WalletController> _controller(_Alerts alerts) async {
  final controller = WalletController(
    permissionRequester: () async {
      alerts.permissionRequests++;
      return true;
    },
    alertSink: (title, body) async {
      alerts.shown.add((title, body));
      return alerts.sinkResult;
    },
  );
  addTearDown(controller.dispose);
  return controller;
}

Future<WalletTransaction> _expense(
  WalletController c, {
  required int amount,
  String categoryId = 'food',
  String? localDate,
}) =>
    c.addTransaction(
      kind: WalletKind.expense,
      amount: amount,
      categoryId: categoryId,
      localDate: localDate ?? _today(),
    );

void main() {
  useEmptyStore();

  test('alerts are opt-in: off by default, nothing fires over budget',
      () async {
    final alerts = _Alerts();
    final c = await _controller(alerts);
    expect(c.budgetAlertsEnabled, isFalse);
    expect(alerts.permissionRequests, 0);
    await c.setMonthlyBudget(1000);
    await _expense(c, amount: 950);
    await c.checkBudgetAlerts();
    expect(alerts.shown, isEmpty);
  });

  test('enabling alerts requests permission lazily, once', () async {
    final alerts = _Alerts();
    final c = await _controller(alerts);
    await c.setBudgetAlertsEnabled(true);
    expect(c.budgetAlertsEnabled, isTrue);
    expect(alerts.permissionRequests, 1);
    // Already enabled → no second request.
    await c.setBudgetAlertsEnabled(true);
    expect(alerts.permissionRequests, 1);
    await c.setBudgetAlertsEnabled(false);
    expect(c.budgetAlertsEnabled, isFalse);
    await _expense(c, amount: 2000);
    await c.checkBudgetAlerts();
    expect(alerts.shown, isEmpty);
  });

  test('80% fires once with formatted amounts; 100% fires once', () async {
    final alerts = _Alerts();
    final c = await _controller(alerts);
    await c.setBudgetAlertsEnabled(true);
    await c.setMonthlyBudget(10000);

    await _expense(c, amount: 7999);
    expect(alerts.shown, isEmpty); // below 80%
    await _expense(c, amount: 1); // exactly 80%
    expect(alerts.shown, hasLength(1));
    expect(alerts.shown.single.$1, 'Budget 80% used');
    expect(alerts.shown.single.$2, '8,000 of 10,000 spent this month');

    await _expense(c, amount: 100); // still in the 80s — deduped
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(1));

    await _expense(c, amount: 2500); // 10,600 ≥ 100%
    expect(alerts.shown, hasLength(2));
    expect(alerts.shown.last.$1, 'Budget reached');
    expect(alerts.shown.last.$2, contains('10,000'));

    // Once each per month — further writes and manual checks stay quiet.
    await _expense(c, amount: 500);
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(2));
  });

  test('jumping straight past 100% fires only the 100 alert', () async {
    final alerts = _Alerts();
    final c = await _controller(alerts);
    await c.setBudgetAlertsEnabled(true);
    await c.setMonthlyBudget(1000);
    await _expense(c, amount: 1500);
    expect(alerts.shown, hasLength(1));
    expect(alerts.shown.single.$1, 'Budget reached');
  });

  test('dedup keys are per month: a simulated past month fires again',
      () async {
    final alerts = _Alerts();
    final c = await _controller(alerts);
    await c.setBudgetAlertsEnabled(true);
    await c.setMonthlyBudget(1000);

    // Last month: 90% spent → 80 alert for THAT month.
    final now = AppClock.today();
    final prevMonthDay =
        fuelDayKey(DateTime(now.year, now.month - 1, 15));
    final prevMonth = WalletController.monthKeyOf(prevMonthDay);
    await _expense(c, amount: 900, localDate: prevMonthDay);
    await c.checkBudgetAlerts(monthKey: prevMonth);
    expect(alerts.shown, hasLength(1));
    expect(alerts.shown.single.$1, 'Budget 80% used');
    // Same month again → deduped.
    await c.checkBudgetAlerts(monthKey: prevMonth);
    expect(alerts.shown, hasLength(1));

    // This month independently: crossing 80% fires its own alert.
    await _expense(c, amount: 850);
    expect(alerts.shown, hasLength(2));
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(2));
  });

  test('a failed show is retried on the next check (no dedup written)',
      () async {
    final alerts = _Alerts()..sinkResult = false;
    final c = await _controller(alerts);
    await c.setBudgetAlertsEnabled(true);
    await c.setMonthlyBudget(1000);
    await _expense(c, amount: 900);
    expect(alerts.shown, hasLength(1));
    // Sink reported failure → key not persisted → retry fires again.
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(2));
    alerts.sinkResult = true;
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(3));
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(3)); // now deduped
  });

  test('deleting a transaction can drop spend but never re-fires alerts',
      () async {
    final alerts = _Alerts();
    final c = await _controller(alerts);
    await c.setBudgetAlertsEnabled(true);
    await c.setMonthlyBudget(1000);
    final txn = await _expense(c, amount: 900);
    expect(alerts.shown, hasLength(1));
    await c.deleteTransaction(txn.id);
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(1));
    // Re-crossing the same threshold still cannot re-fire this month.
    await _expense(c, amount: 950);
    await c.checkBudgetAlerts();
    expect(alerts.shown, hasLength(1));
  });

  test('monthKeyOf feeds the current-month check', () {
    expect(WalletController.monthKeyOf('2026-11-30'), '2026-11');
  });
}
