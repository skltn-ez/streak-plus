import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/fuel/widgets/nutrition_kit.dart';

/// Opens the add-food bottom sheet for [localDate] ('YYYY-MM-DD'),
/// preselecting [slot]. Covers search, Recent / Favourites / All foods,
/// the servings stepper, Quick add and Copy meals (phase-2 spec).
Future<void> openAddFoodSheet(
  BuildContext context, {
  required String localDate,
  String slot = mealSlotBreakfast,
}) async {
  await showFuelSheet<void>(
    context,
    _AddFoodSheet(localDate: localDate, initialSlot: slot),
  );
}

class _AddFoodSheet extends StatefulWidget {
  const _AddFoodSheet({required this.localDate, required this.initialSlot});

  final String localDate;
  final String initialSlot;

  @override
  State<_AddFoodSheet> createState() => _AddFoodSheetState();
}

class _AddFoodSheetState extends State<_AddFoodSheet> {
  String _query = '';
  late String _slot;

  @override
  void initState() {
    super.initState();
    _slot = mealSlots.contains(widget.initialSlot)
        ? widget.initialSlot
        : mealSlotBreakfast;
  }

  bool _matches(FoodItem food) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return food.name.toLowerCase().contains(q) ||
        food.servingDesc.toLowerCase().contains(q);
  }

  Future<void> _logServings(FoodItem food) async {
    final logged = await showFuelSheet<bool>(
      context,
      _ServingsSheet(
        food: food,
        slot: _slot,
        localDate: widget.localDate,
      ),
    );
    if (logged == true && mounted) {
      AppSnackbar.success(context, context.l10n.plus_meal_saved);
    }
  }

  Future<void> _quickAdd() async {
    final logged = await showFuelSheet<bool>(
      context,
      _QuickAddSheet(slot: _slot, localDate: widget.localDate),
    );
    if (logged == true && mounted) {
      AppSnackbar.success(context, context.l10n.plus_meal_saved);
    }
  }

  Future<void> _copyMeals() async {
    final copied = await showFuelSheet<bool>(
      context,
      _CopyMealsSheet(targetDay: widget.localDate),
    );
    if (copied == true && mounted) {
      AppSnackbar.success(context, context.l10n.plus_copy_meals_done);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nutrition = context.watch<NutritionController>();
    final searching = _query.trim().isNotEmpty;

    final recent = searching
        ? const <FoodItem>[]
        : nutrition.recentFoods(limit: 8).where((f) => f.isPickable).toList();
    final favourites = searching
        ? const <FoodItem>[]
        : nutrition.favouriteFoods;
    final all = nutrition.pickableFoods.where(_matches).toList();

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ---- Title + slot picker --------------------------------
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.plus_add_food_title,
                      style: sheetTitleStyle(context, size: 18),
                    ),
                    const SizedBox(height: 10),
                    // plus: shared segmented control (full-width variant)
                    SegmentedSelector(
                      labels: [
                        for (final slot in mealSlots)
                          nutritionSlotLabel(context, slot),
                      ],
                      index: mealSlots.indexOf(_slot),
                      onChanged: (i) => setState(() => _slot = mealSlots[i]),
                    ),
                    const SizedBox(height: 10),
                    AppTextField(
                      hint: l10n.plus_food_search_hint,
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ],
                ),
              ),

              // ---- Sections -------------------------------------------
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  children: [
                    if (recent.isNotEmpty) ...[
                      _SectionHeader(l10n.plus_food_recent),
                      for (final food in recent)
                        _FoodPickRow(
                          food: food,
                          foodsById: nutrition.foodsById,
                          onTap: () => _logServings(food),
                        ),
                      const SizedBox(height: 8),
                    ],
                    if (favourites.isNotEmpty) ...[
                      _SectionHeader(l10n.plus_food_favourites),
                      for (final food in favourites)
                        _FoodPickRow(
                          food: food,
                          foodsById: nutrition.foodsById,
                          onTap: () => _logServings(food),
                        ),
                      const SizedBox(height: 8),
                    ],
                    _SectionHeader(l10n.plus_food_all),
                    if (all.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          l10n.plus_food_no_results,
                          style: sheetBodyStyle(
                            context,
                            color: context.tokens.muted,
                          ),
                        ),
                      )
                    else
                      for (final food in all)
                        _FoodPickRow(
                          food: food,
                          foodsById: nutrition.foodsById,
                          onTap: () => _logServings(food),
                        ),
                  ],
                ),
              ),

              // ---- Quick add + copy meals --------------------------------
              Divider(
                height: 1,
                color: context.colors.outlineVariant.withValues(alpha: 0.5),
              ),
              _ActionRow(
                icon: LucideIcons.bolt,
                label: l10n.plus_food_quick_add,
                onTap: _quickAdd,
              ),
              _ActionRow(
                icon: LucideIcons.copy,
                label: l10n.plus_food_copy_meals,
                onTap: _copyMeals,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Text(text, style: sheetLabelStyle(context)),
    );
  }
}

