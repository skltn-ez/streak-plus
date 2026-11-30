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
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/recipe_math.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/fuel/widgets/nutrition_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// Recipe editor (phase 2): name, servings yield and an ordered component
/// list of standard foods with quantities, plus a LIVE per-serving macro
/// preview computed through `recipe_math` — never stored.
///
/// Components must be `kind='standard'` foods (no nested recipes, no quick
/// foods); the controller re-validates on save.
class RecipeEditorPage extends StatefulWidget {
  const RecipeEditorPage({super.key, this.editing});

  /// Existing recipe to edit; null creates a new one.
  final FoodItem? editing;

  @override
  State<RecipeEditorPage> createState() => _RecipeEditorPageState();
}

class _DraftComponent {
  _DraftComponent({required this.key, required this.foodId, this.qty = 1});

  final int key;
  String foodId;
  double qty;
}

class _RecipeEditorPageState extends State<RecipeEditorPage> {
  late final TextEditingController _name;
  late final TextEditingController _servings;
  final List<_DraftComponent> _components = [];
  int _nextKey = 0;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _name = TextEditingController(text: editing?.name ?? '');
    _servings = TextEditingController(
      text: editing?.recipeServings?.toString() ?? '',
    );
    for (final c in editing?.components ?? const <RecipeComponent>[]) {
      _components.add(
        _DraftComponent(key: _nextKey++, foodId: c.foodId, qty: c.quantityServings),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _servings.dispose();
    super.dispose();
  }

  int? get _servingsValue {
    final n = int.tryParse(_servings.text.trim());
    if (n == null || n < minRecipeServings || n > maxRecipeServings) {
      return null;
    }
    return n;
  }

  /// Live preview: a throwaway recipe FoodItem resolved through
  /// [recipePerServing]; null when servings are invalid or a component
  /// food is missing.
  MacroTotals? get _preview {
    final servings = _servingsValue;
    if (servings == null || _components.isEmpty) return null;
    final nutrition = context.read<NutritionController>();
    final draft = FoodItem(
      id: 'preview',
      kind: foodKindRecipe,
      name: '',
      servingDesc: '',
      kcal: 0,
      proteinG: 0,
      carbsG: 0,
      fatG: 0,
      recipeServings: servings,
      components: [
        for (var i = 0; i < _components.length; i++)
          RecipeComponent(
            foodId: _components[i].foodId,
            quantityServings: _components[i].qty,
            position: i,
          ),
      ],
      createdAt: 0,
      updatedAt: 0,
    );
    return foodPerServing(draft, nutrition.foodsById);
  }

  Future<void> _pickFood(_DraftComponent component) async {
    final picked = await showFuelSheet<String>(
      context,
      const _StandardFoodPickerSheet(),
    );
    if (picked != null && mounted) {
      setState(() => component.foodId = picked);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final name = _name.text.trim();
    final servings = _servingsValue;
    if (name.isEmpty || _components.isEmpty) {
      setState(() => _error = l10n.plus_recipe_invalid);
      return;
    }
    if (servings == null) {
      setState(() => _error = l10n.plus_invalid_number);
      return;
    }
    for (final c in _components) {
      if (c.qty < 0.25 || c.qty > 100) {
        setState(() => _error = l10n.plus_recipe_component_invalid);
        return;
      }
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final nutrition = context.read<NutritionController>();
    final components = [
      for (var i = 0; i < _components.length; i++)
        RecipeComponent(
          foodId: _components[i].foodId,
          quantityServings: _components[i].qty,
          position: i,
        ),
    ];
    final editing = widget.editing;
    if (editing == null) {
      await nutrition.addFood(
        kind: foodKindRecipe,
        name: name,
        recipeServings: servings,
        components: components,
      );
    } else {
      await nutrition.updateFood(
        editing.copyWith(
          name: name,
          recipeServings: servings,
          components: components,
        ),
      );
    }
    if (!mounted) return;
    AppNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final minimal = settings.isMinimalStyle;
    final express = settings.isExpressStyle;
    final nutrition = context.watch<NutritionController>();
    final preview = _preview;

    return Scaffold(
      appBar: express
          ? expressBar()
          : AppBar(
              toolbarHeight: minimal ? 52 : null,
              title: minimal
                  ? null
                  : Text(
                      widget.editing == null
                          ? l10n.plus_recipe_title
                          : l10n.plus_food_edit,
                    ),
              leading: minimal && Navigator.of(context).canPop()
                  ? IconButton(
                      icon: const Icon(LucideIcons.arrowLeft),
                      onPressed: () => AppNavigator.pop(),
                    )
                  : null,
            ),
      body: SafeArea(
        top: false,
        child: ScrollTopFade(
          child: ListView(
            padding: context.pagePadding(20, 10, 20, 40),
            children: [
              if (minimal)
                MinimalTitle(title: l10n.plus_recipe_title)
              else if (express)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: ExpressHeadline(title: l10n.plus_recipe_title),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    l10n.plus_recipe_title,
                    style: sheetTitleStyle(context, size: 22),
                  ),
                ),

              // ---- Name -------------------------------------------------
              FuelFieldLabel(l10n.plus_food_name),
              AppTextField(controller: _name, hint: l10n.plus_food_name),
              const SizedBox(height: 16),

              // ---- Servings yield ---------------------------------------
              FuelFieldLabel(l10n.plus_recipe_servings),
              AppTextField(
                controller: _servings,
                hint: '4',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 20),

              // ---- Components --------------------------------------------
              SectionLabel(l10n.plus_recipe_components),
              for (final component in _components)
                _ComponentRow(
                  key: ValueKey(component.key),
                  component: component,
                  foodsById: nutrition.foodsById,
                  onPickFood: () => _pickFood(component),
                  onQtyChanged: (qty) {
                    if (qty != null) {
                      component.qty = qty;
                    }
                    setState(() {});
                  },
                  onRemove: () =>
                      setState(() => _components.remove(component)),
                ),
              const SizedBox(height: 10),
              if (nutrition.foods.any((f) => f.kind == foodKindStandard))
                FuelButton(
                  label: l10n.plus_recipe_add_component,
                  icon: LucideIcons.plus,
                  tonal: true,
                  onPressed: () => setState(
                    () => _components.add(
                      _DraftComponent(
                        key: _nextKey++,
                        foodId: nutrition.foods
                            .firstWhere((f) => f.kind == foodKindStandard)
                            .id,
                      ),
                    ),
                  ),
                )
              else
                Text(
                  l10n.plus_foods_empty,
                  style: sheetBodyStyle(
                    context,
                    color: context.tokens.muted,
                  ),
                ),
              const SizedBox(height: 20),

              // ---- Live per-serving preview -------------------------------
              SectionLabel(l10n.plus_recipe_preview),
              if (_components.isEmpty || preview == null)
                Text(
                  l10n.plus_recipe_empty,
                  style: sheetBodyStyle(
                    context,
                    color: context.tokens.muted,
                  ),
                )
              else
                Text(
                  nutritionTotalsLabel(l10n, preview),
                  style: sheetOptionStyle(context),
                ),

              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: sheetBodyStyle(context, color: context.tokens.danger),
                ),
              ],
              const SizedBox(height: 20),
              FuelButton(
                label: l10n.save,
                icon: LucideIcons.check,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One ingredient row: food picker + quantity field + remove.
class _ComponentRow extends StatefulWidget {
  const _ComponentRow({
    super.key,
    required this.component,
    required this.foodsById,
    required this.onPickFood,
    required this.onQtyChanged,
    required this.onRemove,
  });

  final _DraftComponent component;
  final Map<String, FoodItem> foodsById;
  final VoidCallback onPickFood;
  final ValueChanged<double?> onQtyChanged;
  final VoidCallback onRemove;

  @override
  State<_ComponentRow> createState() => _ComponentRowState();
}

class _ComponentRowState extends State<_ComponentRow> {
  late final TextEditingController _qty;

  @override
  void initState() {
    super.initState();
    _qty = TextEditingController(
      text: widget.component.qty == widget.component.qty.roundToDouble()
          ? widget.component.qty.toInt().toString()
          : widget.component.qty.toString(),
    );
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final food = widget.foodsById[widget.component.foodId];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: FuelPickField(
              icon: LucideIcons.wheat,
              label: food?.name ?? l10n.plus_recipe_components,
              value: food?.servingDesc ?? '',
              onTap: widget.onPickFood,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 76,
            child: AppTextField(
              controller: _qty,
              hint: '1',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (text) {
                final parsed = double.tryParse(
                  text.trim().replaceAll(',', '.'),
                );
                widget.onQtyChanged(parsed);
              },
            ),
          ),
          IconButton(
            tooltip: l10n.delete,
            icon: Icon(
              LucideIcons.trash2,
              size: 17,
              color: context.tokens.muted,
            ),
            visualDensity: VisualDensity.compact,
            onPressed: widget.onRemove,
          ),
        ],
      ),
    );
  }
}

/// Bottom-sheet picker listing `kind='standard'` foods only (recipes and
/// quick rows are not valid components). Pops the chosen food id.
class _StandardFoodPickerSheet extends StatelessWidget {
  const _StandardFoodPickerSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nutrition = context.watch<NutritionController>();
    final foods = nutrition.foods
        .where((f) => f.kind == foodKindStandard)
        .toList();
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
              padding: const EdgeInsets.only(left: 2, bottom: 10),
              child: Text(
                l10n.plus_recipe_components,
                style: sheetTitleStyle(context, size: 18),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.5,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final food in foods)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(food.name, style: sheetOptionStyle(context)),
                      subtitle: Text(
                        '${food.servingDesc} · '
                        '${nutritionKcalLabel(l10n, food.kcal)}',
                        style: sheetBodyStyle(
                          context,
                          size: 12,
                          color: context.tokens.muted,
                        ),
                      ),
                      onTap: () => Navigator.of(context).pop(food.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
