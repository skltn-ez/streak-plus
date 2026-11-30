import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/widgets/segment_pager.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
// plus: phase 4 coach — ✨ sheet button next to the segment selector.
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/fuel/pages/goals_page.dart';
// plus: phase 2 nutrition segment
import 'package:streak/features/fuel/pages/nutrition_page.dart';
import 'package:streak/features/fuel/pages/weight_page.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// Fuel tab shell (Streak+ phase 1+2): a slim segment bar switching between
/// the implemented segments — Nutrition, Weight and Goals — inside a
/// SegmentPager so horizontal swipes switch segments too. Later phases
/// append more segments to [segments]; keep the bar and pages generic.
class FuelPage extends StatelessWidget {
  const FuelPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final minimal = settings.isMinimalStyle;
    final express = settings.isExpressStyle;

    // plus: phase 2 — Nutrition is the first segment (Nutrition · Weight ·
    // Goals); page 0 therefore opens Nutrition.
    final segments = [
      l10n.plus_nutrition_segment,
      l10n.plus_fuel_weight_segment,
      l10n.plus_fuel_goals_segment,
    ];
    // plus: phase 4 coach — sheet origin keys mirror the segment order.
    const screens = ['fuel_nutrition', 'fuel_weight', 'fuel_goals'];
    final bodies = [
      const NutritionPage(),
      const WeightPage(),
      const GoalsPage(),
    ];

    final safe = context.safeInsets;
    final body = SegmentPager(
      children: bodies,
      headerBuilder: (context, index, fraction, onSelect) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (minimal || express)
            Padding(
              padding: EdgeInsets.fromLTRB(
                20 + safe.left,
                minimal ? 14 : 4,
                20 + safe.right,
                0,
              ),
              child: minimal
                  ? MinimalTitle(title: l10n.plus_fuel)
                  : ExpressHeadline(title: l10n.plus_fuel),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              20 + safe.left,
              2,
              20 + safe.right,
              12,
            ),
            // plus: same shared selector as PlanPage — Fuel and Plan look
            // and animate identically inside the SegmentPager. The ✨
            // coach button rides beside it and knows the active segment.
            child: Row(
              children: [
                Expanded(
                  child: SegmentedSelector(
                    labels: segments,
                    index: index,
                    fraction: fraction,
                    onChanged: onSelect,
                  ),
                ),
                const SizedBox(width: 8),
                CoachSheetButton(screen: screens[index]),
              ],
            ),
          ),
        ],
      ),
    );

    if (express) {
      return Scaffold(
        appBar: expressBar(),
        body: SafeArea(top: false, child: body),
      );
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: minimal ? 52 : null,
        title: minimal ? null : Text(l10n.plus_fuel),
        leading: minimal && Navigator.of(context).canPop()
            ? IconButton(
                icon: const Icon(LucideIcons.arrowLeft),
                onPressed: () => AppNavigator.pop(),
              )
            : null,
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}
