import 'dart:async';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/widgets/add_fab.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/calendar/pages/calendar_settings_page.dart';
import 'package:streak/features/calendar/pages/event_editor_page.dart';
import 'package:streak/features/calendar/pages/timetable_page.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';
import 'package:streak/features/calendar/widgets/event_tile.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/habits/data/day_plan.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/habits/state/habits_controller.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/settings/widgets/minimal_settings_widgets.dart';

/// Plan → Calendar segment (phase-calendar): a month grid of device-calendar
/// events with calendar-coloured dots; tapping a day opens a sheet with the
/// day's events and habits. The FAB and the toolbar's calendar icon open the
/// event editor / class timetable.
///
/// When the feature is off (or the controller is absent in isolated tests)
/// the page shows an explainer that links to the settings page instead of a
/// crash.
class CalendarMonthPage extends StatefulWidget {
  const CalendarMonthPage({super.key});

  @override
  State<CalendarMonthPage> createState() => _CalendarMonthPageState();
}

class _CalendarMonthPageState extends State<CalendarMonthPage> {
  late DateTime _month = DateTime(AppClock.today().year, AppClock.today().month);
  // plus: enabling the feature while this segment is alive must trigger the
  // first load — initState alone misses that transition.
  bool? _lastEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureEvents());
  }

  void _maybeEnsureForEnabled(bool enabled) {
    if (enabled == _lastEnabled) return;
    _lastEnabled = enabled;
    if (enabled) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _ensureEvents());
    }
  }

  /// Loads the events overlapping the visible month (plus the leading/trailing
  /// grid days). The controller caches per range; failures surface via
  /// [CalendarController.eventsError].
  void _ensureEvents() {
    final controller = context.read<CalendarController?>();
    if (controller == null || !controller.enabled) return;
    final settings = context.read<SettingsController>();
    final first = DateTime(_month.year, _month.month, 1);
    final last = DateTime(_month.year, _month.month + 1, 0);
    final start = first.startOfWeek(settings.weekStart);
    final end = last.addDays(8 - ((last.weekday - settings.weekStart + 7) % 7) - 1)
        .addDays(1);
    unawaited(() async {
      try {
        // plus: cold starts persist `enabled` but not the permission
        // tier — probe the OS once before trusting it, or the grid
        // never appears after a restart.
        await controller.ensureProbed();
        await controller.loadEvents(start, end);
      } catch (_) {
        // eventsError covers UI feedback; never crash the grid.
      }
    }());
  }

  void _shiftMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
    });
    _ensureEvents();
  }

  void _goToday() {
    final today = AppClock.today();
    setState(() {
      _month = DateTime(today.year, today.month);
    });
    _ensureEvents();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<SettingsController>();
    final controller = context.watch<CalendarController?>();
    final l10n = context.l10n;
    final style = context.read<SettingsController>();

    // plus: `cal?.enabled` (not `!= null &&`) so [cal] stays nullable for
    // the absent-controller states below.
    final cal = controller;
    final enabled = cal?.enabled ?? false;
    _maybeEnsureForEnabled(enabled);
    final Widget body;
    if (cal == null ||
        !cal.enabled ||
        cal.permission != CalendarPermissionStatus.granted) {
      body = _StateCard(controller: cal);
    } else if (cal.noneSelected) {
      // plus: an empty allowlist is "show none" — say so instead of an
      // unexplained empty month.
      body = const _NoCalendarsCard();
    } else if (cal.eventsError != null) {
      body = _ErrorCard(controller: cal, onRetry: _ensureEvents);
    } else {
      body = _MonthGrid(
        month: _month,
        controller: cal,
        onDay: (day) => _showDay(context, cal, day),
      );
    }
    final children = <Widget>[
      _MonthToolbar(
        month: _month,
        onPrev: () => _shiftMonth(-1),
        onNext: () => _shiftMonth(1),
        onToday: _goToday,
        onTimetable: () => AppNavigator.push(const TimetablePage()),
      ),
      const SizedBox(height: 8),
      body,
    ];

    if (style.isExpressStyle) {
      return ExpressScaffold(
        title: l10n.plus_calendar_title,
        floatingActionButton: enabled
            ? AddFab(
                icon: LucideIcons.calendarPlus,
                label: l10n.plus_cal_new_event,
                onPressed: () => _openEventEditor(context),
              )
            : null,
        children: children,
      );
    }
    if (style.isMinimalStyle) {
      return MinimalPage(
        title: l10n.plus_calendar_title,
        children: children,
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.plus_calendar_title)),
      floatingActionButton: enabled
          ? AddFab(
              icon: LucideIcons.calendarPlus,
              label: l10n.plus_cal_new_event,
              onPressed: () => _openEventEditor(context),
            )
          : null,
      body: ListView(
        padding: context.pagePadding(16, 4, 16, 24),
        children: children,
      ),
    );
  }

  void _openEventEditor(BuildContext context, {Event? event, DateTime? day}) {
    AppNavigator.push(
      EventEditorPage(event: event, initialDate: day ?? AppClock.today()),
    );
  }

  void _showDay(BuildContext context, CalendarController controller, DateTime day) {
    final events = controller.eventsOn(day).toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final habits = _habitsOn(context, day);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: _DaySheet(
            day: day,
            events: events,
            habits: habits,
            controller: controller,
            onNewEvent: () {
              Navigator.of(sheetContext).pop();
              _openEventEditor(context, day: day);
            },
            onEvent: (event) {
              Navigator.of(sheetContext).pop();
              _openEventEditor(context, event: event);
            },
          ),
        ),
      ),
    );
  }

  /// Due habit names for [day] — the same DayPlan source DayTimelinePage
  /// uses (planHabits / hideTracking filters applied).
  List<String> _habitsOn(BuildContext context, DateTime day) {
    final habitsController = context.read<HabitsController?>();
    if (habitsController == null) return const [];
    final settings = context.read<SettingsController>();
    final habits = settings.planHabits
        ? habitsController.habits
            .where((h) => !(settings.hideTracking && h.tracking))
            .toList()
        : const <Habit>[];
    final plan = DayPlan.of(habits, day);
    return [
      for (final slot in plan.slots)
        if (slot.habit != null) slot.habit!.name,
      for (final habit in plan.anytime) habit.name,
    ];
  }
}

