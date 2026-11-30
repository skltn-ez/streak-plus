import 'dart:async';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/i18n/app_locale.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_settings.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/l10n/app_localizations.dart';
import 'package:streak/l10n/app_localizations_en.dart';
import 'package:streak/services/notification_service.dart';
import 'package:streak/services/plus/wallet_alert_service.dart';
import 'package:uuid/uuid.dart';

/// Transactions of one calendar day inside [WalletController.transactionsForMonth].
class WalletDayGroup {
  const WalletDayGroup({required this.dayKey, required this.transactions});

  /// 'YYYY-MM-DD'.
  final String dayKey;
  final List<WalletTransaction> transactions;
}

/// Expense (or income) total of one category inside a month.
class WalletCategoryTotal {
  const WalletCategoryTotal({
    required this.categoryId,
    required this.total,
    required this.count,
  });

  final String categoryId;
  final int total;
  final int count;
}

/// Owns the Streak+ wallet data (docs/plus/phase-3.md): expense/income
/// transactions, preset-category prefs (rename/hide/reorder) and the
/// single monthly budget + budget-alert settings.
///
/// Loads the three `plus_wallet_*` stores once, exposes them sorted plus
/// derived month totals, and writes mutations through [LocalStore] so
/// folder sync and backups see the change stamps. Every transaction
/// keeps its own `localDate`; month keys are 'YYYY-MM' prefixes of that
/// stored string — never derived from a timestamp.
///
/// Category labels are resolved here (presets have no stored label):
/// the user's `labelOverride` wins, otherwise the `plus_wallet_cat_<id>`
/// l10n string for the app locale, loaded asynchronously at startup —
/// English until then, and [notifyListeners] fires when it arrives.
class WalletController extends ChangeNotifier {
  WalletController({
    Future<bool> Function()? permissionRequester,
    Future<bool> Function(String title, String body)? alertSink,
  })  : _permissionRequester =
            permissionRequester ?? _defaultPermissionRequest,
        _alertSink = alertSink ?? WalletAlertService.show {
    _txns = LocalStore.readWalletTransactions()..sort(_txnOrder);
    _prefs = {
      for (final pref in LocalStore.readWalletCategoryPrefs()) pref.id: pref,
    };
    _settings = LocalStore.readWalletSettings() ?? const WalletSettings();
    unawaited(_loadStrings().then((strings) {
      if (identical(strings, _strings)) return;
      _strings = strings;
      notifyListeners();
    }));
  }

  static const _ids = Uuid();

  /// Injectable seams for tests — the plugin-backed defaults live in
  /// `WalletAlertService` / `NotificationService`.
  final Future<bool> Function() _permissionRequester;
  final Future<bool> Function(String title, String body) _alertSink;

  late List<WalletTransaction> _txns;
  late Map<String, WalletCategoryPref> _prefs;
  late WalletSettings _settings;
  AppLocalizations _strings = AppLocalizationsEn();

  // ---- raw state --------------------------------------------------------

  /// All transactions, ordered by localDate, createdAt, id.
  List<WalletTransaction> get transactions => List.unmodifiable(_txns);

  /// Transactions on one 'YYYY-MM-DD' day.
  List<WalletTransaction> transactionsOn(String localDate) => List.unmodifiable(
        _txns.where((t) => t.localDate == localDate),
      );

  // ---- categories ---------------------------------------------------------

  /// Visible expense categories in the user's order.
  List<WalletCategory> get expenseCategories =>
      _categories(income: false, visibleOnly: true);

  /// Visible income categories in the user's order.
  List<WalletCategory> get incomeCategories =>
      _categories(income: true, visibleOnly: true);

  /// Every preset resolved (hidden included), expenses first then income,
  /// each in effective order — feeds the manage sheet.
  List<WalletCategory> get allCategories => [
        ..._categories(income: false, visibleOnly: false),
        ..._categories(income: true, visibleOnly: false),
      ];

  /// Resolves any preset id — including hidden ones — so transactions
  /// logged before a category was hidden still render. Null for ids that
  /// are not presets (there are no custom categories in v1).
  WalletCategory? categoryById(String id) {
    final preset = walletPresetById(id);
    if (preset == null) return null;
    return _resolve(preset);
  }

