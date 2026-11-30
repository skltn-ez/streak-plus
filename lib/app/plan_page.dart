import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/express/express_tabs.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/widgets/segment_pager.dart';
import 'package:streak/core/widgets/view_selector.dart';
import 'package:streak/features/habits/pages/day_timeline_page.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/todos/pages/todos_page.dart';

// plus: the Plan tab merges the day timeline and the to-do list as two
// segments inside a SegmentPager — horizontal swipes switch segments, the
// control tracks the finger, taps still work, and each segment keeps its
// state. The whole page sits inside one SafeArea so the child Scaffolds do
// not double the top inset.
class PlanPage extends StatelessWidget {
  const PlanPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (!settings.todosEnabled) return const DayTimelinePage();
    if (!settings.planningEnabled) return const TodosPage();

    final l10n = context.l10n;
    return SafeArea(
      bottom: false,
      child: SegmentPager(
        children: const [DayTimelinePage(), TodosPage()],
        headerBuilder: (context, index, fraction, onSelect) {
          final labels = [l10n.plus_plan_timeline, l10n.todos];
          final selector = settings.isExpressStyle
              ? ExpressTabs(
                  labels: labels,
                  index: index,
                  fraction: fraction,
                  onChanged: onSelect,
                )
              : settings.isMinimalStyle
              ? MinimalSegmented(
                  options: labels,
                  index: index,
                  fraction: fraction,
                  onChanged: onSelect,
                  expand: true,
                )
              : ViewSelector(
                  labels: labels,
                  index: index,
                  fraction: fraction,
                  onChanged: onSelect,
                );
          return Container(
            color: Theme.of(context).scaffoldBackgroundColor,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: selector,
          );
        },
      ),
    );
  }
}
