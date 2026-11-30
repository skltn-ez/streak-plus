import 'dart:async';

import 'package:flutter/material.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/core/utils/amount_format.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/responsive.dart';
import 'package:streak/core/icons/habit_glyph.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/widgets/app_empty_state.dart';
import 'package:streak/core/widgets/celebration_overlay.dart';
import 'package:streak/core/widgets/entrance.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/glass.dart';
import 'package:streak/features/habits/widgets/scale_faces.dart';
import 'package:streak/features/habits/data/day_plan.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/habits/pages/habit_details_page.dart';
import 'package:streak/features/habits/pages/note_editor_page.dart';
import 'package:streak/features/habits/state/habits_controller.dart';
import 'package:streak/features/habits/widgets/day_timeline_parts.dart';
import 'package:streak/features/habits/widgets/timeline_week_strip.dart';
import 'package:streak/features/habits/widgets/focus_only_dialog.dart';
import 'package:streak/features/habits/widgets/unscheduled_day_dialog.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/todos/data/todo.dart';
import 'package:streak/features/todos/pages/todo_editor_page.dart';
import 'package:streak/features/todos/state/todos_controller.dart';
import 'package:streak/features/todos/widgets/todo_paper.dart';
import 'package:streak/features/todos/widgets/todo_tile.dart';
import 'package:streak/features/todos/widgets/todos_page_parts.dart';
import 'package:streak/features/todos/widgets/todo_trash.dart';
import 'package:streak/core/extensions/color_extensions.dart';
// plus: phase-2 nutrition — logged meals section on the Plan timeline.
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
// plus: phase-calendar — inline device-calendar events on the day timeline.
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:streak/features/calendar/pages/event_editor_page.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';
import 'package:streak/features/calendar/widgets/event_tile.dart';

const _entrance = Duration(milliseconds: 60);

class DayTimelinePage extends StatefulWidget {
  const DayTimelinePage({super.key});

  @override
  State<DayTimelinePage> createState() => _DayTimelinePageState();
}

class _DayTimelinePageState extends State<DayTimelinePage> {
  late DateTime _day = AppClock.today();
  late DateTime _today = _day;
  final _celebration = ValueNotifier(0);
  final _scrolled = ValueNotifier(false);
  final _completing = <String>{};
  int _direction = 0;
  int _flip = 0;
  Widget? _page;

  @override
  void dispose() {
    _celebration.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  bool get _isToday => _day.isSameDay(AppClock.today());

  DateTime _anchor(DateTime day) {
    final settings = context.read<SettingsController>();
    return settings.planMonth
        ? DateTime(day.year, day.month)
        : day.startOfWeek(settings.weekStart);
  }

  @override
  void initState() {
    super.initState();
    // plus: phase-calendar — prefetch events for the initial visible range.
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureCalendarEvents());
  }

  // plus: phase-calendar — loads device-calendar events covering the viewed
  // day (week strip or month anchor). The controller caches per range;
  // failures are ignored here (eventsError surfaces on the Calendar tab).
  // plus: phase-calendar — enabling the feature while this page is alive
  // must trigger the first load; initState alone misses that transition.
  bool? _lastCalendarEnabled;

