import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Preset wallet categories (Streak+ phase 3, docs/plus/phase-3.md §1).
///
/// Presets are code constants — 12 expense + 4 income. Users can rename,
/// hide and reorder them via [WalletCategoryPref] rows in the
/// `plus_wallet_cat_prefs` box, but never delete them; a hidden category
/// stays resolvable for transactions logged while it was visible.

/// Preset metadata: stable id, Lucide icon and which side of the ledger
/// the category belongs to. Display labels are resolved from the
/// `plus_wallet_cat_<id>` l10n keys by the controller.
class WalletCategoryPreset {
  const WalletCategoryPreset({
    required this.id,
    required this.icon,
    required this.isIncome,
  });

  final String id;
  final IconData icon;
  final bool isIncome;
}

/// The 16 preset categories in spec order: expenses first, then income.
/// [WalletCategoryPreset] order inside each group is the default `order`.
const walletCategoryPresets = <WalletCategoryPreset>[
  WalletCategoryPreset(id: 'food', icon: LucideIcons.utensils, isIncome: false),
  WalletCategoryPreset(
      id: 'groceries', icon: LucideIcons.shoppingCart, isIncome: false),
  WalletCategoryPreset(id: 'transport', icon: LucideIcons.bus, isIncome: false),
  WalletCategoryPreset(id: 'rent', icon: LucideIcons.home, isIncome: false),
  WalletCategoryPreset(id: 'bills', icon: LucideIcons.receipt, isIncome: false),
  WalletCategoryPreset(
      id: 'mobile_internet', icon: LucideIcons.smartphone, isIncome: false),
  WalletCategoryPreset(
      id: 'shopping', icon: LucideIcons.shoppingBag, isIncome: false),
  WalletCategoryPreset(id: 'health', icon: LucideIcons.heartPulse, isIncome: false),
  WalletCategoryPreset(
      id: 'education', icon: LucideIcons.graduationCap, isIncome: false),
  WalletCategoryPreset(
      id: 'entertainment', icon: LucideIcons.clapperboard, isIncome: false),
  WalletCategoryPreset(id: 'family_gifts', icon: LucideIcons.gift, isIncome: false),
  WalletCategoryPreset(id: 'other', icon: LucideIcons.shapes, isIncome: false),
  WalletCategoryPreset(id: 'salary', icon: LucideIcons.banknote, isIncome: true),
  WalletCategoryPreset(id: 'freelance', icon: LucideIcons.laptop, isIncome: true),
  WalletCategoryPreset(id: 'gift_in', icon: LucideIcons.gift, isIncome: true),
  WalletCategoryPreset(id: 'other_in', icon: LucideIcons.shapes, isIncome: true),
];

/// Preset lookup by id, or null for unknown ids.
WalletCategoryPreset? walletPresetById(String id) {
  for (final preset in walletCategoryPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

/// Bound for a user-supplied category label override.
const maxWalletCategoryLabelLength = 80;

/// A resolved category as the UI consumes it: preset icon plus the
/// effective display [label] (user override wins over the localized
/// preset label) and the effective [hidden]/[order] prefs.
class WalletCategory {
  const WalletCategory({
    required this.id,
    required this.icon,
    required this.label,
    required this.isIncome,
    required this.hidden,
    required this.order,
  });

  final String id;
  final IconData icon;

  /// Resolved display label — already localized or the user's override.
  final String label;
  final bool isIncome;
  final bool hidden;
  final int order;
}

/// One row of the `plus_wallet_cat_prefs` box, keyed by category id:
/// `{id, labelOverride, hidden, order, updatedAt}`. A missing field
/// falls back to the preset default (no override, visible, preset order).
class WalletCategoryPref {
  const WalletCategoryPref({
    required this.id,
    this.labelOverride,
    this.hidden = false,
    this.order,
    this.updatedAt = 0,
  });

  /// The preset category id this pref applies to.
  final String id;

  /// User rename; null/empty → preset label.
  final String? labelOverride;
  final bool hidden;

  /// Explicit sort position; null → the preset's default index.
  final int? order;

  /// Epoch milliseconds — folder sync picks the newer row per id.
  final int updatedAt;

  WalletCategoryPref copyWith({
    String? labelOverride,
    bool? hidden,
    int? order,
    bool clearLabelOverride = false,
    bool clearOrder = false,
    int? updatedAt,
  }) =>
      WalletCategoryPref(
        id: id,
        labelOverride:
            clearLabelOverride ? null : (labelOverride ?? this.labelOverride),
        hidden: hidden ?? this.hidden,
        order: clearOrder ? null : (order ?? this.order),
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'labelOverride': labelOverride,
        'hidden': hidden,
        'order': order,
        'updatedAt': updatedAt,
      };

  /// Tolerant parser: throws [FormatException] on malformed data so
  /// `LocalStore` readers skip the record.
  factory WalletCategoryPref.fromMap(Map<String, dynamic> map) {
    final id = map['id'];
    if (id is! String || walletPresetById(id) == null) {
      throw const FormatException('wallet category pref id missing');
    }
    final override = map['labelOverride'];
    if (override != null &&
        (override is! String ||
            override.trim().isEmpty ||
            override.trim().length > maxWalletCategoryLabelLength)) {
      throw const FormatException('wallet category label out of bounds');
    }
    final order = map['order'];
    if (order != null && (order is! num || order != order.toInt())) {
      throw const FormatException('wallet category order out of bounds');
    }
    return WalletCategoryPref(
      id: id,
      labelOverride: (override as String?)?.trim(),
      hidden: map['hidden'] == true,
      order: order?.toInt(),
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
