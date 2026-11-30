import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

/// Opens the manage-categories sheet (app-bar action on the Wallet page):
/// rename, hide/show and reorder the preset categories. Hidden categories
/// leave the pickers but stay resolvable for old transactions — the
/// controller enforces that.
///
/// Every action applies immediately through [WalletController] (prefs are
/// not a draft), so the sheet has no save button.
Future<void> showWalletCategoryPrefs(BuildContext context) {
  return showFuelSheet<void>(
    context,
    const _WalletCategoryPrefsSheet(),
  );
}

class _WalletCategoryPrefsSheet extends StatelessWidget {
  const _WalletCategoryPrefsSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Watch so renames/hides/reorders repaint live.
    final wallet = context.watch<WalletController>();
    final categories = wallet.allCategories;
    final expenses =
        categories.where((c) => !c.isIncome).toList(growable: false);
    final incomes =
        categories.where((c) => c.isIncome).toList(growable: false);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        14 + context.bottomInset,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 14),
            child: Row(
              children: [
                Icon(
                  LucideIcons.tags,
                  size: 20,
                  color: context.colors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.plus_wallet_manage_categories,
                    style: sheetTitleStyle(context, size: 18),
                  ),
                ),
              ],
            ),
          ),
          _CategoryGroup(
            label: l10n.plus_wallet_spent,
            categories: expenses,
          ),
          const SizedBox(height: 14),
          _CategoryGroup(
            label: l10n.plus_wallet_income_group,
            categories: incomes,
          ),
        ],
      ),
    );
  }
}

/// One side of the ledger (expenses or income) with its preset rows.
class _CategoryGroup extends StatelessWidget {
  const _CategoryGroup({required this.label, required this.categories});

  final String label;
  final List<WalletCategory> categories;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FuelFieldLabel(label),
        FuelCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < categories.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    color: context.colors.outlineVariant
                        .withValues(alpha: 0.5),
                  ),
                _CategoryPrefRow(
                  category: categories[i],
                  index: i,
                  count: categories.length,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One preset row: icon, label, hidden badge, rename / hide-show / reorder.
class _CategoryPrefRow extends StatelessWidget {
  const _CategoryPrefRow({
    required this.category,
    required this.index,
    required this.count,
  });

  final WalletCategory category;
  final int index;
  final int count;

  Future<void> _rename(BuildContext context) async {
    final l10n = context.l10n;
    final controller = context.read<WalletController>();
    final field = TextEditingController(text: category.label);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: dialogContext.colors.surface,
        title: Text(
          l10n.plus_wallet_cat_rename,
          style: sheetTitleStyle(dialogContext, size: 18),
        ),
        content: AppTextField(
          controller: field,
          hint: category.label,
          autofocus: true,
          onChanged: (v) {
            if (v.length > maxWalletCategoryLabelLength) {
              field.value = TextEditingValue(
                text: v.substring(0, maxWalletCategoryLabelLength),
                selection: const TextSelection.collapsed(
                  offset: maxWalletCategoryLabelLength,
                ),
              );
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(field.text.trim()),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    field.dispose();
    if (result == null || !context.mounted) return;
    try {
      await controller.renameCategory(category.id, result);
    } on ArgumentError {
      if (context.mounted) {
        AppSnackbar.error(context, l10n.plus_wallet_cat_rename);
      }
    }
  }

  /// Moves this row one slot up/down inside its own side of the ledger by
  /// rewriting the group's explicit orders to the desired permutation.
  /// Deterministic: after the first move every preset in the group has an
  /// explicit order equal to its position.
  Future<void> _move(BuildContext context, int delta) async {
    final wallet = context.read<WalletController>();
    final group = wallet.allCategories
        .where((c) => c.isIncome == category.isIncome)
        .toList();
    final target = index + delta;
    if (target < 0 || target >= group.length) return;
    final ids = [for (final c in group) c.id];
    final tmp = ids[index];
    ids[index] = ids[target];
    ids[target] = tmp;
    for (var i = 0; i < ids.length; i++) {
      await wallet.reorderCategory(ids[i], i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final labelColor =
        category.hidden ? tokens.muted : context.colors.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          Icon(category.icon, size: 18, color: context.colors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    category.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sheetOptionStyle(context, color: labelColor),
                  ),
                ),
                if (category.hidden) ...[
                  const SizedBox(width: 6),
                  Icon(
                    LucideIcons.eyeOff,
                    size: 13,
                    color: tokens.muted,
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.plus_wallet_cat_rename,
            icon: Icon(LucideIcons.pencil, size: 17, color: tokens.muted),
            visualDensity: VisualDensity.compact,
            onPressed: () => _rename(context),
          ),
          IconButton(
            tooltip: category.hidden
                ? l10n.plus_wallet_cat_show
                : l10n.plus_wallet_cat_hide,
            icon: Icon(
              category.hidden ? LucideIcons.eye : LucideIcons.eyeOff,
              size: 17,
              color: tokens.muted,
            ),
            visualDensity: VisualDensity.compact,
            onPressed: () => context
                .read<WalletController>()
                .setCategoryHidden(category.id, !category.hidden),
          ),
          IconButton(
            icon: Icon(
              LucideIcons.arrowUp,
              size: 17,
              color: index == 0
                  ? tokens.muted.withValues(alpha: 0.35)
                  : tokens.muted,
            ),
            visualDensity: VisualDensity.compact,
            onPressed: index == 0 ? null : () => _move(context, -1),
          ),
          IconButton(
            icon: Icon(
              LucideIcons.arrowDown,
              size: 17,
              color: index == count - 1
                  ? tokens.muted.withValues(alpha: 0.35)
                  : tokens.muted,
            ),
            visualDensity: VisualDensity.compact,
            onPressed: index == count - 1 ? null : () => _move(context, 1),
          ),
        ],
      ),
    );
  }
}