  void _maybeEnsureCalendarEvents() {
    final enabled =
        context.read<CalendarController?>()?.enabled ?? false;
    if (enabled == _lastCalendarEnabled) return;
    _lastCalendarEnabled = enabled;
    if (enabled) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _ensureCalendarEvents());
    }
  }

  void _ensureCalendarEvents() {
    if (!mounted) return;
    final controller = context.read<CalendarController?>();
    if (controller == null || !controller.enabled) return;
    final settings = context.read<SettingsController>();
    final DateTime start;
    final DateTime end;
    if (settings.planMonth) {
      start = DateTime(_day.year, _day.month, 1);
      end = DateTime(_day.year, _day.month + 1, 1);
    } else {
      start = _day.startOfWeek(settings.weekStart);
      end = start.addDays(7);
    }
    unawaited(() async {
      try {
        // plus: same cold-start permission probe as the Calendar tab —
        // `enabled` persists but the permission tier does not.
        await controller.ensureProbed();
        await controller.loadEvents(start, end);
      } catch (_) {}
    }());
  }

  void _select(DateTime day) {
    setState(() {
      _direction = day.atMidnight.compareTo(_day).sign;
      if (_anchor(day) != _anchor(_day)) _flip++;
      _day = day.atMidnight;
    });
    // plus: phase-calendar — keep the event cache covering the new day.
    _ensureCalendarEvents();
  }

  void _shift(int by) {
    if (!context.read<SettingsController>().planMonth) {
      return _select(_day.addDays(by * 7));
    }
    final last = DateTime(_day.year, _day.month + by + 1, 0).day;
    _select(DateTime(_day.year, _day.month + by, _day.day.clamp(1, last)));
  }

  Future<void> _toggleTodo(Todo todo) async {
    final todos = context.read<TodosController>();
    if (todos.byId(todo.id)?.date != todo.date) return _openTodo(todo);
    if (todo.done) {
      if (!await confirmUndo(context, todo.title) || !mounted) return;
      return todos.toggle(todo.id);
    }
    if (!await allowManualTodo(context, todo) || !mounted) return;
    if (!_completing.add(todo.id)) return;
    setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted) return;
    await todos.toggle(todo.id);
    if (mounted) setState(() => _completing.remove(todo.id));
  }

  Future<void> _newTodo() => openTodoEditor(context, date: _day.dayKey);

  Future<void> _openTodo(Todo todo) async {
    final real = context.read<TodosController>().byId(todo.id) ?? todo;
    final deleted = await openTodoEditor(context, todo: real);
    if (deleted == true && mounted) discardTodo(context, real);
  }

  void _addNote(Habit habit) => AppNavigator.push(
        NoteEditorPage(
          habitId: habit.id,
          dayKey: _day.dayKey,
          accent: habit.color.shownIn(context),
        ),
      );

  Future<void> _check(Habit habit) async {
    final controller = context.read<HabitsController>();
    if (!await allowManualCheck(context, habit: habit, date: _day)) return;
    if (!mounted) return;
    if (!await confirmUnscheduledDay(context, habit: habit, date: _day)) return;

    final wasDone = habit.isCompletedOn(_day);
    if (habit.isScale) {
      if (!mounted) return;
      await pickScaleLevel(context, habit, _day);
      return;
    }
    if (habit.kind == HabitKind.quantitative) {
      await controller.addProgress(habit.id, _day, habit.incrementAmount);
    } else {
      await controller.toggle(habit.id, _day);
    }
    if (!mounted) return;

    final updated = controller.byId(habit.id);
    if (_isToday && !wasDone && (updated?.isCompletedOn(_day) ?? false)) {
      _celebration.value++;
    }
  }

  Color _neighbourColor(DayPlan plan, int from, int step) {
    for (var i = from; i >= 0 && i < plan.slots.length; i += step) {
      final slot = plan.slots[i];
      final habit = slot.habit;
      if (habit != null) return habit.color.shownIn(context);
      final todo = slot.todo;
      if (todo != null) return timelineTodoColor(context, todo);
    }
    return context.colors.primary;
  }

  List<Todo> _todosOf(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (!settings.planTodos) return const [];
    return context.select<TodosController, List<Todo>>(
      (todos) => todos.plannedOn(_day),
    ).toList()
      ..sort((a, b) => a.done != b.done
          ? (a.done ? 1 : -1)
          : (a.minutes ?? Habit.dayMinutes).compareTo(
              b.minutes ?? Habit.dayMinutes,
            ));
  }

  Widget _todos(List<Todo> todos, int from) =>
      context.read<SettingsController>().todoPapers
          ? _papers(todos, from)
          : _tiles(todos, from);

  Widget _tiles(List<Todo> todos, int from) {
    final express = context.read<SettingsController>().isExpressStyle;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      sliver: SliverList.builder(
        itemCount: todos.length,
        itemBuilder: (context, i) => Entrance(
          key: ValueKey(todos[i].id),
          index: from + i,
          delay: _entrance,
          child: TodoTile(
            todo: todos[i],
            overdue: false,
            corners: todoCorners(express, i, todos.length),
            showProject: true,
            checking: _completing.contains(todos[i].id),
            onToggle: () => _toggleTodo(todos[i]),
            onEdit: () => _openTodo(todos[i]),
          ),
        ),
      ),
    );
  }

  Widget _papers(List<Todo> todos, int from) => PaperLanes(
        notes: [
          for (final (i, todo) in todos.indexed)
            (
              todo: todo,
              build: () => Entrance(
                key: ValueKey(todo.id),
                index: from + i,
                delay: _entrance,
                child: TodoPaper(
                  todo: todo,
                  overdue: false,
                  showProject: true,
                  checking: _completing.contains(todo.id),
                  onToggle: () => _toggleTodo(todo),
                  onEdit: () => _openTodo(todo),
                ),
              ),
            ),
        ],
      );

  // plus: [meals] are the viewed day's logged meals (phase-2 nutrition);
  // they render as a section after the habit rows. [events] are the viewed
  // day's device-calendar events (phase-calendar) — all-day ones lead the
  // list, timed ones interleave with the plan slots by start minute.
  List<Widget Function()> _rows(
    BuildContext context,
    DayPlan plan,
    List<MealEntry> meals,
    List<Event> events,
  ) {
    final rows = <Widget Function()>[];
    var index = 0;

    // plus: all-day events sit at the top of the timeline, like the day
    // header area in the Calendar month sheet.
    final allDay = [
      for (final e in events)
        if (e.isAllDay) e,
    ];
    if (allDay.isNotEmpty) {
      rows.add(() => const SizedBox(height: 8));
      for (final event in allDay) {
        final at = index;
        rows.add(
          () => Entrance(
            index: at,
            delay: _entrance,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CalendarEventRow(
                event: event,
                controller: context.read<CalendarController?>(),
              ),
            ),
          ),
        );
        index++;
      }
      rows.add(() => const SizedBox(height: 8));
    }

    // plus: timed events merge into the slot stream sorted by start minute.
    int eventMinute(Event e) {
      final start = e.startDate;
      if (!start.isSameDay(_day)) return 0;
      return start.hour * 60 + start.minute;
    }

    final timed = [
      for (final e in events)
        if (!e.isAllDay) e,
    ]..sort((a, b) => eventMinute(a).compareTo(eventMinute(b)));
    var eventIndex = 0;
    void flushEvents(int beforeMinute) {
      while (eventIndex < timed.length &&
          eventMinute(timed[eventIndex]) < beforeMinute) {
        final event = timed[eventIndex++];
        final at = index;
        rows.add(
          () => Entrance(
            index: at,
            delay: _entrance,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: _CalendarEventRow(
                event: event,
                controller: context.read<CalendarController?>(),
              ),
            ),
          ),
        );
        index++;
      }
    }

    for (var i = 0; i < plan.slots.length; i++) {
      final slot = plan.slots[i];
      final habit = slot.habit;
      final todo = slot.todo;
      // plus: events starting before this slot render ahead of it.
      flushEvents(slot.start);
      final at = index;
      rows.add(
        () => Entrance(
          index: at,
          delay: _entrance,
          child: todo != null
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: TimelineTodo(
                    todo: todo,
                    checking: _completing.contains(todo.id),
                    onToggle: () => _toggleTodo(todo),
                    onOpen: () => _openTodo(todo),
                  ),
                )
              : habit == null
              ? TimelineGap(
                  minutes: slot.minutes,
                  from: _neighbourColor(plan, i - 1, -1),
                  to: _neighbourColor(plan, i + 1, 1),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: TimelineBlock(
                    habit: habit,
                    start: slot.start,
                    minutes: slot.minutes,
                    date: _day,
                    done: habit.isCompletedOn(_day),
                    onOpen: () => AppNavigator.push(
                      HabitDetailsPage(habitId: habit.id),
                      fade: true,
                    ),
                    onCheck: () => _check(habit),
                    onAddNote: () => _addNote(habit),
                  ),
                ),
        ),
      );
      index++;
    }

    // plus: events after the last slot still render (end of day).
    flushEvents(1 << 30);

    if (plan.anytime.isNotEmpty) {
      rows.add(() => const SizedBox(height: 22));
      rows.add(() => SectionLabel(context.l10n.day_timeline_anytime));
      for (final habit in plan.anytime) {
        final at = index;
        rows.add(
          () => Entrance(
            index: at,
            delay: _entrance,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _AnytimeRow(
                habit: habit,
                date: _day,
                done: habit.isCompletedOn(_day),
                onOpen: () => AppNavigator.push(
                  HabitDetailsPage(habitId: habit.id),
                  fade: true,
                ),
                onCheck: () => _check(habit),
                onAddNote: () => _addNote(habit),
              ),
            ),
          ),
        );
        index++;
      }
    }

    // plus: logged meals for the viewed day — after the scheduled/anytime
    // habit rows, only when the day actually has meals.
    if (meals.isNotEmpty) {
      rows.add(() => const SizedBox(height: 22));
      rows.add(() => SectionLabel(context.l10n.plus_plan_meals));
      for (final meal in meals) {
        final at = index;
        rows.add(
          () => Entrance(
            index: at,
            delay: _entrance,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _MealRow(
                meal: meal,
                onTap: () => AppNavigator.push(const FuelPage()),
              ),
            ),
          ),
        );
        index++;
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    if (page != null && !TickerMode.valuesOf(context).enabled) return page;
    final today = AppClock.today();
    if (!today.isSameDay(_today)) {
      if (_anchor(today) != _anchor(_day)) _flip++;
      _direction = 0;
      _day = today;
      _today = today;
    }
    final habits = context.watch<HabitsController>().habits;
    final weekStart = context.watch<SettingsController>().weekStart;
    final dueTodos = _todosOf(context);
    final plan = DayPlan.of(
      context.watch<SettingsController>().planHabits
          ? habits
                .where((h) =>
                    !(context.watch<SettingsController>().hideTracking &&
                        h.tracking))
                .toList()
          : const [],
      _day,
      todos: dueTodos,
    );
    // plus: the viewed day's logged meals (stored localDate key, never a
    // UTC-derived date).
    final meals = context
        .watch<NutritionController>()
        .mealsOn(fuelDayKey(_day));
    // plus: phase-calendar — the viewed day's device events; empty when the
    // feature is disabled or no controller is registered (isolated tests).
    final calendarController = context.watch<CalendarController?>();
    _maybeEnsureCalendarEvents();
    final dayEvents = calendarController != null && calendarController.enabled
        ? calendarController.eventsOn(_day)
        : const <Event>[];
    final rows = _rows(context, plan, meals, dayEvents);
    final todos = dueTodos.where((t) => t.minutes == null).toList();
    final locale = Localizations.localeOf(context).toString();
    final first = _day.startOfWeek(weekStart);

    final style = context.watch<SettingsController>();
    final express = style.isExpressStyle;
    final minimal = style.isMinimalStyle;
    final pushed = ModalRoute.of(context)?.canPop ?? false;

    return _page = Scaffold(
      appBar: AppBar(
        toolbarHeight: express ? 60 : null,
        leadingWidth: express && pushed ? 68 : null,
        leading: !pushed
            ? null
            : express
            ? Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Center(child: ExpressIconButton(
                  icon: LucideIcons.chevronLeft,
                  onPressed: () => AppNavigator.pop(),
                )),
              )
            : IconButton(
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: () => AppNavigator.pop(),
              ),
        title: express || minimal
            ? null
            : Text(DateFormat.yMMMM(locale).format(_day)),
        actions: [
          if (style.planTodos)
            express
                ? Padding(
                    padding: EdgeInsets.only(right: _isToday ? 16 : 8),
                    child: Center(child: ExpressIconButton(
                      icon: LucideIcons.listPlus,
                      tooltip: context.l10n.todo_new,
                      onPressed: _newTodo,
                    )),
                  )
                : minimal
                ? IconButton(
                    tooltip: context.l10n.todo_new,
                    icon: const Icon(LucideIcons.listPlus),
                    onPressed: _newTodo,
                  )
                : Padding(
                    padding: EdgeInsets.only(right: _isToday ? 16 : 8),
                    child: GlassIconButton(
                      icon: LucideIcons.listPlus,
                      tooltip: context.l10n.todo_new,
                      onTap: _newTodo,
                    ),
                  ),
          if (!_isToday)
            express
                ? Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Center(child: ExpressIconButton(
                      icon: LucideIcons.calendarCheck,
                      tooltip: context.l10n.today,
                      onPressed: () => _select(AppClock.now()),
                    )),
                  )
                : minimal
                ? IconButton(
                    tooltip: context.l10n.today,
                    icon: const Icon(LucideIcons.calendarCheck),
                    onPressed: () => _select(AppClock.now()),
                  )
                : Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: GlassIconButton(
                      icon: LucideIcons.calendarCheck,
                      tooltip: context.l10n.today,
                      onTap: () => _select(AppClock.now()),
                    ),
                  ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (express)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  child: ExpressHeadline(
                    title: DateFormat.yMMMM(locale).format(_day),
                  ),
                ),
              if (minimal)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                  child: MinimalTitle(
                    title: DateFormat.yMMMM(locale).format(_day),
                  ),
                ),
              TimelineWeekStrip(
                first: first,
                selected: _day,
                habits: habits,
                style: style.appStyle,
                direction: _direction,
                page: _flip,
                month: style.planMonth,
                onSelected: _select,
                onShift: _shift,
                onFold: () {
                  style.setPlanMonth(!style.planMonth);
                  setState(() {});
                },
              ),
              Expanded(
                child: NotificationListener<ScrollUpdateNotification>(
                  onNotification: (note) {
                    if (note.depth == 0 && note.metrics.axis == Axis.vertical) {
                      _scrolled.value = note.metrics.pixels > 2;
                    }
                    return false;
                  },
                  child: ScrollTopFade(
                    enabled: express || minimal,
                    child: Stack(
                    children: [
                plan.isEmpty && todos.isEmpty && meals.isEmpty && dayEvents.isEmpty
                    ? AppEmptyState(
                        icon: LucideIcons.calendarClock,
                        title: context.l10n.day_timeline_empty,
                        message: style.planHabits
                            ? context.l10n.day_timeline_empty_sub
                            : context.l10n.day_timeline_empty_todos,
                      )
                    : CustomScrollView(
                        key: ValueKey(_day.epochDay),
                        slivers: [
                          SliverPadding(
                            padding: context.pagePadding(
                              16,
                              8,
                              16,
                              pushed ? 28 : 148,
                            ),
                            sliver: SliverLayoutBuilder(
                              builder: (context, box) => box.crossAxisExtent >= 700 &&
                                      hasRoom(context) &&
                                      todos.isNotEmpty &&
                                      rows.isNotEmpty
                                  ? SliverCrossAxisGroup(
                                      slivers: [
                                        SliverCrossAxisExpanded(
                                          flex: 1,
                                          sliver: SliverPadding(
                                            padding: const EdgeInsetsDirectional.only(end: 12),
                                            sliver: SliverList.builder(
                                              itemCount: rows.length,
                                              itemBuilder: (context, i) => rows[i](),
                                            ),
                                          ),
                                        ),
                                        SliverCrossAxisExpanded(
                                          flex: 1,
                                          sliver: SliverPadding(
                                            padding: EdgeInsetsDirectional.only(
                                              start: 12,
                                              top: plan.slots.isEmpty ? 22 : 0,
                                            ),
                                            sliver: SliverMainAxisGroup(
                                              slivers: [
                                                SliverToBoxAdapter(
                                                  child: SectionLabel(
                                                    context.l10n.todos,
                                                    trailing: _EstimateTotal(todos: todos),
                                                  ),
                                                ),
                                                _todos(todos, rows.length),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                  : SliverMainAxisGroup(
                              slivers: [
                                SliverList.builder(
                                  itemCount: rows.length,
                                  itemBuilder: (context, i) => rows[i](),
                                ),
                                if (todos.isNotEmpty) ...[
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        top: plan.isEmpty ? 0 : 22,
                                      ),
                                      child: SectionLabel(
                                        context.l10n.todos,
                                        trailing: _EstimateTotal(todos: todos),
                                      ),
                                    ),
                                  ),
                                  _todos(todos, rows.length),
                                ],
                              ],
                            ),
                            ),
                          ),
                        ],
                      ),
                      if (!express && !minimal)
                        HeaderBlur(scrolled: _scrolled, height: 30),
                    ],
                  ),
                  ),
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: RepaintBoundary(
              child: ValueListenableBuilder<int>(
                valueListenable: _celebration,
                builder: (context, trigger, _) =>
                    CelebrationOverlay(trigger: trigger),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnytimeRow extends StatelessWidget {
  const _AnytimeRow({
    required this.habit,
    required this.date,
    required this.done,
    required this.onOpen,
    required this.onCheck,
    required this.onAddNote,
  });

  final Habit habit;
  final DateTime date;
  final bool done;
  final VoidCallback onOpen;
  final VoidCallback onCheck;
  final VoidCallback onAddNote;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;

    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onOpen,
        onLongPress: onAddNote,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(
              alpha: done ? 0.35 : 0.6,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: habit.color.shownIn(context).withValues(alpha: done ? 0.5 : 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: HabitGlyph(
                  glyph: habit.icon,
                  color: done ? scheme.surface : habit.color.shownIn(context),
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  habit.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: done ? context.tokens.muted : scheme.onSurface,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: context.tokens.muted,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TimelineCheck(
                habit: habit,
                date: date,
                done: done,
                onTap: onCheck,
              ),
            ],
          ),
          TimelineNotes(habit: habit, date: date),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstimateTotal extends StatelessWidget {
  const _EstimateTotal({required this.todos});

  final List<Todo> todos;

  @override
  Widget build(BuildContext context) {
    final total = todos
        .where((todo) => !todo.done)
        .fold<int>(0, (sum, todo) => sum + (todo.estimate ?? 0));
    if (total == 0) return const SizedBox.shrink();
    final muted = context.tokens.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.hourglass, size: 13, color: muted),
        const SizedBox(width: 4),
        Text(
          formatMinutes(total.toDouble()),
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
      ],
    );
  }
}

// plus: a logged meal row in the Plan timeline (phase-2 nutrition). Mirrors
// _AnytimeRow's surface; tapping opens the Fuel page.
class _MealRow extends StatelessWidget {
  const _MealRow({required this.meal, required this.onTap});

  final MealEntry meal;
  final VoidCallback onTap;

  static IconData _slotIcon(String slot) => switch (slot) {
        mealSlotBreakfast => LucideIcons.coffee,
        mealSlotLunch => LucideIcons.sandwich,
        mealSlotDinner => LucideIcons.utensilsCrossed,
        mealSlotSnacks => LucideIcons.cookie,
        _ => LucideIcons.utensils,
      };

  String _slotLabel(BuildContext context) => switch (meal.slot) {
        mealSlotBreakfast => context.l10n.plus_slot_breakfast,
        mealSlotLunch => context.l10n.plus_slot_lunch,
        mealSlotDinner => context.l10n.plus_slot_dinner,
        mealSlotSnacks => context.l10n.plus_slot_snacks,
        _ => meal.slot,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final muted = context.tokens.muted;
    final l10n = context.l10n;
    final qty = meal.quantityServings == meal.quantityServings.roundToDouble()
        ? meal.quantityServings.toStringAsFixed(0)
        : meal.quantityServings.toStringAsFixed(1);
    final detail = meal.servingDesc.isEmpty
        ? '$qty · ${_slotLabel(context)}'
        : '$qty × ${meal.servingDesc} · ${_slotLabel(context)}';

    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _slotIcon(meal.slot),
                  size: 18,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meal.foodName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${meal.caloriesKcal.round()} ${l10n.plus_kcal}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// plus: phase-calendar — a device-calendar event inline in the day timeline.
// Mirrors _MealRow's surface; the icon tile carries the calendar colour and
// tapping opens the event editor for that occurrence.
class _CalendarEventRow extends StatelessWidget {
  const _CalendarEventRow({required this.event, required this.controller});

  final Event event;
  final CalendarController? controller;

  String _timeLabel(BuildContext context) {
    if (event.isAllDay) return context.l10n.plus_cal_all_day;
    final start = TimeOfDay.fromDateTime(event.startDate).format(context);
    final end = TimeOfDay.fromDateTime(event.endDate).format(context);
    return '$start – $end';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final muted = context.tokens.muted;
    final accent = eventAccentColor(
      context,
      controller?.calendars ?? const [],
      event,
    );
    final location = event.location;

    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: () => AppNavigator.push(EventEditorPage(event: event)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(LucideIcons.calendarDays, size: 18, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        _timeLabel(context),
                        if (location != null && location.trim().isNotEmpty)
                          location.trim(),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
