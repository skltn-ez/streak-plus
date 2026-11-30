import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_shapes.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/statistics/widgets/express_stat_kit.dart';
import 'package:streak/features/statistics/widgets/stat_kit.dart';
import 'package:streak/features/wallet/pages/wallet_page.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

/// plus: Insights → Wallet section (phase-3 spec §5).
///
/// One style-aware section appended to every StatisticsPage variant
/// (classic card, express group, minimal section). It always shows the
/// CURRENT calendar month — derived from today's stored localDate via
/// [WalletController.monthKeyOf], never from a UTC timestamp:
///
/// - spending by category, expenses sorted desc with amount + % of total;
/// - month-vs-month: this month's spend vs the previous month's, signed
///   percent via `plus_wallet_vs_last_month` ('—' when there is no prior
///   month to compare — never a divide-by-zero);
/// - income listed separately under `plus_wallet_income_group`;
/// - honest empty state (`plus_wallet_no_spending`) when the month has
///   no transactions; tapping anywhere opens the Wallet page.
class WalletInsightsSection extends StatelessWidget {
  const WalletInsightsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final wallet = context.watch<WalletController>();
    final l10n = context.l10n;

    final monthKey =
        WalletController.monthKeyOf(fuelDayKey(AppClock.today()));
    final monthLabel = DateFormat.yMMMM(
      Localizations.localeOf(context).toString(),
    ).format(AppClock.today());
    final spent = wallet.spentForMonth(monthKey);
    final prev = wallet.spentForPreviousMonth(monthKey);
    final vsLast = prev == 0
        ? '—'
        : l10n.plus_wallet_vs_last_month(
            ((spent - prev) * 100 / prev).round(),
          );
    final categories = wallet.categoryTotalsForMonth(monthKey);
    final incomeCategories =
        wallet.categoryTotalsForMonth(monthKey, income: true);
    final incomeTotal = wallet.incomeForMonth(monthKey);
    final hasAny = wallet.transactionsForMonth(monthKey).isNotEmpty;

    void openWallet() => AppNavigator.push(const WalletPage());