  List<WalletCategory> _categories({
    required bool income,
    required bool visibleOnly,
  }) {
    final out = <({int index, WalletCategory category})>[];
    var index = 0;
    for (final preset in walletCategoryPresets) {
      if (preset.isIncome != income) continue;
      final category = _resolve(preset, presetIndex: index);
      index++;
      if (visibleOnly && category.hidden) continue;
      out.add((index: index - 1, category: category));
    }
    out.sort((a, b) {
      final byOrder = a.category.order.compareTo(b.category.order);
      if (byOrder != 0) return byOrder;
      final byIndex = a.index.compareTo(b.index);
      return byIndex != 0 ? byIndex : a.category.id.compareTo(b.category.id);
    });
    return [for (final entry in out) entry.category];
  }

  WalletCategory _resolve(WalletCategoryPreset preset, {int? presetIndex}) {
    final pref = _prefs[preset.id];
    final override = pref?.labelOverride?.trim();
    return WalletCategory(
      id: preset.id,
      icon: preset.icon,
      label: override != null && override.isNotEmpty
          ? override
          : _presetLabel(preset.id),
      isIncome: preset.isIncome,
      hidden: pref?.hidden ?? false,
      order: pref?.order ?? presetIndex ?? _presetIndex(preset.id),
    );
  }

  static int _presetIndex(String id) {
    final preset = walletPresetById(id);
    if (preset == null) return 0;
    var index = 0;
    for (final candidate in walletCategoryPresets) {
      if (candidate.isIncome != preset.isIncome) continue;
      if (candidate.id == id) return index;
      index++;
    }
    return 0;
  }

  String _presetLabel(String id) => switch (id) {
        'food' => _strings.plus_wallet_cat_food,
        'groceries' => _strings.plus_wallet_cat_groceries,
        'transport' => _strings.plus_wallet_cat_transport,
        'rent' => _strings.plus_wallet_cat_rent,
        'bills' => _strings.plus_wallet_cat_bills,
        'mobile_internet' => _strings.plus_wallet_cat_mobile_internet,
        'shopping' => _strings.plus_wallet_cat_shopping,
        'health' => _strings.plus_wallet_cat_health,
        'education' => _strings.plus_wallet_cat_education,
        'entertainment' => _strings.plus_wallet_cat_entertainment,
        'family_gifts' => _strings.plus_wallet_cat_family_gifts,
        'other' => _strings.plus_wallet_cat_other,
        'salary' => _strings.plus_wallet_cat_salary,
        'freelance' => _strings.plus_wallet_cat_freelance,
        'gift_in' => _strings.plus_wallet_cat_gift_in,
        'other_in' => _strings.plus_wallet_cat_other_in,
        _ => id,
      };

  // ---- budget + alerts ----------------------------------------------------

  /// The one overall monthly budget in whole NPR; 0 = unset.
  int get monthlyBudget => _settings.monthlyBudget;

  /// Budget alerts are opt-in and default OFF.
  bool get budgetAlertsEnabled => _settings.budgetAlertsEnabled;

