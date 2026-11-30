/// Food kinds stored in the `plus_foods` box (Streak+ phase 2,
/// docs/plus/phase-2.md).
const foodKindStandard = 'standard';
const foodKindRecipe = 'recipe';
const foodKindQuick = 'quick';
const foodKinds = {foodKindStandard, foodKindRecipe, foodKindQuick};

/// Numeric bounds shared by the model `fromMap`s and the controller
/// mutations (phase-2 spec "Bounds"). All validators throw
/// [FormatException] so unreadable records are skipped by the store
/// readers, mirroring `WeightEntry.fromMap`.
const maxFoodNameLength = 80;
const maxServingDescLength = 40;
const maxKcalPerServing = 2000.0;
const maxMacroGrams = 500.0;
const maxServingsQuantity = 100.0;
const minRecipeServings = 1;
const maxRecipeServings = 100;

/// Trims and validates a food/meal name (1–[maxFoodNameLength] chars).
String requireFoodName(Object? value) {
  final name = (value as String? ?? '').trim();
  if (name.isEmpty || name.length > maxFoodNameLength) {
    throw const FormatException('food name out of bounds');
  }
  return name;
}

/// Validates a serving description (≤ [maxServingDescLength] chars).
String requireServingDesc(Object? value) {
  final desc = (value as String? ?? '').trim();
  if (desc.length > maxServingDescLength) {
    throw const FormatException('serving description too long');
  }
  return desc;
}

/// Per-serving kcal, 0–[maxKcalPerServing]. Missing → 0 (a 0-kcal food is
/// legitimate); out-of-range throws.
double requireKcalPerServing(Object? value) {
  final kcal = (value as num?)?.toDouble() ?? 0;
  if (!kcal.isFinite || kcal < 0 || kcal > maxKcalPerServing) {
    throw const FormatException('kcal out of bounds');
  }
  return kcal;
}

/// Per-serving macro grams, 0–[maxMacroGrams]. Missing → 0.
double requireMacroGrams(Object? value) {
  final grams = (value as num?)?.toDouble() ?? 0;
  if (!grams.isFinite || grams < 0 || grams > maxMacroGrams) {
    throw const FormatException('macro grams out of bounds');
  }
  return grams;
}

/// A servings multiplier in (0, [maxServingsQuantity]] — used for meal
/// quantities and recipe component quantities.
double requireQuantityServings(Object? value) {
  final qty = (value as num?)?.toDouble();
  if (qty == null || !qty.isFinite || qty <= 0 || qty > maxServingsQuantity) {
    throw const FormatException('quantityServings out of bounds');
  }
  return qty;
}

/// Recipe yield, integer [minRecipeServings]–[maxRecipeServings].
/// Non-integer values are rejected rather than truncated.
int requireRecipeServings(Object? value) {
  final n = value as num?;
  final servings = n?.toInt();
  if (n == null ||
      servings == null ||
      n != servings ||
      servings < minRecipeServings ||
      servings > maxRecipeServings) {
    throw const FormatException('recipeServings out of bounds');
  }
  return servings;
}

/// One component line of a recipe: [quantityServings] servings of the
/// standard food [foodId], stored at [position] in the ordered list.
///
/// JSON: `{foodId, quantityServings, position}`.
class RecipeComponent {
  const RecipeComponent({
    required this.foodId,
    required this.quantityServings,
    required this.position,
  });

  final String foodId;
  final double quantityServings;
  final int position;

  Map<String, dynamic> toMap() => {
        'foodId': foodId,
        'quantityServings': quantityServings,
        'position': position,
      };

  factory RecipeComponent.fromMap(Map<String, dynamic> map) {
    final foodId = map['foodId'];
    if (foodId is! String || foodId.isEmpty) {
      throw const FormatException('component foodId missing');
    }
    final position = (map['position'] as num?)?.toInt() ?? 0;
    if (position < 0) {
      throw const FormatException('component position out of bounds');
    }
    return RecipeComponent(
      foodId: foodId,
      quantityServings: requireQuantityServings(map['quantityServings']),
      position: position,
    );
  }
}