    if (settings.isExpressStyle) {
      return _express(
        context,
        l10n,
        monthLabel: monthLabel,
        spent: spent,
        vsLast: vsLast,
        categories: categories,
        incomeCategories: incomeCategories,
        incomeTotal: incomeTotal,
        hasAny: hasAny,
        openWallet: openWallet,
      );
    }
    if (settings.isMinimalStyle) {
      return _minimal(
        context,
        l10n,
        monthLabel: monthLabel,
        spent: spent,
        vsLast: vsLast,
        categories: categories,
        incomeCategories: incomeCategories,
        incomeTotal: incomeTotal,
        hasAny: hasAny,
        openWallet: openWallet,
      );
    }
    return _classic(
      context,
      l10n,
      monthLabel: monthLabel,
      spent: spent,
      vsLast: vsLast,
      categories: categories,
      incomeCategories: incomeCategories,
      incomeTotal: incomeTotal,
      hasAny: hasAny,
      openWallet: openWallet,
    );
  }

  int _pct(int total, int spent) =>
      spent <= 0 ? 0 : (total * 100 / spent).round();

  // ---- classic -------------------------------------------------------------

  Widget _classic(
    BuildContext context,
    AppLocalizations l10n, {
    required String monthLabel,
    required int spent,
    required String vsLast,
    required List<WalletCategoryTotal> categories,
    required List<WalletCategoryTotal> incomeCategories,
    required int incomeTotal,
    required bool hasAny,
    required VoidCallback openWallet,
  }) {
    final muted = context.tokens.muted;
    return GestureDetector(
      onTap: openWallet,
      child: StatCard(
        title: l10n.plus_wallet,
        icon: LucideIcons.wallet,
        color: context.colors.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    monthLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: muted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${WalletController.formatNpr(spent)} · $vsLast',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: muted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!hasAny)
              _empty(context, l10n)
            else ...[
              if (categories.isEmpty)
                Text(
                  l10n.plus_wallet_no_spending,
                  style: TextStyle(color: muted, fontSize: 13),
                )
              else
                for (final total in categories)
                  _categoryRow(context, l10n, total, spent),
              if (incomeCategories.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  l10n.plus_wallet_income_group.toUpperCase(),
                  style: TextStyle(
                    color: muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                _categoryRow(
                  context,
                  l10n,
                  WalletCategoryTotal(
                    categoryId: '',
                    total: incomeTotal,
                    count: incomeCategories.fold(0, (s, t) => s + t.count),
                  ),
                  incomeTotal,
                  label: l10n.plus_wallet_income,
                  icon: LucideIcons.arrowDownLeft,
                  pctOf: incomeTotal,
                ),
                for (final total in incomeCategories)
                  _categoryRow(
                    context,
                    l10n,
                    total,
                    incomeTotal,
                    income: true,
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _categoryRow(
    BuildContext context,
    AppLocalizations l10n,
    WalletCategoryTotal total,
    int base, {
    String? label,
    IconData? icon,
    bool income = false,
    int? pctOf,
  }) {
    final wallet = context.read<WalletController>();
    final category = total.categoryId.isEmpty
        ? null
        : wallet.categoryById(total.categoryId);
    final name = label ?? category?.label ?? total.categoryId;
    final glyph = icon ?? category?.icon ?? LucideIcons.shapes;
    final pct = _pct(total.total, pctOf ?? base);
    final muted = context.tokens.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            glyph,
            size: 16,
            color: income ? context.tokens.success : context.colors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            '$pct%',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(width: 10),
          Text(
            WalletController.formatNpr(total.total),
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, AppLocalizations l10n) {
    final muted = context.tokens.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.plus_wallet_no_spending,
          style: TextStyle(color: muted, fontSize: 13),
        ),
        const SizedBox(height: 2),
        Text(
          l10n.plus_wallet_empty_sub,
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ],
    );
  }

  // ---- express -------------------------------------------------------------

  Widget _express(
    BuildContext context,
    AppLocalizations l10n, {
    required String monthLabel,
    required int spent,
    required String vsLast,
    required List<WalletCategoryTotal> categories,
    required List<WalletCategoryTotal> incomeCategories,
    required int incomeTotal,
    required bool hasAny,
    required VoidCallback openWallet,
  }) {
    final wallet = context.read<WalletController>();
    Widget row(
      IconData icon,
      String label,
      String value, {
      Color? tint,
      ExpressShape shape = ExpressShape.cookie,
    }) =>
        ExpressStatRow(
          icon: icon,
          label: label,
          value: value,
          tint: tint ?? context.colors.primary,
          shape: shape,
          onTap: openWallet,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(l10n.plus_wallet),
        ExpressGroup(
          children: [
            row(
              LucideIcons.wallet,
              monthLabel,
              '${WalletController.formatNpr(spent)} · $vsLast',
              tint: context.tokens.warning,
              shape: ExpressShape.gem,
            ),
            if (!hasAny)
              ExpressCard(
                padding: const EdgeInsets.all(18),
                child: Text(
                  l10n.plus_wallet_no_spending,
                  style: TextStyle(
                    color: context.tokens.muted,
                    fontSize: 13.5,
                  ),
                ),
              )
            else ...[
              if (categories.isEmpty)
                ExpressCard(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    l10n.plus_wallet_no_spending,
                    style: TextStyle(
                      color: context.tokens.muted,
                      fontSize: 13.5,
                    ),
                  ),
                )
              else
                for (final total in categories)
                  row(
                    wallet.categoryById(total.categoryId)?.icon ??
                        LucideIcons.shapes,
                    wallet.categoryById(total.categoryId)?.label ??
                        total.categoryId,
                    '${WalletController.formatNpr(total.total)} · '
                    '${_pct(total.total, spent)}%',
                    shape: ExpressShape.pick(total.total % 7),
                  ),
              if (incomeCategories.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 4, left: 6),
                  child: Text(
                    l10n.plus_wallet_income_group.toUpperCase(),
                    style: TextStyle(
                      color: context.tokens.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                row(
                  LucideIcons.arrowDownLeft,
                  l10n.plus_wallet_income,
                  WalletController.formatNpr(incomeTotal),
                  tint: context.tokens.success,
                  shape: ExpressShape.flower,
                ),
                for (final total in incomeCategories)
                  row(
                    wallet.categoryById(total.categoryId)?.icon ??
                        LucideIcons.shapes,
                    wallet.categoryById(total.categoryId)?.label ??
                        total.categoryId,
                    '${WalletController.formatNpr(total.total)} · '
                    '${_pct(total.total, incomeTotal)}%',
                    tint: context.tokens.success,
                    shape: ExpressShape.pick(total.total % 7),
                  ),
              ],
            ],
          ],
        ),
      ],
    );
  }

  // ---- minimal -------------------------------------------------------------

  Widget _minimal(
    BuildContext context,
    AppLocalizations l10n, {
    required String monthLabel,
    required int spent,
    required String vsLast,
    required List<WalletCategoryTotal> categories,
    required List<WalletCategoryTotal> incomeCategories,
    required int incomeTotal,
    required bool hasAny,
    required VoidCallback openWallet,
  }) {
    final wallet = context.read<WalletController>();
    final muted = context.tokens.muted;
    final rows = <Widget>[
      MinimalRow(
        label: monthLabel,
        value: WalletController.formatNpr(spent),
        caption: vsLast,
        leading: Icon(LucideIcons.wallet, size: 18, color: muted),
      ),
    ];
    if (!hasAny) {
      rows.add(
        MinimalRow(
          label: l10n.plus_wallet_no_spending,
          caption: l10n.plus_wallet_empty_sub,
          last: true,
        ),
      );
    } else {
      if (categories.isEmpty) {
        rows.add(
          MinimalRow(
            label: l10n.plus_wallet_no_spending,
            last: incomeCategories.isEmpty,
          ),
        );
      } else {
        for (var i = 0; i < categories.length; i++) {
          final total = categories[i];
          final category = wallet.categoryById(total.categoryId);
          rows.add(
            MinimalRow(
              label: category?.label ?? total.categoryId,
              value:
                  '${WalletController.formatNpr(total.total)} · '
                  '${_pct(total.total, spent)}%',
              leading: Icon(
                category?.icon ?? LucideIcons.shapes,
                size: 18,
                color: muted,
              ),
              last: i == categories.length - 1 &&
                  incomeCategories.isEmpty,
            ),
          );
        }
      }
      if (incomeCategories.isNotEmpty) {
        rows.add(
          MinimalRow(
            label: l10n.plus_wallet_income_group,
            value: WalletController.formatNpr(incomeTotal),
            leading: Icon(
              LucideIcons.arrowDownLeft,
              size: 18,
              color: context.tokens.success,
            ),
          ),
        );
        for (var i = 0; i < incomeCategories.length; i++) {
          final total = incomeCategories[i];
          final category = wallet.categoryById(total.categoryId);
          rows.add(
            MinimalRow(
              label: category?.label ?? total.categoryId,
              value:
                  '${WalletController.formatNpr(total.total)} · '
                  '${_pct(total.total, incomeTotal)}%',
              leading: Icon(
                category?.icon ?? LucideIcons.shapes,
                size: 18,
                color: context.tokens.success,
              ),
              last: i == incomeCategories.length - 1,
            ),
          );
        }
      }
    }
    return GestureDetector(
      onTap: openWallet,
      child: MinimalSection(
        title: l10n.plus_wallet,
        subtitle: l10n.plus_wallet_spending_by_category,
        child: MinimalList(children: rows),
      ),
    );
  }
}
