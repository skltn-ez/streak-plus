import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/express/express_tabs.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/widgets/view_selector.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// plus: the one segmented control for Streak+ — dispatches to the shared
/// per-style selector so every segment bar looks and animates identically:
///
/// - classic → [ViewSelector] (full-width thumb-tracked track),
/// - minimal → [MinimalSegmented],
/// - express → [ExpressTabs].
///
/// [fraction] is the live page position from a [SegmentPager]; pass it so
/// the thumb tracks the finger while swiping. [expand] defaults to true
/// (page-level segments); `expand: false` is the compact inline variant
/// for toggles inside rows and sheets — classic gets the same
/// [ViewSelector] in a content-width box, minimal shrinks
/// [MinimalSegmented], express falls back to the shared [ExpressChip]s.
class SegmentedSelector extends StatelessWidget {
  const SegmentedSelector({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.fraction,
    this.expand = true,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final double? fraction;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (settings.isExpressStyle) {
      if (!expand) {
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
      return ExpressTabs(
        labels: labels,
        index: index,
        fraction: fraction,
        onChanged: onChanged,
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
    final selector = ViewSelector(
      labels: labels,
      index: index,
      fraction: fraction,
      onChanged: onChanged,
    );
    if (expand) return selector;
    // Compact classic: ViewSelector needs bounded width for its equal
    // cells; ~72px per option fits short toggle labels (kg/lb, units).
    return SizedBox(width: labels.length * 72, child: selector);
  }
}