// ---------------------------------------------------------------------------
// Toolbar: month title + prev/next/today + timetable shortcut
// ---------------------------------------------------------------------------

class _MonthToolbar extends StatelessWidget {
  const _MonthToolbar({
    required this.month,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
    required this.onTimetable,
  });

  final DateTime month;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onToday;
  final VoidCallback onTimetable;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final express = context.watch<SettingsController>().isExpressStyle;
    final minimal = context.read<SettingsController>().isMinimalStyle;

    Widget iconButton(IconData icon, String? tooltip, VoidCallback onTap) {
      if (express) {
        return ExpressIconButton(icon: icon, tooltip: tooltip, onPressed: onTap);
      }
      if (minimal) {
        return IconButton(
          tooltip: tooltip,
          icon: Icon(icon),
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
        );
      }
      return IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
      );
    }

    return Row(
      children: [
        iconButton(LucideIcons.chevronLeft, null, onPrev),
        Expanded(
          child: Text(
            DateFormat.yMMMM(locale).format(month),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sheetHeadingStyle(context, size: 17),
          ),
        ),
        iconButton(LucideIcons.chevronRight, null, onNext),
        const SizedBox(width: 4),
        iconButton(LucideIcons.calendarCheck, l10n.today, onToday),
        const SizedBox(width: 4),
        iconButton(LucideIcons.graduationCap, l10n.plus_calendar_timetable, onTimetable),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Month grid
// ---------------------------------------------------------------------------

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.controller,
    required this.onDay,
  });

  final DateTime month;
  final CalendarController controller;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final weekStart = settings.weekStart;
    final locale = Localizations.localeOf(context).toString();
    final today = AppClock.today();

    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = (first.weekday - weekStart + 7) % 7;
    final total = leading + daysInMonth;
    final rows = (total / 7).ceil();

    // Reference week for weekday header labels (2024-01-01 was a Monday).
    final headers = [
      for (var i = 0; i < 7; i++)
        DateFormat.E(locale).format(DateTime(2024, 1, 1 + ((weekStart - 1 + i) % 7))),
    ];

    return Column(
      children: [
        Row(
          children: [
            for (final label in headers)
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: sheetLabelStyle(context, size: 11.5),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 58,
          ),
          itemCount: rows * 7,
          itemBuilder: (context, index) {
            final dayIndex = index - leading + 1;
            if (dayIndex < 1 || dayIndex > daysInMonth) {
              return const SizedBox.shrink();
            }
            final day = DateTime(month.year, month.month, dayIndex);
            final events = controller.eventsOn(day);
            return _DayCell(
              day: day,
              isToday: day.isSameDay(today),
              events: events,
              calendars: controller.calendars,
              onTap: () => onDay(day),
            );
          },
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isToday,
    required this.events,
    required this.calendars,
    required this.onTap,
  });

  final DateTime day;
  final bool isToday;
  final List<Event> events;
  final List<Calendar> calendars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final dots = events.take(3).toList();

    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: isToday ? scheme.primary : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                    color: isToday ? scheme.onPrimary : scheme.onSurface,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 6,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final event in dots)
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: eventAccentColor(context, calendars, event),
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Day bottom sheet: events + habits + new-event action
// ---------------------------------------------------------------------------

