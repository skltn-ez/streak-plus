import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';

/// plus: Today mini-card "Calories left" (phase-2 integration).
///
/// Shows today's [NutritionTarget.calories] minus the kcal logged today
/// (`NutritionController.dayTotals` on the stored `localDate` key). The
/// layout mirrors the Today tiles (icon + label, big value, muted note)
/// but uses [FuelCard] so it stays native in classic, express and minimal.
///
/// Honest states:
/// - no target covering today → '—' + the set-targets hint; tap opens Fuel.
/// - target set → remaining kcal, which may go negative when the day is
///   over target (never clamped silently); the note always shows
///   "consumed / target kcal" so an over-target day reads clearly.
/// - values are estimates; no completeness judgement is made for the day.
class CaloriesLeftCard extends StatelessWidget {
  const CaloriesLeftCard({super.key, this.compact = false});

  /// Slim single-row variant for the narrow Today header and the express
  /// hero — same numbers, no note line, so it adds minimal height.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = context.colors;
    final muted = context.tokens.muted;
    final target = context.watch<FuelController>().currentTarget;
    final consumed = context
        .watch<NutritionController>()
        .dayTotals(fuelDayKey(AppClock.today()))
        .kcal;

    if (compact) return _compact(context, l10n, scheme, muted, target, consumed);
    return _full(context, l10n, scheme, muted, target, consumed);
  }

  Widget _compact(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    Color muted,
    NutritionTarget? target,
    double consumed,
  ) {
    return FuelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => AppNavigator.push(const FuelPage()),
      child: Row(
        children: [
          Icon(LucideIcons.utensilsCrossed, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              target == null
                  ? l10n.plus_calories_left_no_target
                  : l10n.plus_calories_left,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (target != null) ...[
            const SizedBox(width: 8),
            Text(
              '${(target.calories - consumed).round()} ${l10n.plus_kcal}',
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
    NutritionTarget? target,
    double consumed,
  ) {
    final String value;
    final String note;
    if (target == null) {
      value = '—';
      note = l10n.plus_calories_left_no_target;
    } else {
      final remaining = target.calories - consumed;
      value = '${remaining.round()} ${l10n.plus_kcal}';
      note = '${consumed.round()} / ${target.calories} ${l10n.plus_kcal}';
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
              Icon(LucideIcons.utensilsCrossed, size: 15, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.plus_calories_left,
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