/// A row of the `plus_foods` box: a standard food, a recipe, or a
/// quick-add entry (Streak+ phase 2, docs/plus/phase-2.md).
///
/// For `kind='recipe'` the macro fields are stored but **ignored** —
/// per-serving values are computed on read from [components] via
/// `recipe_math.dart`, so editing a recipe never changes past meals.
/// For `kind='quick'` the macros hold the quick-add totals for one
/// serving. `carbsG` is always TOTAL carbs including fibre.
///
/// [seedKey]/[seedVersion]/[userModified] implement the seed-refresh
/// rule: a seed row may be refreshed by an app update only while
/// `userModified == false`; user foods have `seedKey == null` and are
/// never touched.
///
/// JSON: `{id, kind, name, servingDesc, kcal, proteinG, carbsG, fatG,
///   isFavourite, seedKey, seedVersion, userModified, recipeServings,
///   components, createdAt, updatedAt}` with `createdAt`/`updatedAt`
/// epoch milliseconds.
class FoodItem {
  const FoodItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.servingDesc,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.createdAt,
    required this.updatedAt,
    this.isFavourite = false,
    this.seedKey,
    this.seedVersion = 0,
    this.userModified = false,
    this.recipeServings,
    this.components,
  });

  final String id;

  /// 'standard' | 'recipe' | 'quick'.
  final String kind;

  /// Display name, already trimmed, 1–[maxFoodNameLength] chars.
  final String name;

  /// e.g. '1 cup', '1 plate', ≤ [maxServingDescLength] chars.
  final String servingDesc;

  /// Per-serving values. For recipes these are ignored (computed on read).
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;

  final bool isFavourite;

  /// Stable key of the seed definition this row came from, or null for
  /// user-created foods.
  final String? seedKey;

  /// Seed data version last applied to this row.
  final int seedVersion;

  /// True once the user edited a seed food; blocks seed refreshes.
  final bool userModified;

  /// Recipe yield in servings — `kind='recipe'` only, 1–100.
  final int? recipeServings;

  /// Ordered recipe components — `kind='recipe'` only. Component foods
  /// must be `kind='standard'` (enforced by the controller; nested
  /// recipes and quick foods are not allowed as components).
  final List<RecipeComponent>? components;

  /// Epoch milliseconds.
  final int createdAt;
  final int updatedAt;

  bool get isRecipe => kind == foodKindRecipe;
  bool get isPickable => kind == foodKindStandard || kind == foodKindRecipe;

  FoodItem copyWith({
    String? kind,
    String? name,
    String? servingDesc,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    bool? isFavourite,
    String? seedKey,
    int? seedVersion,
    bool? userModified,
    int? recipeServings,
    List<RecipeComponent>? components,
    int? updatedAt,
    bool clearSeedKey = false,
    bool clearRecipe = false,
  }) =>
      FoodItem(
        id: id,
        kind: kind ?? this.kind,
        name: name ?? this.name,
        servingDesc: servingDesc ?? this.servingDesc,
        kcal: kcal ?? this.kcal,
        proteinG: proteinG ?? this.proteinG,
        carbsG: carbsG ?? this.carbsG,
        fatG: fatG ?? this.fatG,
        isFavourite: isFavourite ?? this.isFavourite,
        seedKey: clearSeedKey ? null : (seedKey ?? this.seedKey),
        seedVersion: seedVersion ?? this.seedVersion,
        userModified: userModified ?? this.userModified,
        recipeServings: clearRecipe ? null : (recipeServings ?? this.recipeServings),
        components: clearRecipe ? null : (components ?? this.components),
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind,
        'name': name,
        'servingDesc': servingDesc,
        'kcal': kcal,
        'proteinG': proteinG,
        'carbsG': carbsG,
        'fatG': fatG,
        'isFavourite': isFavourite,
        'seedKey': seedKey,
        'seedVersion': seedVersion,
        'userModified': userModified,
        'recipeServings': recipeServings,
        'components': components?.map((c) => c.toMap()).toList(),
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  /// Tolerant parser in the `WeightEntry` style: throws [FormatException]
  /// on malformed data so `LocalStore` readers skip the record.
  factory FoodItem.fromMap(Map<String, dynamic> map) {
    final kind = map['kind'];
    if (kind is! String || !foodKinds.contains(kind)) {
      throw const FormatException('food kind missing or unknown');
    }
    final isRecipe = kind == foodKindRecipe;
    final rawComponents = map['components'];
    List<RecipeComponent>? components;
    if (isRecipe) {
      if (rawComponents is! List) {
        throw const FormatException('recipe components missing');
      }
      components = [
        for (final raw in rawComponents)
          RecipeComponent.fromMap(Map<String, dynamic>.from(raw as Map)),
      ]..sort((a, b) => a.position.compareTo(b.position));
    } else if (rawComponents != null) {
      throw const FormatException('components on a non-recipe food');
    }
    final rawServings = map['recipeServings'];
    int? recipeServings;
    if (isRecipe) {
      recipeServings = requireRecipeServings(rawServings);
    } else if (rawServings != null) {
      throw const FormatException('recipeServings on a non-recipe food');
    }
    return FoodItem(
      id: map['id'] as String,
      kind: kind,
      name: requireFoodName(map['name']),
      servingDesc: requireServingDesc(map['servingDesc']),
      kcal: requireKcalPerServing(map['kcal']),
      proteinG: requireMacroGrams(map['proteinG']),
      carbsG: requireMacroGrams(map['carbsG']),
      fatG: requireMacroGrams(map['fatG']),
      isFavourite: map['isFavourite'] == true,
      seedKey: map['seedKey'] as String?,
      seedVersion: (map['seedVersion'] as num?)?.toInt() ?? 0,
      userModified: map['userModified'] == true,
      recipeServings: recipeServings,
      components: components,
      createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
