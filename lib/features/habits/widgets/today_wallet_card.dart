import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/wallet/pages/wallet_page.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

/// plus: Today mini-card "Budget left" (phase-3 2x2 grid, spec §4).
///
/// Shows `monthlyBudget − this month's expenses` from [WalletController]
/// for the current calendar month ([WalletController.monthKeyOf] of
/// today's stored localDate — never UTC-derived). Income does not
/// inflate the budget; over-budget stays negative via [formatNpr].
///
/// Honest states:
/// - budget unset (`leftForMonth` → null) → '—' + the no-budget hint;
///   tap opens the Wallet page.
/// - budget set → remaining NPR + "spent of budget" note.
class TodayWalletCard extends StatelessWidget {
  const TodayWalletCard({super.key, this.compact = false});

  /// Slim single-row variant for the narrow Today header and the express
  /// hero — same numbers, no note line.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = context.colors;
    final muted = context.tokens.muted;
    final wallet = context.watch<WalletController>();
    final monthKey =
        WalletController.monthKeyOf(fuelDayKey(AppClock.today()));
    final left = wallet.leftForMonth(monthKey);

    if (compact) {
      return _compact(context, l10n, scheme, muted, left);
    }
    return _full(context, l10n, scheme, muted, wallet, monthKey, left);
  }

  Widget _compact(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    Color muted,
    int? left,
  ) {
    // plus: stacked label-over-value so nothing truncates — the label
    // wraps and the value shrinks to fit instead of ellipsizing, even
    // at 1.3x font.
    return FuelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => AppNavigator.push(const WalletPage()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(LucideIcons.wallet, size: 16, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  left == null
                      ? l10n.plus_wallet_no_budget_title
                      : l10n.plus_wallet_budget_left,
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (left != null) ...[
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                WalletController.formatNpr(left),
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _full(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    Color muted,
    WalletController wallet,
    String monthKey,
    int? left,
  ) {
    final String value;
    final String note;
    if (left == null) {
      value = '—';
      note = l10n.plus_wallet_no_budget_title;
    } else {
      value = WalletController.formatNpr(left);
      note = l10n.plus_wallet_budget_of(
        WalletController.formatNpr(wallet.spentForMonth(monthKey)),
        WalletController.formatNpr(wallet.monthlyBudget),
      );
    }

    return FuelCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      onTap: () => AppNavigator.push(const WalletPage()),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.wallet, size: 15, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.plus_wallet_budget_left,
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // plus: labels and values wrap/shrink — never ellipsized.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            style: TextStyle(color: muted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
