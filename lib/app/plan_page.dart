import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/express/express_tabs.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/features/habits/pages/day_timeline_page.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/settings/widgets/settings_rows.dart';
import 'package:streak/features/todos/pages/todos_page.dart';

// plus: the Plan tab merges the day timeline and the to-do list as two
// segments; the segment choice lives only in memory.
class PlanPage extends StatefulWidget {
  const PlanPage({super.key});

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  int _segment = 0;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (!settings.todosEnabled) return const DayTimelinePage();
    if (!settings.planningEnabled) return const TodosPage();

    final labels = [context.l10n.plus_plan_timeline, context.l10n.todos];
    void pick(int index) => setState(() => _segment = index);
    final selector = settings.isExpressStyle
        ? ExpressTabs(labels: labels, index: _segment, onChanged: pick)
        : settings.isMinimalStyle
        ? MinimalSegmented(
            options: labels,
            index: _segment,
            onChanged: pick,
            expand: true,
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: Segmented(
              options: labels,
              index: _segment,
              onChanged: pick,
            ),
          );

    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Container(
            color: Theme.of(context).scaffoldBackgroundColor,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: selector,
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _segment,
            children: const [DayTimelinePage(), TodosPage()],
          ),
        ),
      ],
    );
  }
}