  /// Sets the monthly budget: 0 (unset) or 1–[maxWalletAmount].
  /// Throws [ArgumentError] outside those bounds.
  Future<void> setMonthlyBudget(int amount) async {
    if (amount != 0 &&
        (amount < minWalletAmount || amount > maxWalletAmount)) {
      throw ArgumentError.value(amount, 'amount', 'budget out of bounds');
    }
    _settings = _settings.copyWith(
      monthlyBudget: amount,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await LocalStore.writeWalletSettings(_settings);
  }

  /// Opt-in switch for the 80%/100% budget notifications. Permission is
  /// requested lazily here — only when the user enables alerts, never at
  /// startup (CONTRIBUTING trap).
  Future<void> setBudgetAlertsEnabled(bool enabled) async {
    if (enabled && !_settings.budgetAlertsEnabled) {
      await _permissionRequester();
    }
    if (_settings.budgetAlertsEnabled == enabled) return;
    _settings = _settings.copyWith(
      budgetAlertsEnabled: enabled,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await LocalStore.writeWalletSettings(_settings);
  }

  /// Recomputes the viewed month's spend against the budget and posts the
  /// 80%/100% notifications whose dedup keys are still unset — once each
  /// per month. Called after every transaction write and at startup.
  /// [monthKey] defaults to the current month; exposed for tests.
  Future<void> checkBudgetAlerts({String? monthKey}) async {
    try {
      final settings = _settings;
      final budget = settings.monthlyBudget;
      if (!settings.budgetAlertsEnabled || budget <= 0) return;
      final month = monthKey ?? monthKeyOf(fuelDayKey(AppClock.today()));
      final spent = spentForMonth(month);
      // The two thresholds are mutually exclusive per check: >=100% fires
      // the 100 alert, 80–99% fires the 80 alert (spec §3).
      final percent = spent >= budget ? 100 : (spent * 100 >= budget * 80 ? 80 : 0);
      if (percent == 0) return;
      final key = walletAlertKey(month, percent);
      if (settings.alertedKeys.contains(key)) return;
      final title = percent == 100
          ? _strings.plus_wallet_notif_100_title
          : _strings.plus_wallet_notif_80_title;
      final body = percent == 100
          ? _strings.plus_wallet_notif_100_body(formatNpr(budget))
          : _strings.plus_wallet_notif_80_body(
              formatNpr(spent),
              formatNpr(budget),
            );
      if (!await _alertSink(title, body)) return; // retry next check
      _settings = settings.copyWith(
        alertedKeys: {...settings.alertedKeys, key},
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      notifyListeners();
      await LocalStore.writeWalletSettings(_settings);
    } catch (e) {
      debugPrint('Wallet budget alert check failed: $e');
    }
  }

  // ---- category prefs -------------------------------------------------------

  /// Renames a preset category. The override wins over the localized
  /// preset label; an empty label resets to the preset. Throws
  /// [ArgumentError] for unknown ids or labels that are too long.
  Future<void> renameCategory(String id, String label) async {
    if (walletPresetById(id) == null) {
      throw ArgumentError.value(id, 'id', 'unknown wallet category');
    }
    final trimmed = label.trim();
    if (trimmed.length > maxWalletCategoryLabelLength) {
      throw ArgumentError.value(label, 'label', 'too long');
    }
    final current = _prefs[id];
    final updated = WalletCategoryPref(
      id: id,
      labelOverride: trimmed.isEmpty ? null : trimmed,
      hidden: current?.hidden ?? false,
      order: current?.order,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _prefs[id] = updated;
    notifyListeners();
    await LocalStore.writeWalletCategoryPref(updated);
  }

  /// Hides or reshows a preset category. Hidden categories leave the
  /// pickers but stay resolvable for old transactions.
  Future<void> setCategoryHidden(String id, bool hidden) async {
    if (walletPresetById(id) == null) {
      throw ArgumentError.value(id, 'id', 'unknown wallet category');
    }
    final current = _prefs[id];
    final updated = WalletCategoryPref(
      id: id,
      labelOverride: current?.labelOverride,
      hidden: hidden,
      order: current?.order,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _prefs[id] = updated;
    notifyListeners();
    await LocalStore.writeWalletCategoryPref(updated);
  }

  /// Sets a preset category's explicit sort [order] (lower = earlier).
  /// Categories without an explicit order keep their preset position.
  Future<void> reorderCategory(String id, int order) async {
    if (walletPresetById(id) == null) {
      throw ArgumentError.value(id, 'id', 'unknown wallet category');
    }
    if (order < 0) {
      throw ArgumentError.value(order, 'order', 'negative');
    }
    final current = _prefs[id];
    final updated = WalletCategoryPref(
      id: id,
      labelOverride: current?.labelOverride,
      hidden: current?.hidden ?? false,
      order: order,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _prefs[id] = updated;
    notifyListeners();
    await LocalStore.writeWalletCategoryPref(updated);
  }

  // ---- transactions ---------------------------------------------------------

  /// Logs a transaction on [localDate] ('YYYY-MM-DD', today by default
  /// at the UI layer — here it is required context supplied by the
  /// caller; pass null only via [addTransaction]'s own default).
  ///
  /// Bounds: amount 1–[maxWalletAmount], note trimmed ≤
  /// [maxWalletNoteLength], [localDate] a real day key not after today,
  /// and [categoryId] must be a preset matching [kind]'s side. Throws
  /// [ArgumentError] on invalid input; returns the saved transaction.
  Future<WalletTransaction> addTransaction({
    required WalletKind kind,
    required int amount,
    required String categoryId,
    String? note,
    String? localDate,
  }) async {
    final day = _requireLoggableDay(localDate);
    final category = _requireCategory(categoryId, kind);
    final txn = WalletTransaction(
      id: _ids.v4(),
      kind: kind,
      amount: _requireAmount(amount),
      categoryId: category.id,
      note: _requireNote(note),
      localDate: day,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _txns.add(txn);
    _txns.sort(_txnOrder);
    notifyListeners();
    await LocalStore.writeWalletTransaction(txn);
    await checkBudgetAlerts();
    return txn;
  }

  /// Replaces an existing transaction in place (same id; bumps
  /// `updatedAt`). Re-validates every bound — including the no-future
  /// rule — so hand-built rows cannot smuggle bad data in.
  Future<void> updateTransaction(WalletTransaction txn) async {
    _requireLoggableDay(txn.localDate);
    _requireCategory(txn.categoryId, txn.kind);
    _requireAmount(txn.amount);
    final note = _requireNote(txn.note);
    final index = _txns.indexWhere((t) => t.id == txn.id);
    final updated = WalletTransaction(
      id: txn.id,
      kind: txn.kind,
      amount: txn.amount,
      categoryId: txn.categoryId,
      note: note,
      localDate: txn.localDate,
      createdAt: txn.createdAt,
      updatedAt: DateTime.now(),
    );
    if (index < 0) {
      _txns.add(updated);
    } else {
      _txns[index] = updated;
    }
    _txns.sort(_txnOrder);
    notifyListeners();
    await LocalStore.writeWalletTransaction(updated);
    await checkBudgetAlerts();
  }

  Future<void> deleteTransaction(String id) async {
    final before = _txns.length;
    _txns.removeWhere((t) => t.id == id);
    if (_txns.length == before) return;
    notifyListeners();
    await LocalStore.removeWalletTransaction(id);
    await checkBudgetAlerts();
  }

  // ---- month aggregates -----------------------------------------------------

  /// 'YYYY-MM-DD' → 'YYYY-MM'. Month keys are string prefixes of the
  /// stored localDate — chronological order is lexical order.
  static String monthKeyOf(String localDate) => localDate.substring(0, 7);

  /// Whole-NPR amount with Indian digit grouping: last three digits,
  /// then pairs — 1,25,000. Handles a leading '-' for over-budget UI.
  static String formatNpr(int amount) {
    if (amount == 0) return '0';
    final digits = amount.abs().toString();
    final last3 =
        digits.length <= 3 ? digits : digits.substring(digits.length - 3);
    var rest =
        digits.length <= 3 ? '' : digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    final body = groups.isEmpty ? last3 : '${groups.join(',')},$last3';
    return amount < 0 ? '-$body' : body;
  }

  /// Expense total of [monthKey] ('YYYY-MM').
  int spentForMonth(String monthKey) => _sumForMonth(monthKey, income: false);

  /// Income total of [monthKey] ('YYYY-MM').
  int incomeForMonth(String monthKey) => _sumForMonth(monthKey, income: true);

  /// `monthlyBudget − spent` for [monthKey]; null while the budget is
  /// unset (0). Income does NOT inflate the budget. May be negative —
  /// over-budget is shown honestly, never clamped.
  int? leftForMonth(String monthKey) {
    if (_settings.monthlyBudget == 0) return null;
    return _settings.monthlyBudget - spentForMonth(monthKey);
  }

  /// Expense total of the month before [monthKey] — for month-vs-month.
  int spentForPreviousMonth(String monthKey) {
    final parts = monthKey.split('-');
    var year = int.parse(parts[0]);
    var month = int.parse(parts[1]);
    month--;
    if (month == 0) {
      month = 12;
      year--;
    }
    final prev = '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    return spentForMonth(prev);
  }

  /// [monthKey]'s transactions grouped by day, days descending; inside a
  /// day ordered by createdAt then id.
  List<WalletDayGroup> transactionsForMonth(String monthKey) {
    final byDay = <String, List<WalletTransaction>>{};
    for (final txn in _txns) {
      if (monthKeyOf(txn.localDate) != monthKey) continue;
      byDay.putIfAbsent(txn.localDate, () => []).add(txn);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        WalletDayGroup(
          dayKey: day,
          transactions: List.unmodifiable(
            (byDay[day]!..sort(_txnOrder)).toList(),
          ),
        ),
    ];
  }

  /// Per-category totals of [monthKey], expenses only by default —
  /// pass `income: true` for the income side. Hidden categories still
  /// count: totals follow the transactions, not the picker prefs.
  /// Sorted by total desc, then categoryId.
  List<WalletCategoryTotal> categoryTotalsForMonth(
    String monthKey, {
    bool income = false,
  }) {
    final totals = <String, ({int total, int count})>{};
    for (final txn in _txns) {
      if (monthKeyOf(txn.localDate) != monthKey) continue;
      if ((txn.kind == WalletKind.income) != income) continue;
      final entry = totals[txn.categoryId] ?? (total: 0, count: 0);
      totals[txn.categoryId] =
          (total: entry.total + txn.amount, count: entry.count + 1);
    }
    final out = [
      for (final MapEntry(:key, :value) in totals.entries)
        WalletCategoryTotal(
          categoryId: key,
          total: value.total,
          count: value.count,
        ),
    ]..sort((a, b) {
        final byTotal = b.total.compareTo(a.total);
        return byTotal != 0 ? byTotal : a.categoryId.compareTo(b.categoryId);
      });
    return List.unmodifiable(out);
  }

  // ---- sync -----------------------------------------------------------------

  /// Reloads all three stores (e.g. after a folder-sync pull).
  void reload() {
    _txns = LocalStore.readWalletTransactions()..sort(_txnOrder);
    _prefs = {
      for (final pref in LocalStore.readWalletCategoryPrefs()) pref.id: pref,
    };
    _settings = LocalStore.readWalletSettings() ?? const WalletSettings();
    notifyListeners();
  }

  // ---- validation + ordering -------------------------------------------------

  int _requireAmount(int amount) {
    if (amount < minWalletAmount || amount > maxWalletAmount) {
      throw ArgumentError.value(amount, 'amount', 'out of bounds');
    }
    return amount;
  }

  String? _requireNote(String? note) {
    final trimmed = note?.trim();
    if (trimmed != null && trimmed.length > maxWalletNoteLength) {
      throw ArgumentError.value(note, 'note', 'too long');
    }
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// 'YYYY-MM-DD' must be a real day key not after today — same
  /// no-future-logging rule as nutrition.
  String _requireLoggableDay(String? localDate) {
    final day = localDate ?? fuelDayKey(AppClock.today());
    try {
      requireFuelDayKey(day);
    } on FormatException {
      throw ArgumentError.value(localDate, 'localDate', 'bad day key');
    }
    if (day.compareTo(fuelDayKey(AppClock.today())) > 0) {
      throw ArgumentError.value(localDate, 'localDate', 'future day');
    }
    return day;
  }

  WalletCategoryPreset _requireCategory(String categoryId, WalletKind kind) {
    final preset = walletPresetById(categoryId);
    if (preset == null) {
      throw ArgumentError.value(categoryId, 'categoryId', 'unknown category');
    }
    if (preset.isIncome != (kind == WalletKind.income)) {
      throw ArgumentError.value(
        categoryId,
        'categoryId',
        'category does not match transaction kind',
      );
    }
    return preset;
  }

  int _sumForMonth(String monthKey, {required bool income}) {
    var sum = 0;
    for (final txn in _txns) {
      if (monthKeyOf(txn.localDate) != monthKey) continue;
      if ((txn.kind == WalletKind.income) != income) continue;
      sum += txn.amount;
    }
    return sum;
  }

  // 'YYYY-MM-DD' keys sort chronologically as plain strings.
  static int _txnOrder(WalletTransaction a, WalletTransaction b) {
    final byDay = a.localDate.compareTo(b.localDate);
    if (byDay != 0) return byDay;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }

  // ---- locale -----------------------------------------------------------------

  static Future<bool> _defaultPermissionRequest() async {
    try {
      return await NotificationService().requestNotifications();
    } catch (_) {
      return false;
    }
  }

  static Future<AppLocalizations> _loadStrings() async {
    final tag = LocalStore.setting('locale', '').trim();
    final locale = pickLocale(
      tag.isEmpty
          ? PlatformDispatcher.instance.locales
          : [
              for (final part in tag.split(RegExp('[_-]')))
                if (part.isNotEmpty) Locale(part),
            ],
    );
    try {
      return await AppLocalizations.delegate.load(locale);
    } catch (_) {
      return AppLocalizationsEn();
    }
  }
}
