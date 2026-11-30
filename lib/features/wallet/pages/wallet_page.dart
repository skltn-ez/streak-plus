import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_empty_state.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
// plus: phase 4 coach — ✨ sheet button in the tab header.
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/pages/budget_sheet.dart';
import 'package:streak/features/wallet/pages/category_prefs_sheet.dart';
import 'package:streak/features/wallet/pages/transaction_sheet.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';
import 'package:streak/features/wallet/widgets/wallet_kit.dart';

/// Wallet tab (Streak+ phase 3, docs/plus/phase-3.md §2): a single page —
/// no segment control in v1 — showing the viewed month's "Left this
/// month" card, spent/income totals, transactions grouped by day and a
/// compact top-categories summary.
///
/// Month navigation walks 'YYYY-MM' keys backwards only (next is disabled
/// on the current month), matching the bounded-walk rule used by the
/// Nutrition page's day navigation.
class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  late String _monthKey;

  @override
  void initState() {
    super.initState();
    _monthKey = walletCurrentMonthKey();
  }

  String get _currentMonthKey => walletCurrentMonthKey();
  bool get _isCurrentMonth => _monthKey == _currentMonthKey;

  void _shiftMonth(int delta) {
    setState(() => _monthKey = walletShiftMonthKey(_monthKey, delta));
  }

  void _goCurrentMonth() => setState(() => _monthKey = _currentMonthKey);

  Future<void> _openAddSheet() async {
    final saved = await openWalletTransactionSheet(context);
    if (saved == true && mounted) {
      AppSnackbar.success(context, context.l10n.plus_wallet_saved);
    }
  }

  Future<void> _openBudgetSheet() async {
    final saved = await showWalletBudgetSheet(context);
    if (saved == true && mounted) {
      AppSnackbar.success(context, context.l10n.plus_wallet_budget_saved);
    }
  }

  Future<void> _openEditSheet(WalletTransaction txn) async {
    final saved = await openWalletTransactionSheet(context, editing: txn);
    if (saved == true && mounted) {
      AppSnackbar.success(context, context.l10n.plus_wallet_saved);
    }
  }

  Future<void> _deleteTxn(WalletTransaction txn) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.plus_wallet,
      message: l10n.plus_wallet_delete_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !mounted) return;
    await context.read<WalletController>().deleteTransaction(txn.id);
    if (mounted) {
      AppSnackbar.success(context, l10n.plus_wallet_deleted);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final minimal = settings.isMinimalStyle;
    final express = settings.isExpressStyle;

    final body = _WalletBody(
      monthKey: _monthKey,
      isCurrentMonth: _isCurrentMonth,
      onShiftMonth: _shiftMonth,
      onGoCurrentMonth: _goCurrentMonth,
      onOpenAdd: _openAddSheet,
      onOpenBudget: _openBudgetSheet,
      onOpenEdit: _openEditSheet,
      onDelete: _deleteTxn,
    );

    if (express) {
      return Scaffold(
        // plus: phase 4 coach — ✨ sheet button.
        appBar: expressBar(
          actions: const [CoachSheetButton(screen: 'wallet')],
        ),
        floatingActionButton: WalletAddFab(onPressed: _openAddSheet),
        body: SafeArea(top: false, child: body),
      );
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: minimal ? 52 : null,
        title: minimal ? null : Text(l10n.plus_wallet),
        // plus: phase 4 coach — ✨ sheet button.
        actions: const [CoachSheetButton(screen: 'wallet')],
        leading: minimal && Navigator.of(context).canPop()
            ? IconButton(
                icon: const Icon(LucideIcons.arrowLeft),
                onPressed: () => AppNavigator.pop(),
              )
            : null,
      ),
      floatingActionButton: WalletAddFab(onPressed: _openAddSheet),
      body: SafeArea(top: false, child: body),
    );
  }
}

// ---------------------------------------------------------------------------
// Scrollable month content
// ---------------------------------------------------------------------------

class _WalletBody extends StatelessWidget {
  const _WalletBody({
    required this.monthKey,
    required this.isCurrentMonth,
    required this.onShiftMonth,
    required this.onGoCurrentMonth,
    required this.onOpenAdd,
    required this.onOpenBudget,
    required this.onOpenEdit,
    required this.onDelete,
  });

  final String monthKey;
  final bool isCurrentMonth;
  final ValueChanged<int> onShiftMonth;
  final VoidCallback onGoCurrentMonth;
  final VoidCallback onOpenAdd;
  final VoidCallback onOpenBudget;
  final ValueChanged<WalletTransaction> onOpenEdit;
  final ValueChanged<WalletTransaction> onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final wallet = context.watch<WalletController>();

    final spent = wallet.spentForMonth(monthKey);
    final income = wallet.incomeForMonth(monthKey);
    final left = wallet.leftForMonth(monthKey);
    final budget = wallet.monthlyBudget;
    final groups = wallet.transactionsForMonth(monthKey);
    final entryCount =
        groups.fold<int>(0, (sum, g) => sum + g.transactions.length);
    final expenseTotals = wallet.categoryTotalsForMonth(monthKey);
    final hasAnyTransactions = wallet.transactions.isNotEmpty;

