import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/add_fab.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_empty_state.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';
import 'package:streak/features/fuel/data/water_entry.dart';
import 'package:streak/features/fuel/pages/add_food_sheet.dart';
import 'package:streak/features/fuel/pages/food_library_page.dart';
import 'package:streak/features/fuel/pages/goals_page.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/fuel/widgets/nutrition_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// Nutrition segment of the Fuel tab (Streak+ phase 2): one day at a time —
/// date nav, macro progress vs the target that applied that day, meal slots,
/// water and the mark-complete toggle.
///
/// Logging is only possible for today and past days; future days can never
/// be reached through the chevrons (next is disabled on today) and every
/// mutation is additionally rejected by [NutritionController].
class NutritionPage extends StatefulWidget {
  const NutritionPage({super.key});

  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage> {
  late String _dayKey;

  @override
  void initState() {
    super.initState();
    _dayKey = fuelDayKey(AppClock.today());
  }

  String get _todayKey => fuelDayKey(AppClock.today());
  bool get _isToday => _dayKey == _todayKey;

  void _shiftDay(int days) {
    setState(() {
      _dayKey = fuelDayKey(fuelDayDate(_dayKey).addDays(days));
    });
  }

  void _goToday() => setState(() => _dayKey = _todayKey);

  // plus: marking a day with nothing logged asks first — a silent 0 kcal
  // day would still count toward the complete-day averages.
  Future<void> _toggleComplete({
    required bool complete,
    required bool empty,
  }) async {
    if (!complete && empty) {
      final l10n = context.l10n;
      final confirmed = await showAppConfirmDialog(
        context,
        title: l10n.plus_nutrition_mark_complete,
        message: l10n.plus_nutrition_complete_empty_message,
        confirmLabel: l10n.plus_nutrition_mark_complete,
        icon: LucideIcons.check,
        danger: false,
      );
      if (confirmed != true || !mounted) return;
    }
    await context
        .read<NutritionController>()
        .setDayComplete(_dayKey, !complete);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final nutrition = context.watch<NutritionController>();
    final fuel = context.watch<FuelController>();

    final meals = nutrition.mealsOn(_dayKey);
    final totals = nutrition.dayTotals(_dayKey);
    final target = fuel.currentTargetFor(_dayKey);
    final complete = nutrition.isDayComplete(_dayKey);
    final waterMl = nutrition.waterMlOn(_dayKey);
    final waterEntries = nutrition.waterOn(_dayKey);
    final averages = nutrition.completeDayAverages();
    final empty = meals.isEmpty && waterEntries.isEmpty;
    // Defensive: the chevrons already cap navigation at today, but never
    // offer logging actions on a future day even if state drifted.
    final isFuture = _dayKey.compareTo(_todayKey) > 0;

    // plus: the add-food action is the shared bottom-right AddFab (same
    // component as Today/Wallet) instead of an inline button that could
    // slide under the nav bar. Hidden on future days like the old button.
    return Scaffold(
      floatingActionButton: isFuture
          ? null
          : AddFab(
              icon: LucideIcons.plus,
              label: l10n.plus_add_food_title,
              onPressed: () =>
                  openAddFoodSheet(context, localDate: _dayKey),
            ),
      body: ScrollTopFade(
      child: ListView(
        // plus: bottom clearance keeps the last row above the FAB + nav.
        padding: context.pagePadding(20, 10, 20, 120),
        children: [
          // ---- Date header -------------------------------------------
          Row(
            children: [
              IconButton(
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: () => _shiftDay(-1),
              ),
              Expanded(
                child: Text(
                  fuelDayTextWithWeekday(_dayKey, locale),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sheetHeadingStyle(context, size: 17),
                ),
              ),
              IconButton(
                tooltip: l10n.next,
                icon: const Icon(LucideIcons.chevronRight),
                // Bounded: never navigate past today.
                onPressed: _isToday ? null : () => _shiftDay(1),
              ),
              IconButton(
                tooltip: l10n.plus_foods_title,
                icon: const Icon(LucideIcons.library),
                onPressed: () =>
                    AppNavigator.push<void>(const FoodLibraryPage()),
              ),
            ],
          ),
          if (!_isToday)
            Center(
              child: TextButton.icon(
                onPressed: _goToday,
                icon: const Icon(LucideIcons.calendarDays, size: 16),
                label: Text(l10n.today),
              ),
            ),
          const SizedBox(height: 6),

          // ---- Macro progress ----------------------------------------
          _TotalsCard(
            totals: totals,
            target: target,
            onOpenGoals: () => AppNavigator.push<void>(
              const _GoalsLinkPage(),
            ),
          ),
          const SizedBox(height: 14),

          // ---- Mark complete -----------------------------------------
          _CompleteCard(
            complete: complete,
            canEdit: !isFuture,
            onToggle: () => _toggleComplete(complete: complete, empty: empty),
          ),
          const SizedBox(height: 14),

          // ---- 7-day averages (complete days only) --------------------
          if (averages != null) ...[
            FuelCard(
              child: Row(
                children: [
                  Icon(
                    LucideIcons.chartLine,
                    size: 16,
                    color: context.tokens.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${l10n.plus_nutrition_avg_7d}: '
                      '${nutritionKcalLabel(l10n, averages.kcal)} · '
                      '${nutritionMacrosLabel(l10n, (
                        kcal: averages.kcal,
                        proteinG: averages.proteinG,
                        carbsG: averages.carbsG,
                        fatG: averages.fatG,
                      ))}',
                      style: sheetBodyStyle(
                        context,
                        size: 12.5,
                        color: context.tokens.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // ---- Meals + water -----------------------------------------
          if (empty)
            AppEmptyState(
              icon: LucideIcons.utensilsCrossed,
              title: l10n.plus_nutrition_empty_title,
              message: l10n.plus_nutrition_empty_sub,
              compact: true,
              action: FuelButton(
                label: l10n.plus_add_food_title,
                icon: LucideIcons.plus,
                expand: false,
                onPressed: isFuture
                    ? null
                    : () => openAddFoodSheet(
                        context,
                        localDate: _dayKey,
                      ),
              ),
            )
          else ...[
            for (final slot in mealSlots)
              if (meals.any((m) => m.slot == slot)) ...[
                SectionLabel(nutritionSlotLabel(context, slot)),
                FuelCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final meal
                          in meals.where((m) => m.slot == slot)) ...[
                        _MealTile(meal: meal),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

            // ---- Water ----------------------------------------------
            SectionLabel(l10n.plus_water_title),
            _WaterCard(
              localDate: _dayKey,
              totalMl: waterMl,
              entries: waterEntries,
              locale: locale,
              canEdit: !isFuture,
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Macro totals vs the target that applied on the viewed day
// ---------------------------------------------------------------------------

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({
    required this.totals,
    required this.target,
    required this.onOpenGoals,
  });

  final MacroTotals totals;
  final NutritionTarget? target;
  final VoidCallback onOpenGoals;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = target;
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
                      nutritionKcalLabel(l10n, totals.kcal),
                      style: sheetFigureStyle(context, size: 28),
                    ),
                    Text(l10n.plus_calories, style: sheetLabelStyle(context)),
                  ],
                ),
              ),
              if (t != null)
                Text(
                  '/ ${t.calories} ${l10n.plus_kcal}',
                  style: sheetBodyStyle(context, color: context.tokens.muted),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (t == null) ...[
            Text(
              nutritionMacrosLabel(l10n, totals),
              style: sheetBodyStyle(context, size: 13),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  LucideIcons.target,
                  size: 15,
                  color: context.tokens.muted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.plus_nutrition_targets_missing,
                    style: sheetBodyStyle(
                      context,
                      size: 12.5,
                      color: context.tokens.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FuelButton(
              label: l10n.plus_nutrition_go_to_goals,
              icon: LucideIcons.target,
              tonal: true,
              onPressed: onOpenGoals,
            ),
          ] else ...[
            NutritionMacroBar(
              label: l10n.plus_calories,
              consumed: totals.kcal,
              target: t.calories.toDouble(),
              unit: l10n.plus_kcal,
            ),
            const SizedBox(height: 10),
            NutritionMacroBar(
              label: l10n.plus_protein,
              consumed: totals.proteinG,
              target: t.proteinG.toDouble(),
              unit: l10n.plus_grams,
            ),
            const SizedBox(height: 8),
            NutritionMacroBar(
              label: l10n.plus_carbs,
              consumed: totals.carbsG,
              target: t.carbsG.toDouble(),
              unit: l10n.plus_grams,
            ),
            const SizedBox(height: 8),
            NutritionMacroBar(
              label: l10n.plus_fat,
              consumed: totals.fatG,
              target: t.fatG.toDouble(),
              unit: l10n.plus_grams,
            ),
          ],
          const SizedBox(height: 10),
          // plus: nutrition values are estimates — always disclosed.
          Row(
            children: [
              Icon(LucideIcons.info, size: 14, color: context.tokens.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.plus_nutrition_estimate_note,
                  style: sheetBodyStyle(
                    context,
                    size: 12,
                    color: context.tokens.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Mark-day-complete card
// ---------------------------------------------------------------------------

class _CompleteCard extends StatelessWidget {
  const _CompleteCard({
    required this.complete,
    required this.canEdit,
    required this.onToggle,
  });

  final bool complete;
  final bool canEdit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                complete ? LucideIcons.circleCheck : LucideIcons.circleDashed,
                size: 20,
                color: complete
                    ? context.tokens.success
                    : context.tokens.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  complete
                      ? l10n.plus_nutrition_marked_complete
                      : l10n.plus_nutrition_not_complete,
                  style: sheetOptionStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FuelButton(
            label: complete
                ? l10n.plus_nutrition_unmark
                : l10n.plus_nutrition_mark_complete,
            icon: complete ? LucideIcons.x : LucideIcons.check,
            tonal: true,
            onPressed: canEdit ? onToggle : null,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// One logged meal row
// ---------------------------------------------------------------------------

class _MealTile extends StatelessWidget {
  const _MealTile({required this.meal});

  final MealEntry meal;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    final qty = nutritionFmt(meal.quantityServings);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openMealSheet(context, meal),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            meal.foodName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetOptionStyle(context),
                          ),
                        ),
                        if (meal.kind == foodKindQuick) ...[
                          const SizedBox(width: 6),
                          Text(
                            '· ${l10n.plus_quick_add_label}',
                            style: sheetLabelStyle(context, size: 11),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${meal.servingDesc} × $qty'
                      '${meal.servingDesc.isEmpty ? '' : ' · '}'
                      '${nutritionKcalLabel(l10n, meal.caloriesKcal)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetBodyStyle(context, size: 12, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.edit,
                icon: Icon(LucideIcons.pencil, size: 17, color: muted),
                visualDensity: VisualDensity.compact,
                onPressed: () => _openMealSheet(context, meal),
              ),
              IconButton(
                tooltip: l10n.delete,
                icon: Icon(LucideIcons.trash2, size: 17, color: muted),
                visualDensity: VisualDensity.compact,
                onPressed: () => _deleteMeal(context, meal),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMealSheet(BuildContext context, MealEntry meal) async {
    await showFuelSheet<void>(
      context,
      _MealSheet(meal: meal, pageContext: context),
    );
  }

  Future<void> _deleteMeal(BuildContext context, MealEntry meal) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.plus_meal_edit,
      message: l10n.plus_meal_delete_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !context.mounted) return;
    await context.read<NutritionController>().removeMeal(meal.id);
    if (context.mounted) {
      AppSnackbar.success(context, l10n.plus_meal_deleted);
    }
  }
}

/// Tap-to-edit sheet for a logged meal: move it to another slot or delete
/// it (with confirm). Quantity changes are intentionally delete + re-log —
/// the macro fields are an immutable snapshot (phase-2 spec).
class _MealSheet extends StatelessWidget {
  const _MealSheet({required this.meal, required this.pageContext});

  final MealEntry meal;
  final BuildContext pageContext;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nutrition = context.read<NutritionController>();
    return SafeArea(
      top: false,
      child: Padding(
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
                  Icon(LucideIcons.utensils, size: 20, color: context.colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      meal.foodName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetTitleStyle(context, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            // Slot picker: tap a slot to move the meal there.
            for (final slot in mealSlots)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  tileColor: slot == meal.slot
                      ? context.colors.primaryContainer
                      : context.colors.surfaceContainerHighest,
                  leading: Icon(
                    slot == meal.slot
                        ? LucideIcons.circleCheck
                        : LucideIcons.circle,
                    size: 18,
                    color: slot == meal.slot
                        ? context.colors.onPrimaryContainer
                        : context.tokens.muted,
                  ),
                  title: Text(
                    nutritionSlotLabel(context, slot),
                    style: sheetOptionStyle(
                      context,
                      color: slot == meal.slot
                          ? context.colors.onPrimaryContainer
                          : context.colors.onSurface,
                    ),
                  ),
                  onTap: slot == meal.slot
                      ? null
                      : () async {
                          Navigator.of(context).pop();
                          await nutrition.updateMeal(
                            meal.copyWith(slot: slot),
                          );
                        },
                ),
              ),
            const SizedBox(height: 10),
            FuelButton(
              label: l10n.delete,
              icon: LucideIcons.trash2,
              tonal: true,
              onPressed: () async {
                Navigator.of(context).pop();
                final confirmed = await showAppConfirmDialog(
                  pageContext,
                  title: l10n.plus_meal_edit,
                  message: l10n.plus_meal_delete_confirm,
                  confirmLabel: l10n.delete,
                  icon: LucideIcons.trash2,
                );
                if (confirmed != true || !pageContext.mounted) return;
                await pageContext
                    .read<NutritionController>()
                    .removeMeal(meal.id);
                if (pageContext.mounted) {
                  AppSnackbar.success(pageContext, l10n.plus_meal_deleted);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Water card: total + quick adds + custom amount + entry list
// ---------------------------------------------------------------------------

class _WaterCard extends StatelessWidget {
  const _WaterCard({
    required this.localDate,
    required this.totalMl,
    required this.entries,
    required this.locale,
    required this.canEdit,
  });

  final String localDate;
  final int totalMl;
  final List<WaterEntry> entries;
  final String locale;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.droplets, size: 18, color: context.colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.plus_water_today(totalMl),
                  style: sheetOptionStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FuelButton(
                  label: '+250 ml',
                  icon: LucideIcons.plus,
                  tonal: true,
                  onPressed: canEdit ? () => _add(context, 250) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FuelButton(
                  label: '+500 ml',
                  icon: LucideIcons.plus,
                  tonal: true,
                  onPressed: canEdit ? () => _add(context, 500) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FuelButton(
                  label: l10n.plus_water_custom,
                  icon: LucideIcons.pencil,
                  tonal: true,
                  onPressed: canEdit ? () => _openCustom(context) : null,
                ),
              ),
            ],
          ),
          if (entries.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${entry.amountMl} ml · '
                        '${DateFormat.Hm(locale).format(DateTime.fromMillisecondsSinceEpoch(entry.createdAt))}',
                        style: sheetBodyStyle(context, size: 12.5, color: muted),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.delete,
                      icon: Icon(LucideIcons.trash2, size: 16, color: muted),
                      visualDensity: VisualDensity.compact,
                      onPressed:
                          canEdit ? () => _remove(context, entry) : null,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context, int ml) async {
    await context
        .read<NutritionController>()
        .addWater(amountMl: ml, localDate: localDate);
  }

  Future<void> _openCustom(BuildContext context) async {
    await showFuelSheet<bool>(
      context,
      _WaterSheet(localDate: localDate),
    );
  }

  Future<void> _remove(BuildContext context, WaterEntry entry) async {
    final l10n = context.l10n;
    await context.read<NutritionController>().removeWater(entry.id);
    if (context.mounted) {
      AppSnackbar.success(context, l10n.plus_water_deleted);
    }
  }
}

class _WaterSheet extends StatefulWidget {
  const _WaterSheet({required this.localDate});

  final String localDate;

  @override
  State<_WaterSheet> createState() => _WaterSheetState();
}

class _WaterSheetState extends State<_WaterSheet> {
  final _amount = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final ml = int.tryParse(_amount.text.trim());
    if (ml == null || ml < 1 || ml > 5000) {
      setState(() => _error = context.l10n.plus_water_invalid);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    await context
        .read<NutritionController>()
        .addWater(amountMl: ml, localDate: widget.localDate);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelSheetScaffold(
      title: l10n.plus_water_add,
      icon: LucideIcons.droplets,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        AppTextField(
          controller: _amount,
          hint: l10n.plus_water_custom,
          keyboardType: TextInputType.number,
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

// ---------------------------------------------------------------------------
// Pushed wrapper for the Goals segment (targets-missing hint target)
// ---------------------------------------------------------------------------

/// Standalone page hosting [GoalsPage] so the Nutrition "set targets" hint
/// can deep-link to it (Goals has no route of its own — it is a Fuel
/// segment). Mirrors the FuelPage header so all three styles render.
class _GoalsLinkPage extends StatelessWidget {
  const _GoalsLinkPage();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final minimal = settings.isMinimalStyle;
    final express = settings.isExpressStyle;

    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        20 + context.safeInsets.left,
        minimal ? 14 : 4,
        20 + context.safeInsets.right,
        0,
      ),
      child: minimal
          ? MinimalTitle(title: l10n.plus_fuel_goals_segment)
          : ExpressHeadline(title: l10n.plus_fuel_goals_segment),
    );

    return Scaffold(
      appBar: express
          ? expressBar()
          : AppBar(
              toolbarHeight: minimal ? 52 : null,
              title: minimal ? null : Text(l10n.plus_fuel_goals_segment),
              leading: minimal && Navigator.of(context).canPop()
                  ? IconButton(
                      icon: const Icon(LucideIcons.arrowLeft),
                      onPressed: () => AppNavigator.pop(),
                    )
                  : null,
            ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (minimal || express) header,
            Expanded(child: const GoalsPage()),
          ],
        ),
      ),
    );
  }
}
