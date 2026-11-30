import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

/// Shared building blocks for the Streak+ Wallet pages (phase 3,
/// docs/plus/phase-3.md §2).
///
/// Every widget branches on the active app style through the upstream kits
/// (sheet_* type styles, MinimalPress, Express widgets) — no new colour or
/// size constants outside the theme tokens.

// ---------------------------------------------------------------------------
// Month helpers
// ---------------------------------------------------------------------------

/// 'YYYY-MM' of the current calendar month (via [AppClock] so tests and the
/// day-cutoff setting behave like the rest of the app).
String walletCurrentMonthKey() =>
    WalletController.monthKeyOf(fuelDayKey(AppClock.today()));

/// 'YYYY-MM' shifted by [delta] months (negative = earlier). The UI only
/// walks backwards from the current month, so no upper bound is needed.
String walletShiftMonthKey(String monthKey, int delta) {
  final parts = monthKey.split('-');
  final total =
      int.parse(parts[0]) * 12 + (int.parse(parts[1]) - 1) + delta;
  final year = total ~/ 12;
  final month = total % 12 + 1;
  return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
}

/// 'YYYY-MM' → localized month label, e.g. 'October 2025'.
String walletMonthLabel(String monthKey, String locale) {
  try {
    final parts = monthKey.split('-');
    return DateFormat.yMMMM(locale).format(
      DateTime(int.parse(parts[0]), int.parse(parts[1])),
    );
  } catch (_) {
    return monthKey;
  }
}

// ---------------------------------------------------------------------------
// Integer amount keypad (whole NPR, no decimals — phase-3 model)
// ---------------------------------------------------------------------------

