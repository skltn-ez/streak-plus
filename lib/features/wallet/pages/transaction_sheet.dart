import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';
import 'package:streak/features/wallet/widgets/wallet_kit.dart';

/// Opens the add/edit transaction sheet (phase-3 spec §2 entry flow).
///
/// Layout follows the spec's fast path: amount keypad first with a live
/// `formatNpr` readout, expense/income toggle and date chip on top, then
/// the category grid (required) and an optional note. Pass [editing] to
/// prefill every field for an existing transaction.
///
/// Returns `true` when a transaction was saved.
Future<bool?> openWalletTransactionSheet(
  BuildContext context, {
  WalletTransaction? editing,
}) {
  return showFuelSheet<bool>(
    context,
    _WalletTransactionSheet(editing: editing),
  );
}

class _WalletTransactionSheet extends StatefulWidget {
  const _WalletTransactionSheet({this.editing});

  final WalletTransaction? editing;

  @override
  State<_WalletTransactionSheet> createState() =>
      _WalletTransactionSheetState();
}

class _WalletTransactionSheetState extends State<_WalletTransactionSheet> {
  late WalletKind _kind;
  late int _amount;
  late String _dayKey;
  String? _categoryId;
  String? _error;
  bool _saving = false;

  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final txn = widget.editing;
    _kind = txn?.kind ?? WalletKind.expense;
    _amount = txn?.amount ?? 0;
    _dayKey = txn?.localDate ?? fuelDayKey(AppClock.today());
    _categoryId = txn?.categoryId;
    _note.text = txn?.note ?? '';
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  WalletController get _wallet => context.read<WalletController>();

  List<WalletCategory> get _categories => _kind == WalletKind.income
      ? _wallet.incomeCategories
      : _wallet.expenseCategories;

  void _setKind(WalletKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      // The category list switches sides; drop a selection that no longer
      // belongs to the picked kind.
      final preset = _categoryId == null
          ? null
          : walletPresetById(_categoryId!);
      if (preset == null || preset.isIncome != (kind == WalletKind.income)) {
        _categoryId = null;
      }
      _error = null;
    });
  }

  Future<void> _pickDate() async {
    final today = AppClock.today();
    final current = fuelDayDate(_dayKey);
    final initial = current.isAfter(today) ? today : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    // Defensive: the picker is already bounded to past+today, but the
    // controller enforces the same rule — never offer a future day.
    if (picked == null || !mounted) return;
    final key = fuelDayKey(picked);
    if (key.compareTo(fuelDayKey(today)) > 0) {
      setState(() => _error = context.l10n.plus_wallet_date_future);
      return;
    }
    setState(() {
      _dayKey = key;
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    if (_amount < minWalletAmount || _amount > maxWalletAmount) {
      setState(() => _error = l10n.plus_invalid_number);
      return;
    }
    final categoryId = _categoryId;
    if (categoryId == null) {
      setState(() => _error = l10n.plus_required_field);
      return;
    }
    // Belt-and-braces against the no-future rule (the picker already caps
    // lastDate at today).
    if (_dayKey.compareTo(fuelDayKey(AppClock.today())) > 0) {
      setState(() => _error = l10n.plus_wallet_date_future);
      return;
    }
    final note = _note.text.trim();
    if (note.length > maxWalletNoteLength) {
      setState(() => _error = l10n.plus_invalid_number);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final editing = widget.editing;
      if (editing == null) {
        await _wallet.addTransaction(
          kind: _kind,
          amount: _amount,
          categoryId: categoryId,
          note: note.isEmpty ? null : note,
          localDate: _dayKey,
        );
      } else {
        await _wallet.updateTransaction(
          editing.copyWith(
            kind: _kind,
            amount: _amount,
            categoryId: categoryId,
            localDate: _dayKey,
            note: note.isEmpty ? null : note,
            clearNote: note.isEmpty,
          ),
        );
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _error = l10n.plus_invalid_number;
        _saving = false;
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    // Watch so hiding/renaming a category in prefs live-updates the grid.
    context.watch<WalletController>();
    final categories = _categories;

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Scrollable body: keypad first, then date/category/note.
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
              // ---- Title -------------------------------------------------
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 14),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.wallet,
                      size: 20,
                      color: context.colors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.editing == null
                            ? l10n.plus_wallet_add_title
                            : l10n.plus_wallet_edit_title,
                        style: sheetTitleStyle(context, size: 18),
                      ),
                    ),
                  ],
                ),
              ),

              // ---- Kind toggle (shared segmented control) ---------------
              SegmentedSelector(
                labels: [l10n.plus_wallet_expense, l10n.plus_wallet_income],
                index: _kind == WalletKind.income ? 1 : 0,
                onChanged: (i) => _setKind(
                  i == 1 ? WalletKind.income : WalletKind.expense,
                ),
              ),
              const SizedBox(height: 14),

              // ---- Amount: live readout + integer keypad -----------------
              Center(child: WalletAmountReadout(amount: _amount)),
              const SizedBox(height: 8),
              WalletKeypad(
                value: _amount,
                onChanged: (v) => setState(() {
                  _amount = v;
                  _error = null;
                }),
              ),
              const SizedBox(height: 14),

              // ---- Date chip ----------------------------------------------
              FuelPickField(
                icon: LucideIcons.calendarDays,
                label: l10n.plus_wallet_date,
                value: fuelDayText(_dayKey, locale),
                onTap: _pickDate,
              ),
              const SizedBox(height: 14),

              // ---- Category grid (required) -------------------------------
              FuelFieldLabel(l10n.plus_wallet_category),
              if (categories.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    l10n.plus_wallet_manage_categories,
                    style: sheetBodyStyle(
                      context,
                      color: context.tokens.muted,
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in categories)
                      _CategoryPick(
                        category: category,
                        selected: _categoryId == category.id,
                        onTap: () => setState(() {
                          _categoryId = category.id;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              const SizedBox(height: 14),

              // ---- Note (optional, ≤140 chars enforced live) ---------------
              FuelFieldLabel(l10n.plus_wallet_note),
              AppTextField(
                controller: _note,
                hint: l10n.plus_wallet_note,
                maxLines: 1,
                onChanged: (v) {
                  if (v.length > maxWalletNoteLength) {
                    _note.value = TextEditingValue(
                      text: v.substring(0, maxWalletNoteLength),
                      selection: const TextSelection.collapsed(
                        offset: maxWalletNoteLength,
                      ),
                    );
                  }
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: sheetBodyStyle(context, color: context.tokens.danger),
                ),
              ],
                  ],
                ),
              ),
            ),

              // ---- Save (pinned: always reachable, <5s entry path) --------
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  0,
                  20,
                  14 + context.bottomInset,
                ),
                child: FuelButton(
                  label: l10n.save,
                  icon: LucideIcons.check,
                  onPressed: _save,
                ),
              ),
            ],
          ),
        ),
      );
  }
}

/// One selectable category chip in the picker grid.
class _CategoryPick extends StatelessWidget {
  const _CategoryPick({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final WalletCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.14)
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? scheme.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          // Bounded width so the label's Flexible/ellipsis resolves inside
          // the Wrap's unbounded child constraints.
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: WalletCategoryLabel(category: category, compact: true),
          ),
        ),
      ),
    );
  }
}
