import 'package:flutter_test/flutter_test.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_settings.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';

import '../support/app_harness.dart';

WalletTransaction _txn({
  String id = 't1',
  WalletKind kind = WalletKind.expense,
  int amount = 125000,
  String categoryId = 'food',
  String? note = 'Lunch',
  String localDate = '2025-06-14',
}) =>
    WalletTransaction(
      id: id,
      kind: kind,
      amount: amount,
      categoryId: categoryId,
      note: note,
      localDate: localDate,
      createdAt: DateTime(2025, 6, 14, 9, 30),
      updatedAt: DateTime(2025, 6, 14, 9, 30),
    );

void main() {
  useEmptyStore();

  group('WalletTransaction', () {
    test('toMap → fromMap round-trips every field', () {
      final txn = _txn();
      final back = WalletTransaction.fromMap(txn.toMap());
      expect(back.id, txn.id);
      expect(back.kind, WalletKind.expense);
      expect(back.amount, 125000);
      expect(back.categoryId, 'food');
      expect(back.note, 'Lunch');
      expect(back.localDate, '2025-06-14');
      expect(back.createdAt, txn.createdAt);
      expect(back.updatedAt, txn.updatedAt);
    });

    test('income kind and null note survive the round-trip', () {
      final txn = _txn(
        kind: WalletKind.income,
        categoryId: 'salary',
        note: null,
        amount: 8500000,
      );
      final back = WalletTransaction.fromMap(txn.toMap());
      expect(back.kind, WalletKind.income);
      expect(back.note, isNull);
      expect(back.amount, 8500000);
    });

    test('copyWith can clear the note', () {
      final txn = _txn().copyWith(clearNote: true, amount: 500);
      expect(txn.note, isNull);
      expect(txn.amount, 500);
      expect(txn.id, 't1');
    });

    test('malformed records throw FormatException for the store readers',
        () {
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['amount'] = 0),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['amount'] = 10000001),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['kind'] = 'transfer'),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['localDate'] = '14-06-2025'),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['localDate'] = '2025-02-30'),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['categoryId'] = ''),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['note'] = 'x' * 141),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(_txn().toMap()..['note'] = 42),
        throwsFormatException,
      );
      expect(
        () => WalletTransaction.fromMap(const {'id': 'x'}),
        throwsFormatException,
      );
    });

    test('note trims and empty becomes null at the model level', () {
      final txn = _txn(note: '  lunch  ');
      expect(WalletTransaction.fromMap(txn.toMap()).note, 'lunch');
      final map = _txn(note: '   ').toMap();
      expect(WalletTransaction.fromMap(map).note, isNull);
    });
  });

  group('WalletCategoryPref', () {
    test('round-trips override, hidden, order and updatedAt', () {
      const pref = WalletCategoryPref(
        id: 'food',
        labelOverride: 'Khana',
        hidden: true,
        order: 3,
        updatedAt: 1234,
      );
      final back = WalletCategoryPref.fromMap(pref.toMap());
      expect(back.id, 'food');
      expect(back.labelOverride, 'Khana');
      expect(back.hidden, isTrue);
      expect(back.order, 3);
      expect(back.updatedAt, 1234);
    });

    test('unknown preset ids and bad fields are rejected', () {
      expect(
        () => WalletCategoryPref.fromMap(const {'id': 'not_a_preset'}),
        throwsFormatException,
      );
      expect(
        () => WalletCategoryPref.fromMap(
            {'id': 'food', 'labelOverride': 'x' * 81}),
        throwsFormatException,
      );
      expect(
        () => WalletCategoryPref.fromMap(const {'id': 'food', 'order': 'first'}),
        throwsFormatException,
      );
    });
  });

  group('WalletSettings', () {
    test('round-trips budget, alerts flag and dedup keys', () {
      const settings = WalletSettings(
        monthlyBudget: 50000,
        budgetAlertsEnabled: true,
        alertedKeys: {
          'plus_wallet_alert_2025-06_80',
          'plus_wallet_alert_2025-06_100',
        },
        updatedAt: 777,
      );
      final back = WalletSettings.fromMap(settings.toMap());
      expect(back.monthlyBudget, 50000);
      expect(back.budgetAlertsEnabled, isTrue);
      expect(back.alertedKeys, contains('plus_wallet_alert_2025-06_80'));
      expect(back.alertedKeys, contains('plus_wallet_alert_2025-06_100'));
      expect(back.updatedAt, 777);
    });

    test('malformed budgets are rejected; missing keys default', () {
      expect(
        () => WalletSettings.fromMap(const {'monthlyBudget': -5}),
        throwsFormatException,
      );
      expect(
        () => WalletSettings.fromMap(const {'monthlyBudget': 10000001}),
        throwsFormatException,
      );
      final back = WalletSettings.fromMap(const {'monthlyBudget': 0});
      expect(back.budgetAlertsEnabled, isFalse);
      expect(back.alertedKeys, isEmpty);
    });

    test('non-alert keys in alertedKeys are filtered out', () {
      final back = WalletSettings.fromMap(const {
        'monthlyBudget': 100,
        'alertedKeys': ['plus_wallet_alert_2025-01_80', 'junk'],
      });
      expect(back.alertedKeys, {'plus_wallet_alert_2025-01_80'});
    });
  });

  group('walletAlertKey', () {
    test('matches the spec dedup key shape', () {
      expect(walletAlertKey('2025-06', 80), 'plus_wallet_alert_2025-06_80');
      expect(walletAlertKey('2025-12', 100), 'plus_wallet_alert_2025-12_100');
    });
  });
}