    return ScrollTopFade(
      child: ListView(
        // Extra bottom clearance keeps the last day group above the FAB.
        padding: context.pagePadding(20, 10, 20, 120),
        children: [
          // ---- Month header ------------------------------------------
          Row(
            children: [
              IconButton(
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: () => onShiftMonth(-1),
              ),
              Expanded(
                child: Text(
                  walletMonthLabel(monthKey, locale),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sheetHeadingStyle(context, size: 17),
                ),
              ),
              IconButton(
                tooltip: l10n.next,
                icon: const Icon(LucideIcons.chevronRight),
                // Bounded: months after the current one have no data yet.
                onPressed: isCurrentMonth ? null : () => onShiftMonth(1),
              ),
              IconButton(
                tooltip: l10n.plus_wallet_manage_categories,
                icon: const Icon(LucideIcons.tags),
                onPressed: () => showWalletCategoryPrefs(context),
              ),
            ],
          ),
          if (!isCurrentMonth)
            Center(
              child: TextButton.icon(
                onPressed: onGoCurrentMonth,
                icon: const Icon(LucideIcons.calendarDays, size: 16),
                label: Text(l10n.period_this_month),
              ),
            ),
          const SizedBox(height: 6),

          // ---- Left this month ----------------------------------------
          _LeftCard(
            left: left,
            spent: spent,
            budget: budget,
            onSetBudget: onOpenBudget,
          ),
          const SizedBox(height: 14),

          // ---- Spent / income ------------------------------------------
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: l10n.plus_wallet_spent,
                  amount: WalletController.formatNpr(spent),
                  icon: LucideIcons.arrowDownLeft,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatCard(
                  label: l10n.plus_wallet_income,
                  amount: WalletController.formatNpr(income),
                  icon: LucideIcons.arrowUpRight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ---- Spending by category ------------------------------------
          SectionLabel(l10n.plus_wallet_spending_by_category),
          FuelCard(
            padding: EdgeInsets.zero,
            child: expenseTotals.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Text(
                      l10n.plus_wallet_no_spending,
                      style: sheetBodyStyle(
                        context,
                        color: context.tokens.muted,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final total in expenseTotals.take(5)) ...[
                        _CategoryTotalRow(
                          total: total,
                          spent: spent,
                          controller: wallet,
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            l10n.plus_wallet_entries(entryCount),
                            style: sheetBodyStyle(
                              context,
                              size: 12,
                              color: context.tokens.muted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),

          // ---- Transactions by day --------------------------------------
          if (groups.isEmpty)
            hasAnyTransactions
                // Lighter variant for a month with no rows: the page-level
                // empty state (with CTA) only shows when nothing exists yet.
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        l10n.plus_wallet_no_spending,
                        style: sheetBodyStyle(
                          context,
                          color: context.tokens.muted,
                        ),
                      ),
                    ),
                  )
                : AppEmptyState(
                    icon: LucideIcons.wallet,
                    title: l10n.plus_wallet_empty_title,
                    message: l10n.plus_wallet_empty_sub,
                    compact: true,
                    action: FuelButton(
                      label: l10n.plus_wallet_add_title,
                      icon: LucideIcons.plus,
                      expand: false,
                      onPressed: onOpenAdd,
                    ),
                  )
          else
            for (final group in groups) ...[
              SectionLabel(fuelDayTextWithWeekday(group.dayKey, locale)),
              FuelCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final txn in group.transactions)
                      WalletTxnTile(
                        transaction: txn,
                        onEdit: () => onOpenEdit(txn),
                        onDelete: () => onDelete(txn),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "Left this month" card
// ---------------------------------------------------------------------------

class _LeftCard extends StatelessWidget {
  const _LeftCard({
    required this.left,
    required this.spent,
    required this.budget,
    required this.onSetBudget,
  });

  /// `budget − spent`; null while no budget is set. May be negative —
  /// over-budget is shown honestly, never clamped.
  final int? left;
  final int spent;
  final int budget;
  final VoidCallback onSetBudget;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;

    if (left == null) {
      return FuelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.wallet, size: 20, color: tokens.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.plus_wallet_no_budget_title,
                        style: sheetOptionStyle(context),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.plus_wallet_no_budget_sub,
                        style: sheetBodyStyle(
                          context,
                          size: 12.5,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FuelButton(
              label: l10n.plus_wallet_set_budget,
              icon: LucideIcons.target,
              tonal: true,
              onPressed: onSetBudget,
            ),
          ],
        ),
      );
    }

    final value = left!;
    final over = value < 0;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      WalletController.formatNpr(value),
                      style: sheetFigureStyle(
                        context,
                        size: 30,
                        color: over ? tokens.danger : null,
                      ),
                    ),
                    Text(
                      l10n.plus_wallet_left_this_month,
                      style: sheetLabelStyle(context),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.plus_wallet_budget,
                icon: Icon(LucideIcons.target, size: 18, color: tokens.muted),
                visualDensity: VisualDensity.compact,
                onPressed: onSetBudget,
              ),
            ],
          ),
          if (over) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(LucideIcons.triangleAlert, size: 14, color: tokens.danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.plus_wallet_over_budget(
                      WalletController.formatNpr(-value),
                    ),
                    style: sheetBodyStyle(
                      context,
                      size: 12.5,
                      color: tokens.danger,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          WalletBudgetBar(spent: spent, budget: budget),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Spent / income stat card
// ---------------------------------------------------------------------------

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.amount,
    required this.icon,
  });

  final String label;
  final String amount;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: context.tokens.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sheetLabelStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            amount,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sheetFigureStyle(context, size: 22),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// One top-category row in the month summary
// ---------------------------------------------------------------------------

class _CategoryTotalRow extends StatelessWidget {
  const _CategoryTotalRow({
    required this.total,
    required this.spent,
    required this.controller,
  });

  final WalletCategoryTotal total;
  final int spent;
  final WalletController controller;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final category = walletCategoryOrFallback(controller, total.categoryId);
    final percent = spent <= 0 ? 0 : (total.total * 100 / spent).round();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: WalletCategoryLabel(category: category),
          ),
          Text(
            WalletController.formatNpr(total.total),
            style: sheetOptionStyle(context),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 44,
            child: Text(
              '$percent%',
              textAlign: TextAlign.end,
              style: sheetBodyStyle(context, size: 12, color: tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}