/// One pickable food row: name, serving + per-serving macros, favourite
/// star toggle, tap → servings stepper.
class _FoodPickRow extends StatelessWidget {
  const _FoodPickRow({
    required this.food,
    required this.foodsById,
    required this.onTap,
  });

  final FoodItem food;
  final Map<String, FoodItem> foodsById;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    final per = foodPerServing(food, foodsById);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      food.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetOptionStyle(context),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (food.servingDesc.isNotEmpty) food.servingDesc,
                        nutritionPerServingLabel(l10n, food, per),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetBodyStyle(context, size: 12, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.plus_food_favourite,
                icon: Icon(
                  food.isFavourite ? LucideIcons.star : LucideIcons.starOff,
                  size: 18,
                  color: food.isFavourite
                      ? context.colors.primary
                      : muted,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: () => context
                    .read<NutritionController>()
                    .toggleFavourite(food.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(icon, size: 19, color: context.colors.primary),
      title: Text(label, style: sheetOptionStyle(context)),
      trailing: Icon(
        LucideIcons.chevronRight,
        size: 18,
        color: context.tokens.muted,
      ),
      onTap: onTap,
    );
  }
}

// ---------------------------------------------------------------------------
// Servings stepper sheet
// ---------------------------------------------------------------------------

class _ServingsSheet extends StatefulWidget {
  const _ServingsSheet({
    required this.food,
    required this.slot,
    required this.localDate,
  });

  final FoodItem food;
  final String slot;
  final String localDate;

