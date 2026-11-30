import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_theme.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/core/express/express_tabs.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/metabolism.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_stats.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// Shared building blocks for the Streak+ Fuel pages (phase 1).
///
/// Every widget here branches on the active app style (classic / minimal /
/// express) and reuses the upstream kits — no new colour or size constants.

// ---------------------------------------------------------------------------
// Style-aware primitives
// ---------------------------------------------------------------------------

/// Slim segmented control. [labels] are shown as-is; [index] is the selected
/// segment; [onChanged] receives the tapped index. Later phases append more
/// segments to the Fuel shell by extending the label list.
class FuelSegmentBar extends StatelessWidget {
  const FuelSegmentBar({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.expand = false,
    // plus: live page position from a SegmentPager (minimal track only —
    // the classic cells and express chips highlight per index).
    this.fraction,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final double? fraction;

  /// Stretch cells to fill the available width (page-level segments).
  /// When false the bar sizes to its content (inline toggles like kg/lb).
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (settings.isExpressStyle) {
      return ExpressChipBar(
        children: [
          for (var i = 0; i < labels.length; i++)
            ExpressChip(
              label: labels[i],
              active: i == index,
              onTap: () => onChanged(i),
            ),
        ],
      );
    }
    if (settings.isMinimalStyle) {
      return MinimalSegmented(
        options: labels,
        index: index,
        onChanged: onChanged,
        expand: expand,
        fraction: fraction,
      );
    }
    return _ClassicSegmentBar(
      labels: labels,
      index: index,
      onChanged: onChanged,
      expand: expand,
    );
  }
}

class _ClassicSegmentBar extends StatelessWidget {
  const _ClassicSegmentBar({
    required this.labels,
    required this.index,
    required this.onChanged,
    required this.expand,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final cells = [
      for (var i = 0; i < labels.length; i++) _cell(context, scheme, i),
    ];
    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: expand
          ? Row(children: [for (final c in cells) Expanded(child: c)])
          : Row(mainAxisSize: MainAxisSize.min, children: cells),
    );
  }

  Widget _cell(BuildContext context, ColorScheme scheme, int i) {
    final selected = i == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          labels[i],
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? scheme.onPrimary : context.tokens.muted,
          ),
        ),
      ),
    );
  }
}

/// Card surface that matches the active style: ExpressCard, MinimalCard or a
/// classic themed card.
class FuelCard extends StatelessWidget {
  const FuelCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.margin,
  });

  final Widget child;
  final EdgeInsets? padding;
  final VoidCallback? onTap;
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (settings.isExpressStyle) {
      return ExpressCard(
        padding: padding ?? const EdgeInsets.all(16),
        onTap: onTap,
        child: child,
      );
    }
    if (settings.isMinimalStyle) {
      return MinimalCard(
        padding: padding ?? const EdgeInsets.all(16),
        onTap: onTap,
        child: child,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final body = Container(
      margin: margin ?? EdgeInsets.zero,
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(20),
        border: Border.fromBorderSide(AppTheme.cardEdge(dark)),
        boxShadow: [
          if (!dark)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: body),
    );
  }
}

/// Primary action button matching the active style.
class FuelButton extends StatelessWidget {
  const FuelButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = true,
    this.tonal = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (settings.isExpressStyle) {
      return ExpressButton(
        label: label,
        onPressed: onPressed,
        icon: icon,
        expand: expand,
        // plus: tinted = primaryContainer/onPrimaryContainer (≥4.5:1).
        tone: tonal ? ExpressTone.tinted : ExpressTone.filled,
      );
    }
    final scheme = context.colors;
    return SizedBox(
      height: 50,
      width: expand ? double.infinity : null,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          // plus: container pair keeps ≥4.5:1 for any accent colour.
          backgroundColor: tonal ? scheme.primaryContainer : null,
          foregroundColor: tonal ? scheme.onPrimaryContainer : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sheetActionStyle(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tappable labelled field used inside sheets (date pickers, selectors).
class FuelPickField extends StatelessWidget {
  const FuelPickField({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: context.colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(icon, size: 19, color: context.tokens.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: sheetLabelStyle(context)),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetOptionStyle(context),
                    ),
                  ],
                ),
              ),
              Icon(
                LucideIcons.chevronDown,
                size: 18,
                color: context.tokens.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wraps sheet content: safe-area bottom padding + keyboard insets.
Future<T?> showFuelSheet<T>(BuildContext context, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: SafeArea(top: false, child: child),
    ),
  );
}

/// Standard sheet scaffold: optional title + scrollable body + save button.
class FuelSheetScaffold extends StatelessWidget {
  const FuelSheetScaffold({
    super.key,
    required this.title,
    required this.children,
    required this.saveLabel,
    required this.onSave,
    this.icon,
    this.header,
  });