class _DaySheet extends StatelessWidget {
  const _DaySheet({
    required this.day,
    required this.events,
    required this.habits,
    required this.controller,
    required this.onNewEvent,
    required this.onEvent,
  });

  final DateTime day;
  final List<Event> events;
  final List<String> habits;
  final CalendarController controller;
  final VoidCallback onNewEvent;
  final ValueChanged<Event> onEvent;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 14 + context.bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            DateFormat.yMMMMEEEEd(locale).format(day),
            style: sheetTitleStyle(context, size: 18),
          ),
          const SizedBox(height: 14),
          if (events.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.plus_cal_no_events,
                style: sheetBodyStyle(context, color: context.tokens.muted),
              ),
            )
          else
            for (final event in events) ...[
              CalendarEventTile(
                event: event,
                color: eventAccentColor(context, controller.calendars, event),
                onTap: () => onEvent(event),
              ),
              const SizedBox(height: 8),
            ],
          if (habits.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionLabel(l10n.plus_cal_day_habits),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in habits)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: context.colors.surfaceContainerHighest.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(name, style: sheetOptionStyle(context, size: 13.5)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          FuelButton(
            label: l10n.plus_cal_new_event,
            icon: LucideIcons.calendarPlus,
            onPressed: onNewEvent,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Disabled / permission / error states
// ---------------------------------------------------------------------------

class _StateCard extends StatelessWidget {
  const _StateCard({required this.controller});

  final CalendarController? controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final enabled = controller?.enabled ?? false;
    final granted = controller != null &&
        controller!.permission == CalendarPermissionStatus.granted;

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.calendarDays,
                size: 20,
                color: context.tokens.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  enabled && !granted
                      ? l10n.plus_calendar_permission_needed
                      : l10n.plus_calendar_enable_sub,
                  style: sheetOptionStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FuelButton(
            label: enabled && !granted ? l10n.plus_cal_retry : l10n.plus_calendar_row,
            icon: enabled && !granted ? LucideIcons.refreshCw : LucideIcons.settings2,
            tonal: true,
            onPressed: () async {
              if (controller == null) {
                await AppNavigator.push(const CalendarSettingsPage());
              } else if (enabled && !granted) {
                // plus: re-check the OS state first — a grant made in
                // system settings must clear this card without a restart.
                await controller!.retryAccess();
              } else {
                await AppNavigator.push(const CalendarSettingsPage());
              }
            },
          ),
        ],
      ),
    );
  }
}

/// plus: the "show events from" allowlist is empty — every calendar is
/// unticked, so nothing can appear. Points at the settings checklist.
class _NoCalendarsCard extends StatelessWidget {
  const _NoCalendarsCard();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.calendarDays,
                size: 20,
                color: context.tokens.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.plus_calendar_none_selected,
                  style: sheetOptionStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FuelButton(
            label: l10n.plus_open_settings,
            icon: LucideIcons.settings2,
            tonal: true,
            onPressed: () =>
                AppNavigator.push(const CalendarSettingsPage()),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.controller, required this.onRetry});

  final CalendarController controller;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.circleAlert, size: 20, color: context.tokens.danger),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.plus_calendar_events_failed,
                  style: sheetOptionStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FuelButton(
            label: l10n.plus_cal_retry,
            icon: LucideIcons.refreshCw,
            tonal: true,
            onPressed: () async {
              onRetry();
              try {
                await controller.refresh();
              } catch (_) {}
            },
          ),
        ],
      ),
    );
  }
}