  @override
  State<_ServingsSheet> createState() => _ServingsSheetState();
}

class _ServingsSheetState extends State<_ServingsSheet> {
  final _qty = TextEditingController(text: '1');
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _step(double delta) {
    final current = double.tryParse(_qty.text.trim().replaceAll(',', '.')) ?? 1;
    final next = (current + delta).clamp(0.25, 100.0);
    final rounded = (next * 100).round() / 100;
    setState(() {
      _qty.text = rounded == rounded.roundToDouble()
          ? rounded.toInt().toString()
          : rounded.toString();
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final qty = double.tryParse(_qty.text.trim().replaceAll(',', '.'));
    if (qty == null || qty < 0.25 || qty > 100) {
      setState(() => _error = context.l10n.plus_food_invalid_amount);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await context.read<NutritionController>().addMeal(
            food: widget.food,
            slot: widget.slot,
            quantityServings: qty,
            localDate: widget.localDate,
          );
    } on Object {
      if (!mounted) return;
      setState(() {
        _error = context.l10n.plus_food_invalid_amount;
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
    final nutrition = context.watch<NutritionController>();
    final per = foodPerServing(widget.food, nutrition.foodsById);
    return FuelSheetScaffold(
      title: widget.food.name,
      icon: LucideIcons.utensils,
      saveLabel: l10n.plus_food_log,
      onSave: _save,
      header: Text(
        '${widget.food.servingDesc} · '
        '${nutritionPerServingLabel(l10n, widget.food, per)}',
        style: sheetBodyStyle(context, color: context.tokens.muted),
      ),
      children: [
        FuelFieldLabel(
          l10n.plus_food_servings,
          trailing: Text(
            nutritionSlotLabel(context, widget.slot),
            style: sheetLabelStyle(context, size: 11),
          ),
        ),
        Row(
          children: [
            _QtyButton(
              icon: LucideIcons.minus,
              onTap: () => _step(-0.25),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppTextField(
                controller: _qty,
                hint: '1',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ),
            const SizedBox(width: 10),
            _QtyButton(icon: LucideIcons.plus, onTap: () => _step(0.25)),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: sheetBodyStyle(context, color: context.tokens.danger),
          ),
        ],
      ],
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: context.colors.onSurface),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick add sheet: kcal required + optional macros, one serving
// ---------------------------------------------------------------------------

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet({required this.slot, required this.localDate});

  final String slot;
  final String localDate;

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  final _kcal = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _kcal.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  double? _parse(TextEditingController c, {required bool required}) {
    final text = c.text.trim().replaceAll(',', '.');
    if (text.isEmpty) {
      if (required) return null;
      return 0;
    }
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) return null;
    return value;
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final kcal = _parse(_kcal, required: true);
    if (kcal == null) {
      setState(
        () => _error = _kcal.text.trim().isEmpty
            ? l10n.plus_required_field
            : l10n.plus_invalid_number,
      );
      return;
    }
    final protein = _parse(_protein, required: false);
    final carbs = _parse(_carbs, required: false);
    final fat = _parse(_fat, required: false);
    if (protein == null ||
        carbs == null ||
        fat == null ||
        kcal < 0 ||
        kcal > 2000 ||
        protein > 500 ||
        carbs > 500 ||
        fat > 500 ||
        protein < 0 ||
        carbs < 0 ||
        fat < 0) {
      setState(() => _error = l10n.plus_invalid_number);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    await context.read<NutritionController>().quickAdd(
          kcal: kcal,
          proteinG: protein,
          carbsG: carbs,
          fatG: fat,
          slot: widget.slot,
          localDate: widget.localDate,
        );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final number = const TextInputType.numberWithOptions(decimal: true);
    return FuelSheetScaffold(
      title: l10n.plus_quick_add_title,
      icon: LucideIcons.bolt,
      saveLabel: l10n.save,
      onSave: _save,
      header: Text(
        '${nutritionSlotLabel(context, widget.slot)} · '
        '${l10n.plus_quick_add_label}',
        style: sheetBodyStyle(context, color: context.tokens.muted),
      ),
      children: [
        FuelFieldLabel(l10n.plus_quick_kcal),
        AppTextField(
          controller: _kcal,
          hint: l10n.plus_kcal,
          keyboardType: number,
        ),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_quick_protein),
        AppTextField(controller: _protein, hint: '0', keyboardType: number),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_quick_carbs),
        AppTextField(controller: _carbs, hint: '0', keyboardType: number),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_quick_fat),
        AppTextField(controller: _fat, hint: '0', keyboardType: number),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            style: sheetBodyStyle(context, color: context.tokens.danger),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Copy meals sheet: pick a past day with meals → preview → confirm
// ---------------------------------------------------------------------------

class _CopyMealsSheet extends StatefulWidget {
  const _CopyMealsSheet({required this.targetDay});

  /// The day being viewed on the Nutrition page — copy target.
  final String targetDay;

  @override
  State<_CopyMealsSheet> createState() => _CopyMealsSheetState();
}

class _CopyMealsSheetState extends State<_CopyMealsSheet> {
  String? _from;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final nutrition = context.watch<NutritionController>();
    final days = nutrition
        .daysWithMeals()
        .where((d) => d != widget.targetDay)
        .toList();

    return FuelSheetScaffold(
      title: l10n.plus_copy_meals_title,
      icon: LucideIcons.copy,
      saveLabel: l10n.plus_copy_meals_confirm,
      onSave: () {
        if (_from != null) _confirm();
      },
      children: [
        if (days.isEmpty)
          Text(
            l10n.plus_copy_meals_empty,
            style: sheetBodyStyle(context, color: context.tokens.muted),
          )
        else ...[
          for (final day in days)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FuelPickField(
                icon: day == _from
                    ? LucideIcons.circleCheck
                    : LucideIcons.calendarDays,
                label: fuelDayTextWithWeekday(day, locale),
                value: day == _from ? '✓' : '',
                onTap: () => setState(() => _from = day),
              ),
            ),
          if (_from != null) ...[
            const SizedBox(height: 4),
            Builder(
              builder: (context) {
                final preview = nutrition.copyMealsPreview(_from!);
                return Text(
                  l10n.plus_copy_meals_preview(
                    preview.count,
                    preview.totals.kcal.round(),
                  ),
                  style: sheetBodyStyle(context, color: context.tokens.muted),
                );
              },
            ),
          ],
        ],
      ],
    );
  }

  Future<void> _confirm() async {
    final from = _from;
    if (from == null) return;
    final copied = await context
        .read<NutritionController>()
        .copyMeals(from, widget.targetDay);
    if (!mounted) return;
    if (copied > 0) {
      Navigator.of(context).pop(true);
    }
  }
}
