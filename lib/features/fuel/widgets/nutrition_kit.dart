import 'package:flutter/material.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';

/// Shared helpers + widgets for the Streak+ Nutrition UI (phase 2,
/// docs/plus/phase-2.md). Style-agnostic: text goes through the sheet_*
/// type helpers and colours through theme tokens only.

/// Localized label for a meal slot ('breakfast' | 'lunch' | 'dinner' |
/// 'snacks').
String nutritionSlotLabel(BuildContext context, String slot) {
  final l10n = context.l10n;
  return switch (slot) {
    mealSlotBreakfast => l10n.plus_slot_breakfast,
    mealSlotLunch => l10n.plus_slot_lunch,
    mealSlotDinner => l10n.plus_slot_dinner,
    mealSlotSnacks => l10n.plus_slot_snacks,
    _ => slot,
  };
}

/// Compact number for nutrition values: whole numbers drop the decimal,
/// fractions keep one digit ("1.5").
String nutritionFmt(double value) {
  final rounded = (value * 10).round() / 10;
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
}

/// "350 kcal".
String nutritionKcalLabel(AppLocalizations l10n, double kcal) =>
    '${kcal.round()} ${l10n.plus_kcal}';

/// "P 12 g · C 30 g · F 8 g" using the plus_protein/carbs/fat labels.
String nutritionMacrosLabel(AppLocalizations l10n, MacroTotals totals) =>
    '${l10n.plus_protein} ${nutritionFmt(totals.proteinG)}${l10n.plus_grams}'
    ' · ${l10n.plus_carbs} ${nutritionFmt(totals.carbsG)}${l10n.plus_grams}'
    ' · ${l10n.plus_fat} ${nutritionFmt(totals.fatG)}${l10n.plus_grams}';

/// "120 kcal · P 5 g · C 20 g · F 3 g" for a [MacroTotals] value.
String nutritionTotalsLabel(AppLocalizations l10n, MacroTotals totals) =>
    '${totals.kcal.round()} ${l10n.plus_kcal}'
    ' · ${l10n.plus_protein} ${nutritionFmt(totals.proteinG)}${l10n.plus_grams}'
    ' · ${l10n.plus_carbs} ${nutritionFmt(totals.carbsG)}${l10n.plus_grams}'
    ' · ${l10n.plus_fat} ${nutritionFmt(totals.fatG)}${l10n.plus_grams}';

/// Per-serving line for a food row: "120 kcal · P 5 g · C 20 g · F 3 g".
/// Null [per] (unresolvable recipe) renders just the kcal fields.
String nutritionPerServingLabel(
  AppLocalizations l10n,
  FoodItem food,
  MacroTotals? per,
) {
  final kcal = per?.kcal ?? food.kcal;
  final protein = per?.proteinG ?? food.proteinG;
  final carbs = per?.carbsG ?? food.carbsG;
  final fat = per?.fatG ?? food.fatG;
  return '${kcal.round()} ${l10n.plus_kcal}'
      ' · ${l10n.plus_protein} ${nutritionFmt(protein)}${l10n.plus_grams}'
      ' · ${l10n.plus_carbs} ${nutritionFmt(carbs)}${l10n.plus_grams}'
      ' · ${l10n.plus_fat} ${nutritionFmt(fat)}${l10n.plus_grams}';
}

/// Label + consumed/target bar for one macro (kcal or a macro in grams).
/// The fill turns [AppTokens.warning] when consumption exceeds the target.
class NutritionMacroBar extends StatelessWidget {
  const NutritionMacroBar({
    super.key,
    required this.label,
    required this.consumed,
    required this.target,
    required this.unit,
  });

  final String label;
  final double consumed;
  final double target;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final over = target > 0 && consumed > target;
    final fraction = target <= 0 ? 0.0 : (consumed / target).clamp(0.0, 1.0);
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(label, style: sheetLabelStyle(context, size: 12)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 7,
              child: LinearProgressIndicator(
                value: fraction,
                backgroundColor: scheme.surfaceContainerHighest,
                color: over ? context.tokens.warning : scheme.primary,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${nutritionFmt(consumed)} / ${nutritionFmt(target)} $unit',
          style: sheetOptionStyle(context, size: 12.5),
        ),
      ],
    );
  }
}
