/// Wallet settings record in the `plus_wallet_settings` box (Streak+
/// phase 3, docs/plus/phase-3.md §1/§3).
///
/// A single row keyed [walletSettingsRecordId] holds the one overall
/// monthly budget, the opt-in budget-alert switch and the per-month
/// notification dedup keys (`plus_wallet_alert_<YYYY-MM>_80` /
/// `plus_wallet_alert_<YYYY-MM>_100`). The budget is NOT per-month —
/// "Left this month" always compares the viewed calendar month's totals
/// against it, so it resets implicitly on the 1st.
library;

/// Box key of the single settings row.
const walletSettingsRecordId = 'settings';

/// Same bounds as transaction amounts: 0 = unset, otherwise 1–10,000,000.
const maxWalletBudget = 10000000;

/// Dedup-key prefixes for the once-per-month budget alerts.
String walletAlertKey(String monthKey, int percent) =>
    'plus_wallet_alert_${monthKey}_$percent';

class WalletSettings {
  const WalletSettings({
    this.monthlyBudget = 0,
    this.budgetAlertsEnabled = false,
    this.alertedKeys = const {},
    this.updatedAt = 0,
  });

  /// Whole NPR; 0 means no budget is set.
  final int monthlyBudget;

  /// Opt-in: budget threshold notifications. Default OFF.
  final bool budgetAlertsEnabled;

  /// `plus_wallet_alert_<YYYY-MM>_<pct>` keys already notified, so each
  /// threshold fires at most once per calendar month.
  final Set<String> alertedKeys;

  /// Epoch milliseconds — folder sync picks the newer row.
  final int updatedAt;

  WalletSettings copyWith({
    int? monthlyBudget,
    bool? budgetAlertsEnabled,
    Set<String>? alertedKeys,
    int? updatedAt,
  }) =>
      WalletSettings(
        monthlyBudget: monthlyBudget ?? this.monthlyBudget,
        budgetAlertsEnabled: budgetAlertsEnabled ?? this.budgetAlertsEnabled,
        alertedKeys: alertedKeys ?? this.alertedKeys,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'monthlyBudget': monthlyBudget,
        'budgetAlertsEnabled': budgetAlertsEnabled,
        'alertedKeys': alertedKeys.toList()..sort(),
        'updatedAt': updatedAt,
      };

  /// Tolerant parser: throws [FormatException] on malformed data so the
  /// store reader can skip the record.
  factory WalletSettings.fromMap(Map<String, dynamic> map) {
    final budget = map['monthlyBudget'];
    if (budget is! num ||
        budget != budget.toInt() ||
        budget < 0 ||
        budget > maxWalletBudget) {
      throw const FormatException('wallet budget out of bounds');
    }
    final rawKeys = map['alertedKeys'];
    final Set<String> alerted;
    if (rawKeys == null) {
      alerted = const {};
    } else if (rawKeys is List) {
      alerted = {
        for (final key in rawKeys)
          if (key is String && key.startsWith('plus_wallet_alert_')) key,
      };
    } else {
      throw const FormatException('wallet alertedKeys malformed');
    }
    return WalletSettings(
      monthlyBudget: budget.toInt(),
      budgetAlertsEnabled: map['budgetAlertsEnabled'] == true,
      alertedKeys: alerted,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
