import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/wallet/data/wallet_settings.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';
import 'package:streak/features/wallet/widgets/wallet_kit.dart';

/// Opens the monthly-budget sheet (phase-3 spec §2): an integer-NPR keypad
/// for the single overall budget (0/empty clears it — the controller treats
/// 0 as unset) plus the opt-in budget-alerts switch.
///
/// Returns `true` when the budget was saved.
Future<bool?> showWalletBudgetSheet(BuildContext context) {
  return showFuelSheet<bool>(
    context,
    const _WalletBudgetSheet(),
  );
}

class _WalletBudgetSheet extends StatefulWidget {
  const _WalletBudgetSheet();

  @override
  State<_WalletBudgetSheet> createState() => _WalletBudgetSheetState();
}

class _WalletBudgetSheetState extends State<_WalletBudgetSheet> {
  late int _amount;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amount = context.read<WalletController>().monthlyBudget;
  }

  Future<void> _save() async {
    if (_saving) return;
    final wallet = context.read<WalletController>();
    // 0 clears the budget (unset); anything else must be within bounds.
    if (_amount != 0 &&
        (_amount < minWalletAmount || _amount > maxWalletBudget)) {
      return;
    }
    setState(() => _saving = true);
    try {
      await wallet.setMonthlyBudget(_amount);
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final wallet = context.watch<WalletController>();
    final tokens = context.tokens;
    final scheme = context.colors;

    return FuelSheetScaffold(
      title: l10n.plus_wallet_budget,
      icon: LucideIcons.target,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        Center(
          child: WalletAmountReadout(
            amount: _amount,
            suffix: _amount == 0 ? l10n.plus_wallet_no_budget_title : null,
          ),
        ),
        const SizedBox(height: 8),
        WalletKeypad(
          value: _amount,
          maxValue: maxWalletBudget,
          onChanged: (v) => setState(() => _amount = v),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(
            // Honest hint: 0 = no budget (clears the current one).
            _amount == 0
                ? l10n.plus_wallet_no_budget_sub
                : '${l10n.plus_wallet_budget}: '
                    '${WalletController.formatNpr(_amount)}',
            style: sheetBodyStyle(context, size: 12, color: tokens.muted),
          ),
        ),
        const SizedBox(height: 16),

        // ---- Budget alerts (opt-in; permission requested on enable) ------
        FuelCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.plus_wallet_alerts,
                      style: sheetOptionStyle(context),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.plus_wallet_alerts_sub,
                      style: sheetBodyStyle(
                        context,
                        size: 12,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: wallet.budgetAlertsEnabled,
                activeThumbColor: scheme.primary,
                onChanged: (enabled) =>
                    wallet.setBudgetAlertsEnabled(enabled),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
