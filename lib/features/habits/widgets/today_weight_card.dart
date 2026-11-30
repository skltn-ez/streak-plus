import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';

/// plus: Today mini-card "Weight" (phase-3 2x2 grid, spec §4).
///
/// Shows the latest weigh-in from [FuelController.latestWeight] in the
/// profile's unit ([FuelController.weightUnit]). The layout mirrors
/// [CaloriesLeftCard]: icon + label, big value, muted note, [FuelCard]
/// surface so it stays native in classic, express and minimal.
///
/// Honest states:
/// - no weigh-ins → '—' + the empty hint; tap opens Fuel.
/// - weigh-in logged → weight text + the weigh-in's stored localDate.
class TodayWeightCard extends StatelessWidget {
  const TodayWeightCard({super.key, this.compact = false});

  /// Slim single-row variant for the narrow Today header and the express
  /// hero — same numbers, no note line.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = context.colors;
    final muted = context.tokens.muted;
    final fuel = context.watch<FuelController>();
    final entry = fuel.latestWeight;
    final unit = fuel.weightUnit;

    if (compact) {
      return _compact(context, l10n, scheme, muted, entry, unit);
    }
    return _full(context, l10n, scheme, muted, entry, unit);
  }

  Widget _compact(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    Color muted,
    WeightEntry? entry,
    String unit,
  ) {
    return FuelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => AppNavigator.push(const FuelPage()),
      child: Row(
        children: [
          Icon(LucideIcons.scale, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              entry == null ? l10n.plus_weight_empty_title : l10n.plus_weight_value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (entry != null) ...[
            const SizedBox(width: 8),
            Text(
              fuelWeightText(entry.weightKg, unit, l10n),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _full(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    Color muted,
    WeightEntry? entry,
    String unit,
  ) {
    final String value;
    final String note;
    if (entry == null) {
      value = '—';
      note = l10n.plus_weight_empty_title;
    } else {
      value = fuelWeightText(entry.weightKg, unit, l10n);
      note = fuelDayText(
        entry.localDate,
        Localizations.localeOf(context).toString(),
      );
    }

    return FuelCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      onTap: () => AppNavigator.push(const FuelPage()),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.scale, size: 15, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.plus_weight_value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
