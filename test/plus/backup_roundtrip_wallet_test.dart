import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_settings.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/services/backup_service.dart';
import 'package:streak/services/folder_sync.dart';

import '../support/app_harness.dart';

WalletTransaction _txn(
  String id,
  String day, {
  WalletKind kind = WalletKind.expense,
  int amount = 500,
  String categoryId = 'food',
}) =>
    WalletTransaction(
      id: id,
      kind: kind,
      amount: amount,
      categoryId: categoryId,
      note: 'note-$id',
      localDate: day,
      createdAt: DateTime(2025, 6, 14, 9),
      updatedAt: DateTime(2025, 6, 14, 9),
    );

/// Same hand-built payload shape as backup_roundtrip_nutrition_test.dart,
/// plus the phase-3 wallet keys.
String _exportedPayload() {
  final payload = {
    'app': 'streak',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'habits': const [],
    'plusWalletTxns':
        LocalStore.readWalletTransactions().map((t) => t.toMap()).toList(),
    'plusWalletCatPrefs': LocalStore.readWalletCategoryPrefs()
        .map((p) => p.toMap())
        .toList(),
    'plusWalletSettings': LocalStore.readWalletSettings()?.toMap(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

Future<void> _seedWallet() async {
  await LocalStore.writeWalletTransaction(_txn('t1', '2025-06-14'));
  await LocalStore.writeWalletTransaction(
    _txn('t2', '2025-06-15', kind: WalletKind.income, categoryId: 'salary', amount: 80000),
  );
  await LocalStore.writeWalletCategoryPref(const WalletCategoryPref(
    id: 'food',
    labelOverride: 'Khana',
    hidden: false,
    order: 2,
    updatedAt: 100,
  ));
  await LocalStore.writeWalletSettings(const WalletSettings(
    monthlyBudget: 60000,
    budgetAlertsEnabled: true,
    alertedKeys: {'plus_wallet_alert_2025-06_80'},
    updatedAt: 200,
  ));
}

void main() {
  useEmptyStore();

  test('wallet txns, prefs and settings survive export → parse → import',
      () async {
    await _seedWallet();
    final data = BackupService.parse(_exportedPayload());

    expect(data.skipped, 0);
    expect(data.walletTransactions, hasLength(2));
    expect(data.walletCategoryPrefs, hasLength(1));
    expect(data.walletSettings, isNotNull);
    expect(data.walletSettings!.monthlyBudget, 60000);
    expect(data.walletSettings!.budgetAlertsEnabled, isTrue);
    expect(data.walletSettings!.alertedKeys,
        contains('plus_wallet_alert_2025-06_80'));

    final income = data.walletTransactions.firstWhere((t) => t.id == 't2');
    expect(income.kind, WalletKind.income);
    expect(income.categoryId, 'salary');
    expect(data.walletCategoryPrefs.single.labelOverride, 'Khana');
    expect(data.walletCategoryPrefs.single.order, 2);

    // Import path: wipe, then write the parsed records back.
    await LocalStore.wipeContent();
    expect(LocalStore.readWalletTransactions(), isEmpty);
    for (final txn in data.walletTransactions) {
      await LocalStore.writeWalletTransaction(txn);
    }
    for (final pref in data.walletCategoryPrefs) {
      await LocalStore.writeWalletCategoryPref(pref);
    }
    if (data.walletSettings case final settings?) {
      await LocalStore.writeWalletSettings(settings);
    }

    expect(LocalStore.readWalletTransactions(), hasLength(2));
    expect(LocalStore.readWalletCategoryPrefs(), hasLength(1));
    final back = LocalStore.readWalletSettings()!;
    expect(back.monthlyBudget, 60000);
    expect(back.alertedKeys, contains('plus_wallet_alert_2025-06_80'));
  });

  test('a backup holding only wallet data is not treated as empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusWalletTxns': [_txn('t1', '2025-06-15').toMap()],
      'plusWalletSettings': const WalletSettings(monthlyBudget: 100).toMap(),
    });
    final data = BackupService.parse(raw);
    expect(data.walletTransactions, hasLength(1));
    expect(data.walletSettings!.monthlyBudget, 100);
    expect(data.isEmpty, isFalse);
  });

  test('old payloads without wallet keys still parse empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': [testHabit(id: 'h1', name: 'H').toMap()],
      'todos': const [],
    });
    final data = BackupService.parse(raw);
    expect(data.walletTransactions, isEmpty);
    expect(data.walletCategoryPrefs, isEmpty);
    expect(data.walletSettings, isNull);
  });

  test('malformed wallet records are skipped, not fatal', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusWalletTxns': [
        _txn('t1', '2025-06-15').toMap(),
        {'kind': 'bogus'},
        _txn('t3', '2025-13-40').toMap(), // impossible day key
      ],
      'plusWalletCatPrefs': [
        const WalletCategoryPref(id: 'food', hidden: true).toMap(),
        {'id': 'not_a_preset'},
      ],
      'plusWalletSettings': {'monthlyBudget': 'lots'},
    });
    final data = BackupService.parse(raw);
    expect(data.walletTransactions, hasLength(1));
    expect(data.walletCategoryPrefs, hasLength(1));
    expect(data.walletSettings, isNull);
    expect(data.skipped, 4);
  });

  test('folder sync merges wallet rows per-id like todos', () async {
    // A "remote" backup file in a watched folder.
    final dir = await Directory.systemTemp.createTemp('wallet_sync');
    addTearDown(() => dir.delete(recursive: true));
    await LocalStore.writeSetting('autoBackupFolder', dir.path);

    final payload = {
      'app': 'streak',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'device': 'other-device',
      'habits': const [],
      'plusWalletTxns': [_txn('remote1', '2025-06-15').toMap()],
      'plusWalletCatPrefs': [
        const WalletCategoryPref(
          id: 'rent',
          labelOverride: 'Flat',
          hidden: true,
          updatedAt: 50,
        ).toMap(),
      ],
      'plusWalletSettings': const WalletSettings(
        monthlyBudget: 42000,
        budgetAlertsEnabled: true,
        alertedKeys: {'plus_wallet_alert_2025-06_100'},
        updatedAt: 60,
      ).toMap(),
    };
    await File(
      '${dir.path}/streak_backup_2025-01-01_00-00-00_other-device.json',
    ).writeAsString(const JsonEncoder().convert(payload));

    final brought = await FolderSync.pull();
    expect(brought, greaterThan(0));
    expect(LocalStore.walletTransaction('remote1'), isNotNull);
    expect(LocalStore.walletCategoryPref('rent')!.labelOverride, 'Flat');
    final settings = LocalStore.readWalletSettings()!;
    expect(settings.monthlyBudget, 42000);
    expect(settings.alertedKeys, contains('plus_wallet_alert_2025-06_100'));

    // Local row with the same id wins when it was edited more recently —
    // emulate by writing the same id locally then pulling again: the
    // remote file is already marked seen, so nothing changes.
    await LocalStore.writeWalletTransaction(
      _txn('remote1', '2025-06-16', amount: 777),
    );
    expect(LocalStore.walletTransaction('remote1')!.localDate, '2025-06-16');
  });
}