/// Inline keypad for whole-rupee amounts: digits 0–9, backspace and clear,
/// capped at [maxDigits] digits. [value] is the current amount (0 = empty);
/// [onChanged] receives the new amount after every key press.
class WalletKeypad extends StatelessWidget {
  const WalletKeypad({
    super.key,
    required this.value,
    required this.onChanged,
    this.maxDigits = 8,
    this.maxValue,
    this.enabled = true,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int maxDigits;

  /// Upper bound for typed amounts; defaults to [maxWalletAmount].
  final int? maxValue;
  final bool enabled;

  void _type(String digit) {
    if (!enabled) return;
    final next = '$value$digit'.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    // Leading-zero normalisation above only fires when a non-zero digit
    // follows; '0' alone stays '0' → parsed as 0 (empty).
    final parsed = int.tryParse(next) ?? 0;
    if (next.length > maxDigits) return;
    final limit = maxValue ?? maxWalletAmount;
    if (parsed > limit) return;
    onChanged(parsed);
  }

  void _backspace() {
    if (!enabled || value == 0) {
      if (enabled) onChanged(0);
      return;
    }
    final digits = value.toString();
    onChanged(
      digits.length <= 1 ? 0 : int.parse(digits.substring(0, digits.length - 1)),
    );
  }

  void _clear() {
    if (enabled) onChanged(0);
  }

  Widget _key(
    BuildContext context,
    Widget child, {
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: context.colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          child: Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: enabled ? onTap : null,
              onLongPress: enabled ? onLongPress : null,
              child: SizedBox(height: 46, child: Center(child: child)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _digit(BuildContext context, String d) => _key(
        context,
        Text(
          d,
          style: sheetFigureStyle(
            context,
            size: 20,
            color: context.colors.onSurface,
          ),
        ),
        onTap: () => _type(d),
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(children: [for (final d in row) _digit(context, d)]),
        Row(
          children: [
            _key(
              context,
              Icon(
                LucideIcons.eraser,
                size: 18,
                color: context.tokens.muted,
              ),
              onTap: _clear,
            ),
            _digit(context, '0'),
            _key(
              context,
              Icon(
                LucideIcons.delete,
                size: 18,
                color: context.tokens.muted,
              ),
              onTap: _backspace,
              // Long-press clears, matching the upstream number keypad.
              onLongPress: _clear,
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Live amount readout used above the keypad
// ---------------------------------------------------------------------------

/// Big formatted amount line: `WalletController.formatNpr` (Indian grouping)
/// with an optional muted suffix (e.g. "/ 25,000").
class WalletAmountReadout extends StatelessWidget {
  const WalletAmountReadout({
    super.key,
    required this.amount,
    this.suffix,
    this.color,
  });

  final int amount;
  final String? suffix;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final shown = amount == 0 ? '0' : WalletController.formatNpr(amount);
    final suffixText = suffix;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            shown,
            style: sheetFigureStyle(
              context,
              size: 34,
              color: amount == 0
                  ? context.tokens.muted
                  : (color ?? context.colors.onSurface),
            ),
          ),
          if (suffixText != null && suffixText.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              suffixText,
              style: sheetHeadingStyle(context, color: context.tokens.muted),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Category visuals
// ---------------------------------------------------------------------------

/// Icon + label for a resolved [WalletCategory]; used on transaction rows,
/// the category picker and the month summary. [compact] tightens padding
/// for grid cells.
class WalletCategoryLabel extends StatelessWidget {
  const WalletCategoryLabel({
    super.key,
    required this.category,
    this.compact = false,
  });

  final WalletCategory category;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          category.icon,
          size: compact ? 15 : 17,
          color: context.colors.primary,
        ),
        SizedBox(width: compact ? 5 : 7),
        Flexible(
          child: Text(
            category.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sheetOptionStyle(context, size: compact ? 13 : 14),
          ),
        ),
      ],
    );
  }
}

/// Resolves [categoryId] to a [WalletCategory] for display; unknown ids fall
/// back to the raw id so corrupt rows still render something honest.
WalletCategory walletCategoryOrFallback(
  WalletController controller,
  String categoryId,
) {
  final resolved = controller.categoryById(categoryId);
  if (resolved != null) return resolved;
  final preset = walletPresetById(categoryId);
  return WalletCategory(
    id: categoryId,
    icon: preset?.icon ?? LucideIcons.wallet,
    label: categoryId,
    isIncome: preset?.isIncome ?? false,
    hidden: false,
    order: 0,
  );
}

// ---------------------------------------------------------------------------
// Budget progress bar
// ---------------------------------------------------------------------------

/// Spent/budget progress for the viewed month. The fill caps at 100% but
/// the percentage text shows the real value; over-budget uses the theme's
/// warning/danger tokens (never clamped).
class WalletBudgetBar extends StatelessWidget {
  const WalletBudgetBar({
    super.key,
    required this.spent,
    required this.budget,
  });

  final int spent;
  final int budget;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final scheme = context.colors;
    final over = spent > budget;
    final percent = budget <= 0 ? 0 : (spent * 100 / budget).round();
    final fraction = budget <= 0
        ? 0.0
        : (spent / budget).clamp(0.0, 1.0).toDouble();
    final color = over ? tokens.danger : scheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            backgroundColor: scheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.plus_wallet_budget_of(
                  WalletController.formatNpr(spent),
                  WalletController.formatNpr(budget),
                ),
                style: sheetBodyStyle(context, size: 12.5, color: tokens.muted),
              ),
            ),
            Text(
              '$percent%',
              style: sheetLabelStyle(
                context,
                size: 12,
                color: over ? tokens.danger : tokens.muted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Transaction row
// ---------------------------------------------------------------------------

/// One transaction row inside a day group: category icon+label, note,
/// signed amount (expense −, income +). Tap opens the edit sheet; the
/// trailing trash icon asks for confirmation then deletes.
class WalletTxnTile extends StatelessWidget {
  const WalletTxnTile({
    super.key,
    required this.transaction,
    required this.onEdit,
    required this.onDelete,
  });

  final WalletTransaction transaction;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final controller = context.read<WalletController>();
    final category = walletCategoryOrFallback(controller, transaction.categoryId);
    final isIncome = transaction.kind == WalletKind.income;
    final amountColor = isIncome ? tokens.success : context.colors.onSurface;
    final amountText = isIncome
        ? '+${WalletController.formatNpr(transaction.amount)}'
        : WalletController.formatNpr(-transaction.amount);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WalletCategoryLabel(category: category),
                    if (transaction.note != null &&
                        transaction.note!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        transaction.note!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sheetBodyStyle(
                          context,
                          size: 12,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                amountText,
                style: sheetOptionStyle(context, color: amountColor),
              ),
              IconButton(
                tooltip: l10n.delete,
                icon: Icon(
                  LucideIcons.trash2,
                  size: 17,
                  color: tokens.muted,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Style-matched "+" button for the Wallet tab (mirrors HomePage's FAB trio)
// ---------------------------------------------------------------------------

/// Bottom-right add button matching the active style: ExpressFab for
/// express, extended FAB for classic, a raised circle for minimal.
class WalletAddFab extends StatelessWidget {
  const WalletAddFab({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final label = context.l10n.plus_wallet_add_title;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    if (settings.isExpressStyle) {
      return Padding(
        padding: EdgeInsets.only(bottom: wide ? 0 : 74),
        child: ExpressFab(icon: LucideIcons.plus, label: label, onPressed: onPressed),
      );
    }
    if (settings.isMinimalStyle) {
      return Padding(
        padding: EdgeInsets.only(bottom: wide ? 0 : 20),
        child: Semantics(
          button: true,
          label: label,
          child: MinimalPress(
            onTap: onPressed,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: minimalRaised(context),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(
                LucideIcons.plus,
                size: 24,
                color: context.colors.onSurface,
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      // plus: lifts the FAB clear of the floating ClassicNavBar.
      padding: EdgeInsets.only(bottom: wide ? 0 : 72),
      child: FloatingActionButton.extended(
        onPressed: onPressed,
        icon: const Icon(LucideIcons.plus, size: 20),
        label: Text(context.l10n.new_label),
      ),
    );
  }
}
