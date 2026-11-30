import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/segment_pager.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
import 'package:streak/features/calendar/pages/calendar_month_page.dart'; // plus: phase-calendar
import 'package:streak/features/habits/pages/day_timeline_page.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/todos/pages/todos_page.dart';

// plus: the Plan tab merges the day timeline, the device-calendar month view
// and the to-do list as three segments inside a SegmentPager — horizontal
// swipes switch segments, the control tracks the finger, taps still work, and
// each segment keeps its state. The whole page sits inside one SafeArea so
// the child Scaffolds do not double the top inset.
// plus: phase-calendar — Calendar is always present; it shows its own
// disabled-state explainer when the feature is off. The old single-page
// fallbacks are kept: timeline shows when To-Do is off or planning is on,
// To-Do shows when enabled.
class PlanPage extends StatelessWidget {
  const PlanPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final l10n = context.l10n;

    // plus: preserve the previous fallbacks — Timeline alone when To-Do is
    // disabled, To-Do alone when planning is disabled but To-Do is on.
    final showTimeline = !settings.todosEnabled || settings.planningEnabled;
    final showTodos = settings.todosEnabled;

    final labels = <String>[
      if (showTimeline) l10n.plus_plan_timeline,
      l10n.plus_plan_calendar,
      if (showTodos) l10n.todos,
    ];
    final pages = <Widget>[
      if (showTimeline) const DayTimelinePage(),
      const CalendarMonthPage(),
      if (showTodos) const TodosPage(),
    ];
    if (pages.length == 1) return pages.first;

    return SafeArea(
      bottom: false,
      child: SegmentPager(
        children: pages,
        headerBuilder: (context, index, fraction, onSelect) {
          // plus: same shared selector as Fuel — one component everywhere.
          final selector = SegmentedSelector(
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
