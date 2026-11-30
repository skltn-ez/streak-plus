import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_empty_state.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';
import 'package:streak/features/fuel/pages/recipe_editor_page.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/fuel/widgets/nutrition_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// Food library (phase 2): browse/search every pickable food (standard +
/// recipe; quick-add rows stay hidden), create/edit custom foods and
/// recipes, delete when unreferenced.
class FoodLibraryPage extends StatefulWidget {
  const FoodLibraryPage({super.key});

  @override
  State<FoodLibraryPage> createState() => _FoodLibraryPageState();
}

class _FoodLibraryPageState extends State<FoodLibraryPage> {
  String _query = '';

  bool _matches(FoodItem food) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return food.name.toLowerCase().contains(q) ||
        food.servingDesc.toLowerCase().contains(q);
  }

  Future<void> _newFood() async {
    final saved = await showFuelSheet<bool>(
      context,
      const _FoodEditorSheet(),
    );
    if (saved == true && mounted) {
      // No dedicated "food saved" string exists; the list updates visibly.
    }
  }

  Future<void> _editFood(FoodItem food) async {
    if (food.isRecipe) {
      await AppNavigator.push<void>(RecipeEditorPage(editing: food));
      return;
    }
    await showFuelSheet<bool>(context, _FoodEditorSheet(editing: food));
  }

  Future<void> _deleteFood(FoodItem food) async {
    final l10n = context.l10n;
    final nutrition = context.read<NutritionController>();
    final count = nutrition.foodReferenceCount(food.id);
    if (count > 0) {
      await showAppConfirmDialog(
        context,
        title: l10n.delete,
        message: l10n.plus_food_delete_blocked(count),
        confirmLabel: l10n.close,
        icon: LucideIcons.info,
        danger: false,
        single: true,
      );
      return;
    }
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.delete,
      message: l10n.plus_food_delete_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !mounted) return;
    final removed = await nutrition.removeFood(food.id);
    if (!removed && mounted) {
      final now = nutrition.foodReferenceCount(food.id);
      await showAppConfirmDialog(
        context,
        title: l10n.delete,
        message: l10n.plus_food_delete_blocked(now),
        confirmLabel: l10n.close,
        icon: LucideIcons.info,
        danger: false,
        single: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final minimal = settings.isMinimalStyle;
    final express = settings.isExpressStyle;
    final nutrition = context.watch<NutritionController>();
    final foods = nutrition.pickableFoods.where(_matches).toList();

    return Scaffold(
      appBar: express
          ? expressBar()
          : AppBar(
              toolbarHeight: minimal ? 52 : null,
              title: minimal ? null : Text(l10n.plus_foods_title),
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
            if (minimal)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20 + context.safeInsets.left,
                  14,
                  20 + context.safeInsets.right,
                  0,
                ),
                child: MinimalTitle(title: l10n.plus_foods_title),
              )
            else if (express)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20 + context.safeInsets.left,
                  6,
                  20 + context.safeInsets.right,
                  0,
                ),
                child: ExpressHeadline(title: l10n.plus_foods_title),
              ),
            Expanded(
              child: ScrollTopFade(
                child: ListView(
                  padding: context.pagePadding(20, 10, 20, 40),
                  children: [
                    AppTextField(
                      hint: l10n.plus_food_search_hint,
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FuelButton(
                            label: l10n.plus_food_new,
                            icon: LucideIcons.plus,
                            tonal: true,
                            onPressed: _newFood,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FuelButton(
                            label: l10n.plus_food_new_recipe,
                            icon: LucideIcons.chefHat,
                            tonal: true,
                            onPressed: () => AppNavigator.push<void>(
                              const RecipeEditorPage(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (foods.isEmpty)
                      AppEmptyState(
                        icon: LucideIcons.utensils,
                        title: _query.trim().isEmpty
                            ? l10n.plus_foods_empty
                            : l10n.plus_food_no_results,
                        compact: true,
                      )
                    else ...[
                      SectionLabel(l10n.plus_food_all),
                      FuelCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < foods.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                  color: context.colors.outlineVariant
                                      .withValues(alpha: 0.5),
                                ),
                              _FoodTile(
                                food: foods[i],
                                foodsById: nutrition.foodsById,
                                onTap: () => _editFood(foods[i]),
                                onDelete: () => _deleteFood(foods[i]),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoodTile extends StatelessWidget {
  const _FoodTile({
    required this.food,
    required this.foodsById,
    required this.onTap,
    required this.onDelete,
  });

  final FoodItem food;
  final Map<String, FoodItem> foodsById;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    final per = foodPerServing(food, foodsById);
    final scheme = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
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
                            food.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetOptionStyle(context),
                          ),
                        ),
                        if (food.seedKey != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              l10n.plus_food_seed_badge,
                              style: sheetLabelStyle(
                                context,
                                size: 10,
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (food.servingDesc.isNotEmpty) food.servingDesc,
                        if (food.isRecipe && food.recipeServings != null)
                          '${food.recipeServings} ${l10n.plus_recipe_servings}',
                        nutritionPerServingLabel(l10n, food, per),
                      ].join(' · '),
                      maxLines: 2,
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
                onPressed: onTap,
              ),
              IconButton(
                tooltip: l10n.delete,
                icon: Icon(LucideIcons.trash2, size: 17, color: muted),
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
// Standard-food editor sheet (name, serving, per-serving macros)
// ---------------------------------------------------------------------------

class _FoodEditorSheet extends StatefulWidget {
  const _FoodEditorSheet({this.editing});

  final FoodItem? editing;

  @override
  State<_FoodEditorSheet> createState() => _FoodEditorSheetState();
}

class _FoodEditorSheetState extends State<_FoodEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _serving;
  late final TextEditingController _kcal;
  late final TextEditingController _protein;
  late final TextEditingController _carbs;
  late final TextEditingController _fat;
  String? _error;
  bool _saving = false;

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void initState() {
    super.initState();
    final food = widget.editing;
    _name = TextEditingController(text: food?.name ?? '');
    _serving = TextEditingController(text: food?.servingDesc ?? '');
    _kcal = TextEditingController(text: food == null ? '' : _num(food.kcal));
    _protein =
        TextEditingController(text: food == null ? '' : _num(food.proteinG));
    _carbs =
        TextEditingController(text: food == null ? '' : _num(food.carbsG));
    _fat = TextEditingController(text: food == null ? '' : _num(food.fatG));
  }

  @override
  void dispose() {
    _name.dispose();
    _serving.dispose();
    _kcal.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  /// Empty → 0; unparsable or out-of-bounds → null.
  double? _parse(TextEditingController c, double max) {
    final text = c.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return 0;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite || value < 0 || value > max) {
      return null;
    }
    return value;
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l10n.plus_required_field);
      return;
    }
    if (_serving.text.trim().length > maxServingDescLength) {
      setState(() => _error = l10n.plus_invalid_number);
      return;
    }
    final kcal = _parse(_kcal, maxKcalPerServing);
    final protein = _parse(_protein, maxMacroGrams);
    final carbs = _parse(_carbs, maxMacroGrams);
    final fat = _parse(_fat, maxMacroGrams);
    if (kcal == null || protein == null || carbs == null || fat == null) {
      setState(() => _error = l10n.plus_invalid_number);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final nutrition = context.read<NutritionController>();
    final editing = widget.editing;
    if (editing == null) {
      await nutrition.addFood(
        name: name,
        servingDesc: _serving.text.trim(),
        kcal: kcal,
        proteinG: protein,
        carbsG: carbs,
        fatG: fat,
      );
    } else {
      await nutrition.updateFood(
        editing.copyWith(
          name: name,
          servingDesc: _serving.text.trim(),
          kcal: kcal,
          proteinG: protein,
          carbsG: carbs,
          fatG: fat,
        ),
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final number = const TextInputType.numberWithOptions(decimal: true);
    final editing = widget.editing;
    return FuelSheetScaffold(
      title: editing == null ? l10n.plus_food_new : l10n.plus_food_edit,
      icon: LucideIcons.utensils,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        FuelFieldLabel(l10n.plus_food_name),
        AppTextField(controller: _name, hint: l10n.plus_food_name),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_food_serving_desc),
        AppTextField(
          controller: _serving,
          hint: l10n.plus_food_serving_desc,
        ),
        const SizedBox(height: 14),
        // plus: per-serving group label from the spec; each field keeps its
        // own label underneath.
        FuelFieldLabel(l10n.plus_food_per_serving),
        FuelFieldLabel(l10n.plus_food_kcal),
        AppTextField(controller: _kcal, hint: '0', keyboardType: number),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_food_protein),
        AppTextField(controller: _protein, hint: '0', keyboardType: number),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_food_carbs),
        AppTextField(controller: _carbs, hint: '0', keyboardType: number),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_food_fat),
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