  final String title;
  final List<Widget> children;
  final String saveLabel;
  final VoidCallback onSave;
  final IconData? icon;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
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
            padding: const EdgeInsets.only(left: 2, bottom: 16),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: context.colors.primary),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(title, style: sheetTitleStyle(context, size: 18)),
                ),
              ],
            ),
          ),
          if (header != null) ...[header!, const SizedBox(height: 14)],
          ...children,
          const SizedBox(height: 20),
          FuelButton(
            label: saveLabel,
            icon: LucideIcons.check,
            onPressed: onSave,
          ),
        ],
      ),
    );
  }
}

/// Small capitalised-ish section heading inside cards.
class FuelFieldLabel extends StatelessWidget {
  const FuelFieldLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(text, style: sheetLabelStyle(context))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Formatting / parsing helpers
// ---------------------------------------------------------------------------

/// 'kg' | 'lb' suffix for weight display.
String fuelUnitLabel(BuildContext context, String unit) =>
    unit == PlusProfile.weightUnitLb
    ? context.l10n.plus_weight_lb
    : context.l10n.plus_weight_kg;

/// Display string for a stored kilogram value, e.g. "72.4 kg" / "159.5 lb".
String fuelWeightText(double kg, String unit, AppLocalizations l10n) {
  final shown = unit == PlusProfile.weightUnitLb ? kgToLb(kg) : kg;
  final rounded = roundForDisplay(shown);
  final value = rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
  return '$value ${unit == PlusProfile.weightUnitLb ? l10n.plus_weight_lb : l10n.plus_weight_kg}';
}

/// Parses user input in [unit] ('kg'|'lb') and returns kilograms, or null when
/// invalid. Accepts both '.' and ',' decimals; valid range is 20–500 kg
/// (converted first when the input is in lb).
double? fuelKgFromInput(String text, String unit) {
  final normalized = text.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  final value = double.tryParse(normalized);
  if (value == null || !value.isFinite || value <= 0) return null;
  final kg = unit == PlusProfile.weightUnitLb ? lbToKg(value) : value;
  if (kg < 20 || kg > 500) return null;
  return kg;
}

/// Inverse of [fuelKgFromInput] for prefilling editors.
String fuelWeightInput(double kg, String unit) {
  final shown = unit == PlusProfile.weightUnitLb ? kgToLb(kg) : kg;
  final rounded = roundForDisplay(shown);
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
}

/// 'YYYY-MM-DD' → locale short date for lists and pickers.
String fuelDayText(String key, String locale) {
  try {
    return DateFormat.yMMMd(locale).format(fuelDayDate(key));
  } catch (_) {
    return key;
  }
}

/// Same, with the weekday for weigh-in lists: "Mon, 5 May".
String fuelDayTextWithWeekday(String key, String locale) {
  try {
    return DateFormat('EEE, d MMM', locale).format(fuelDayDate(key));
  } catch (_) {
    return key;
  }
}

String fuelSexLabel(BuildContext context, String? sex) {
  final l10n = context.l10n;
  return switch (sex) {
    PlusProfile.sexMale => l10n.plus_sex_male,
    PlusProfile.sexFemale => l10n.plus_sex_female,
    _ => '',
  };
}

String fuelActivityLabel(BuildContext context, String? key) {
  final l10n = context.l10n;
  return switch (key) {
    PlusProfile.activitySedentary => l10n.plus_activity_sedentary,
    PlusProfile.activityLight => l10n.plus_activity_light,
    PlusProfile.activityModerate => l10n.plus_activity_moderate,
    PlusProfile.activityVery => l10n.plus_activity_very,
    PlusProfile.activityExtra => l10n.plus_activity_extra,
    _ => '',
  };
}

/// Whole-year age for a 'YYYY-MM-DD' birth date, or null.
int? fuelAge(String? birthDate) {
  if (birthDate == null) return null;
  final birth = DateTime.tryParse(birthDate);
  if (birth == null) return null;
  return ageOn(birth);
}
