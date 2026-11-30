import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/plan_page.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/app/classic_nav_bar.dart';
import 'package:streak/core/express/express_nav.dart';
import 'package:streak/core/express/express_shapes.dart';
import 'package:streak/core/express/express_surface.dart';
import 'package:streak/core/express/express_type.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/minimal/minimal_nav.dart';
import 'package:streak/core/minimal/minimal_type.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/routing/back_handlers.dart';
import 'package:streak/core/shortcuts/app_shortcuts.dart';
import 'package:streak/core/utils/responsive.dart';
import 'package:streak/core/widgets/page_motion.dart';
import 'package:streak/core/widgets/glass.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart'; // plus: phase-calendar
import 'package:streak/features/focus/state/focus_actions.dart';
import 'package:streak/features/focus/state/focus_controller.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/habits/pages/habit_details_page.dart';
import 'package:streak/features/habits/pages/home_page.dart';
import 'package:streak/features/habits/state/habits_controller.dart';
import 'package:streak/features/habits/widgets/today_intro.dart';
// plus: coach chat history deep-link
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/settings/pages/settings_page.dart';
import 'package:streak/features/settings/settings_actions.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/statistics/pages/statistics_page.dart';
// plus: phase 3 wallet tab
import 'package:streak/features/wallet/pages/wallet_page.dart';
import 'package:streak/features/todos/state/todos_controller.dart';
import 'package:streak/services/auto_sync.dart';
import 'package:streak/services/health_steps.dart';
import 'package:streak/services/notification_service.dart';
import 'package:streak/services/home_widget_service.dart';
import 'package:streak/services/widget_action_service.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  // plus: settings is a pushed route now, not a tab.
  static void showSettings() {
    AppNavigator.key.currentState?.popUntil((route) => route.isFirst);
    AppNavigator.push(const SettingsPage());
  }

  // plus: wallet budget-alert taps land on NotificationService.onOpenWallet
  // (payload 'wallet:'), wired in _HomeShellState.initState. Selecting the
  // tab keeps Wallet a first-class destination like the other tabs.
  static void openWallet() {
    AppNavigator.key.currentState?.popUntil((route) => route.isFirst);
    _openWalletTab?.call();
  }

  static void Function()? _openWalletTab;

  // plus: settings → AI coach → Chat history taps land here: select the
  // Insights tab; the pending open request makes the pager jump to the
  // Coach segment and the chat view select the conversation.
  static void openCoach(String conversationId) {
    AppNavigator.key.currentState?.popUntil((route) => route.isFirst);
    CoachChatController.requestOpenConversation(conversationId);
    _openInsightsTab?.call();
  }

  static void Function()? _openInsightsTab;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

// plus: wallet sits between Fuel and Insights (phase-3 spec §2).
enum _Tab { today, plan, fuel, wallet, insights }

final _paneTab = ValueNotifier(_Tab.today);

class _HomeShellState extends State<HomeShell>
    with WidgetsBindingObserver, TickerProviderStateMixin, ShortcutHost {
  _Tab _tab = _Tab.today;
  List<_Tab> _tabsNow = const [_Tab.today];

  @override
  Map<AppShortcut, VoidCallback> get shortcuts => {
        for (var i = 0; i < 5; i++)
          AppShortcut.values[AppShortcut.tab1.index + i]: () => _goTo(i),
        AppShortcut.nextTab: () => _step(1),
        AppShortcut.previousTab: () => _step(-1),
        AppShortcut.settings: HomeShell.showSettings,
      };

  void _goTo(int index) {
    if (index < _tabsNow.length) _select(_tabsNow, _tabsNow[index]);
  }

  void _step(int by) {
    final at = _tabsNow.indexOf(_tab);
    if (at < 0) return;
    _select(_tabsNow, _tabsNow[(at + by) % _tabsNow.length]);
  }

  final _visited = <_Tab>{_Tab.today};

  late final AnimationController _swap;
  // plus: nav-bar drag preview slides pages like a carousel (~200 ms);
  // taps keep the _swap fade and snap the carousel to the target.
  late final AnimationController _carousel;
  Animation<double>? _slideAnim;
  double _pageTarget = 0;
  bool _previewing = false;
  _Tab? _previewHome;
  final _compact = ValueNotifier(false);
  Timer? _nextDay;
  DateTime? _leftAt;
  bool _replayDue = false;

  static const _awayForReplay = Duration(minutes: 5);

  @override
  void initState() {
    super.initState();
    _paneTab.value = _tab;
    _swap = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1,
    );
    _carousel = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    WidgetsBinding.instance.addObserver(this);
    // plus: route wallet-alert notification taps to the Wallet tab.
    HomeShell._openWalletTab = () => _select(_tabsNow, _Tab.wallet);
    // plus: coach chat history deep-link.
    HomeShell._openInsightsTab = () => _select(_tabsNow, _Tab.insights);
    NotificationService.onOpenWallet = HomeShell.openWallet;
    final focus = context.read<FocusController>();
    final habits = context.read<HabitsController>();
    final todos = context.read<TodosController>();
    focus.onRoundSaved = (session) async {
      unawaited(creditFocusTodo(todos, focus.todoId, session));
      final day = session.countedOn;
      final before = habits.byId(session.habitId)?.isCompletedOn(day) ?? true;
      await creditFocusRound(habits, focus, session);
      final habit = habits.byId(session.habitId);
      if (before || habit == null || !habit.isCompletedOn(day)) return;
      if (!mounted) return;
      AppSnackbar.success(
        context,
        context.l10n.focus_goal_reached(habit.name),
        sticky: true,
      );
    };
    _waitForNextDay();
    WidgetsBinding.instance.addPostFrameCallback((_) => _announceChances());
    unawaited(HealthSteps.sync(habits));
    final settings = context.read<SettingsController>();
    AutoSync.start(
      enabled: () => settings.syncsFolder,
      reload: () async {
        if (mounted) await SettingsActions.reloadAll(context);
      },
      save: () => settings.runAutoBackup(force: true, archive: false),
    );
  }

  void _announceChances() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final recent = AppClock.today().epochDay - 7;
    var latest = LocalStore.setting('chanceNoticeDay', 0);
    if (latest < recent) latest = recent - 1;
    Habit? saved;
    for (final habit in context.read<HabitsController>().habits) {
      final days = habit.savedDays;
      if (days.isEmpty || days.last.epochDay <= latest) continue;
      latest = days.last.epochDay;
      saved = habit;
    }
    if (saved == null) return;
    unawaited(LocalStore.writeSetting('chanceNoticeDay', latest));
    final id = saved.id;
    AppSnackbar.info(
      context,
      context.l10n.chance_used_notice(saved.name),
      onTap: () => AppNavigator.push(HabitDetailsPage(habitId: id), fade: true),
      sticky: true,
    );
  }

  void _waitForNextDay() {
    _nextDay?.cancel();
    final end = AppClock.today()
        .addDays(1)
        .add(Duration(hours: AppClock.cutoffHour, seconds: 1));
    _nextDay = Timer(end.difference(DateTime.now()), () {
      if (!mounted) return;
      context.read<HabitsController>().refresh();
      context.read<TodosController>().reload();
      _waitForNextDay();
    });
  }

  @override
  void dispose() {
    _nextDay?.cancel();
    AutoSync.stop();
    // plus: release the wallet-alert hook with the shell.
    if (identical(NotificationService.onOpenWallet, HomeShell.openWallet)) {
      NotificationService.onOpenWallet = null;
    }
    HomeShell._openWalletTab = null;
    HomeShell._openInsightsTab = null;
    _swap.dispose();
    _carousel.dispose();
    _compact.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _select(List<_Tab> tabs, _Tab tab) {
    if (tab == _tab) return;
    if (tab == _Tab.today && _replayDue) {
      _replayDue = false;
      TodayIntro.replay();
    }
    setState(() {
      _visited.add(tab);
      _tab = tab;
    });
    _paneTab.value = tab;
    AppNavigator.clearPane();
    _compact.value = false;
    // plus: taps keep the fade — the carousel just snaps to the target.
    _pageTarget = tabs.indexOf(tab).toDouble();
    _slideAnim = null;
    _swap.forward(from: 0);
  }

  // plus: nav-bar drag preview — the floating bar reports the tab under
  // the finger; pages slide to it live while the finger is down, and
  // release keeps it / a vertical escape animates back to the start.
  void _onNavPreviewStart() {
    _previewing = true;
    _previewHome = _tab;
  }

  void _onNavPreview(int index) {
    if (index < 0 || index >= _tabsNow.length) return;
    _previewSelect(_tabsNow[index]);
  }

  void _onNavPreviewEnd() {
    if (!_previewing) return;
    _previewing = false;
    _previewHome = null;
    AppNavigator.clearPane();
    _compact.value = false;
  }

  void _onNavPreviewCancel() {
    if (!_previewing) return;
    _previewing = false;
    final home = _previewHome;
    _previewHome = null;
    if (home != null) _previewSelect(home);
    AppNavigator.clearPane();
    _compact.value = false;
  }

  void _previewSelect(_Tab tab) {
    if (tab == _tab) return;
    final index = _tabsNow.indexOf(tab);
    setState(() {
      _visited.add(tab);
      _tab = tab;
    });
    _paneTab.value = tab;
    if (index >= 0) _slideTo(index);
  }

  void _slideTo(int index) {
    final from = _slideAnim?.value ?? _pageTarget;
    _pageTarget = index.toDouble();
    _carousel.stop();
    _carousel.value = 0;
    // plus: reduce-motion switches instantly — no slide.
    if (MediaQuery.disableAnimationsOf(context)) {
      _slideAnim = null;
      return;
    }
    _slideAnim = Tween<double>(begin: from, end: _pageTarget).animate(
      CurvedAnimation(parent: _carousel, curve: Curves.easeOutCubic),
    );
    _carousel.forward();
  }

  Widget _pages(List<_Tab> tabs, _Tab current) {
    final index = tabs.indexOf(current);
    // plus: the tab list can shift under a settings change — resync the
    // carousel silently when no slide is in flight.
    if (_slideAnim == null && _pageTarget != index) {
      _pageTarget = index.toDouble();
    }
    return AnimatedBuilder(
      animation: _carousel,
      builder: (context, _) => _TabCarousel(
        tabs: tabs,
        position: _slideAnim?.value ?? _pageTarget,
        active: current,
        visited: _visited,
        pageOf: _pageOf,
      ),
    );
  }

  bool _onScroll(ScrollUpdateNotification note) {
    final delta = note.scrollDelta ?? 0;
    if (note.metrics.axis != Axis.vertical) return false;
    if (note.metrics.pixels <= note.metrics.minScrollExtent + 8) {
      _compact.value = false;
    } else if (note.dragDetails == null) {
      return false;
    } else if (delta > 4) {
      _compact.value = true;
    } else if (delta < -4) {
      _compact.value = false;
    }
    return false;
  }

  Widget _rail(
    BuildContext context,
    List<_Tab> tabs,
    _Tab current,
    int style,
  ) {
    final index = tabs.indexOf(current);
    final compact = isCompactRail(context);
    if (style == 2) {
      return ExpressNavRail(
        items: [
          for (final tab in tabs)
            ExpressNavItem(icon: _iconOf(tab), label: _labelOf(context, tab)),
        ],
        index: index,
        onSelect: (i) => _select(tabs, tabs[i]),
        brand: _RailBrand(compact: compact),
        compact: compact,
      );
    }
    if (style == 1) {
      return MinimalNavRail(
        items: [
          for (final tab in tabs)
            MinimalNavItem(icon: _iconOf(tab), label: _labelOf(context, tab)),
        ],
        index: index,
        onSelect: (i) => _select(tabs, tabs[i]),
        brand: _RailBrand(compact: compact),
        compact: compact,
      );
    }
    return _NavRail(
      tabs: tabs,
      current: current,
      compact: compact,
      onSelect: (tab) => _select(tabs, tab),
    );
  }

  void _back(List<_Tab> tabs, _Tab current) {
    if (BackHandlers.handle()) return;
    final pane = AppNavigator.paneKey.currentState;
    if (pane != null && pane.canPop()) {
      pane.pop();
      return;
    }
    if (current != _Tab.today) {
      _select(tabs, _Tab.today);
      return;
    }
    SystemNavigator.pop();
  }

  Widget _guard(List<_Tab> tabs, _Tab current, Widget child) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back(tabs, current);
        },
        child: child,
      );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _leftAt ??= DateTime.now();
      unawaited(AutoSync.pause());
    }
    if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) >= _awayForReplay) {
        _replayDue = _tab != _Tab.today;
        if (!_replayDue) TodayIntro.replay();
      }
      final habits = context.read<HabitsController>();
      if (Platform.isIOS) _applyWidgetActions(habits);
      habits.refresh().then((_) {
        _announceChances();
        HomeWidgetService.sync(habits.asMap);
        return HealthSteps.sync(habits);
      });
      context.read<TodosController>().refresh();
      // plus: phase-calendar — re-verify permission + events after the
      // app was away (covers grants/revokes made in system settings).
      unawaited(context.read<CalendarController?>()?.refresh());
      drainFocusActions();
      context.read<SettingsController>().runAutoBackup();
      AutoSync.resume();
      _waitForNextDay();
    }
  }

  Future<void> _applyWidgetActions(HabitsController habits) async {
    final todos = context.read<TodosController>();
    final changed = await WidgetActionService.drain(
      LocalStore.readHabits(),
      todos: LocalStore.readTodos(),
    );
    if (!changed) return;
    await habits.reload();
    todos.reload();
    await HomeWidgetService.sync(habits.asMap);
  }

  @override
  Widget build(BuildContext context) =>
      _StableMedia(child: Builder(builder: _layout));

  Widget _layout(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final wide = isWideLayout(context);
    final railed = hasSideRail(context);
    final minimal = settings.isMinimalStyle;
    if (minimal && !railed) {
      return _guard(
        const [_Tab.today],
        _Tab.today,
        const Scaffold(resizeToAvoidBottomInset: false, body: HomePage()),
      );
    }
    final express = settings.isExpressStyle;
    // plus: Plan merges timeline + to-dos; settings left the tab bar.
    final tabs = [
      _Tab.today,
      if (settings.planningEnabled || settings.todosEnabled) _Tab.plan,
      _Tab.fuel,
      // plus: phase 3 wallet tab between Fuel and Insights.
      _Tab.wallet,
      _Tab.insights,
    ];
    final current = tabs.contains(_tab) ? _tab : _Tab.today;
    _tabsNow = tabs;

    if (railed) {
      return _guard(
        tabs,
        current,
        _SplitScaffold(
          full: current == _Tab.insights,
          single: !wide,
          tablet: isTablet(context),
          rail: _rail(context, tabs, current, settings.appStyle),
          page: FadeThrough(
            animation: _swap,
            child: _pages(tabs, current),
          ),
        ),
      );
    }

    return _guard(
      tabs,
      current,
      Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          NotificationListener<ScrollUpdateNotification>(
            onNotification: _onScroll,
            child: FadeThrough(
            animation: _swap,
            child: _pages(tabs, current),
          ),
          ),
          if (!express)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: EdgeBlur(
                top: false,
                height: 104 + MediaQuery.viewPaddingOf(context).bottom,
                sigma: 12,
                shade: 0.6,
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.viewPaddingOf(context).bottom + 12,
            child: Center(
              child: express
                  ? ExpressNavBar(
                      items: [
                        for (final tab in tabs)
                          ExpressNavItem(
                            icon: _iconOf(tab),
                            label: _labelOf(context, tab),
                          ),
                      ],
                      index: tabs.indexOf(current),
                      onSelect: (i) => _select(tabs, tabs[i]),
                      onPreviewStart: _onNavPreviewStart,
                      onPreview: _onNavPreview,
                      onPreviewEnd: _onNavPreviewEnd,
                      onPreviewCancel: _onNavPreviewCancel,
                    )
                  : ClassicNavBar(
                      items: [
                        for (final tab in tabs)
                          (icon: _iconOf(tab), label: _labelOf(context, tab)),
                      ],
                      index: tabs.indexOf(current),
                      onSelect: (i) => _select(tabs, tabs[i]),
                      compact: _compact,
                      onPreviewStart: _onNavPreviewStart,
                      onPreview: _onNavPreview,
                      onPreviewEnd: _onNavPreviewEnd,
                      onPreviewCancel: _onNavPreviewCancel,
                    ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

Widget _pageOf(_Tab tab) => switch (tab) {
      _Tab.today => const HomePage(),
      _Tab.plan => const PlanPage(),
      _Tab.fuel => const FuelPage(),
      // plus: phase 3 wallet tab page (Lane D owns the implementation).
      _Tab.wallet => const WalletPage(),
      _Tab.insights => const StatisticsPage(),
    };

IconData _iconOf(_Tab tab) => switch (tab) {
      _Tab.today => LucideIcons.house,
      _Tab.plan => LucideIcons.calendarClock,
      _Tab.fuel => LucideIcons.flame,
      // plus: phase 3 wallet tab icon.
      _Tab.wallet => LucideIcons.wallet,
      _Tab.insights => LucideIcons.chartColumn,
    };

String _labelOf(BuildContext context, _Tab tab) => switch (tab) {
      _Tab.today => context.l10n.today,
      _Tab.plan => context.l10n.plan_tab,
      _Tab.fuel => context.l10n.plus_fuel,
      // plus: phase 3 wallet tab label.
      _Tab.wallet => context.l10n.plus_wallet,
      _Tab.insights => context.l10n.plus_insights,
    };

class _StableMedia extends StatefulWidget {
  const _StableMedia({required this.child});

  final Widget child;

  @override
  State<_StableMedia> createState() => _StableMediaState();
}

class _StableMediaState extends State<_StableMedia> {
  MediaQueryData? _kept;

  @override
  Widget build(BuildContext context) {
    final live = MediaQuery.of(context);
    final current = ModalRoute.isCurrentOf(context) ?? true;
    final kept = _kept;
    if (current || kept == null || kept.size != live.size) _kept = live;
    return MediaQuery(data: _kept!, child: widget.child);
  }
}

class _SplitScaffold extends StatefulWidget {
  const _SplitScaffold({
    this.rail,
    required this.page,
    this.full = false,
    this.single = false,
    this.tablet = false,
  });

  final Widget? rail;
  final Widget page;
  final bool full;
  final bool single;
  final bool tablet;

  @override
  State<_SplitScaffold> createState() => _SplitScaffoldState();
}

class _SplitScaffoldState extends State<_SplitScaffold> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape) return false;
    final root = AppNavigator.key.currentState;
    if (root == null || root.canPop()) return false;
    final pane = AppNavigator.paneKey.currentState;
    if (pane == null || !pane.canPop()) return false;
    AppNavigator.pop();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final tint = settings.isMinimalStyle
        ? minimalSurface(context).withValues(alpha: 0.5)
        : settings.isExpressStyle
        ? Theme.of(context).colorScheme.surfaceContainerLowest
        : null;

    return Scaffold(
      body: Row(
        children: [
          if (widget.rail != null) ...[
            tint == null
                ? widget.rail!
                : ColoredBox(color: tint, child: widget.rail!),
            const _Line(),
          ],
          if (widget.tablet && widget.single)
            Expanded(child: widget.page)
          else if (widget.tablet && !widget.full) ...[
            Expanded(child: widget.page),
            ValueListenableBuilder<bool>(
              valueListenable: AppNavigator.paneOpen,
              builder: (context, open, pane) {
                final width =
                    isCompactRail(context) ? compactPaneWidth : paneWidth;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  width: open ? width + 1 : 0,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: AlignmentDirectional.centerStart,
                      minWidth: width + 1,
                      maxWidth: width + 1,
                      child: pane,
                    ),
                  ),
                );
              },
              child: Row(
                children: [
                  const _Line(),
                  Expanded(child: _DetailPane()),
                ],
              ),
            ),
          ] else if (widget.single)
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: railPageWidth),
                  child: widget.page,
                ),
              ),
            )
          else if (widget.full)
            Expanded(child: widget.page)
          else ...[
            SizedBox(
              width: isCompactRail(context) ? compactPaneWidth : paneWidth,
              child: widget.page,
            ),
            const _Line(),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: detailWidth),
                  child: const SizedBox.expand(child: _DetailPane()),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return VerticalDivider(
      width: 1,
      thickness: 1,
      color: settings.isMinimalStyle
          ? minimalLineColor(context)
          : settings.isExpressStyle
          ? expressHairlineColor(context)
          : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.32),
    );
  }
}

class _DetailPane extends StatelessWidget {
  const _DetailPane();

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: AppNavigator.paneKey,
      observers: [_PaneWatch()],
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => ValueListenableBuilder<_Tab>(
          valueListenable: _paneTab,
          builder: (_, tab, __) => _DetailPlaceholder(tab: tab),
        ),
      ),
    );
  }
}

class _PaneWatch extends NavigatorObserver {
  void _sync() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final open = navigator?.canPop() ?? false;
        AppNavigator.paneOpen.value = open;
        if (!open) AppNavigator.paneItem.value = null;
      });

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _sync();
}

class _DetailPlaceholder extends StatelessWidget {
  const _DetailPlaceholder({required this.tab});

  final _Tab tab;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    final muted = context.tokens.muted;
    final express = settings.isExpressStyle;
    final minimal = settings.isMinimalStyle;

    final tile = Container(
      width: 92,
      height: 92,
      alignment: Alignment.center,
      decoration: express
          ? ShapeDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              shape: const ExpressBorder(shape: ExpressShape.cookie),
            )
          : BoxDecoration(
              color: minimal
                  ? minimalRaised(context)
                  : scheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(minimal ? 26 : 46),
            ),
      child: Icon(
        _iconOf(tab),
        size: 34,
        color: minimal ? muted : scheme.primary.withValues(alpha: 0.75),
      ),
    );

    final title = _labelOf(context, tab);
    final titleStyle = express
        ? ExpressType.display.at(21, spacing: -0.2, color: scheme.onSurface)
        : minimal
        ? MinimalType.title(19, weight: 700, color: scheme.onSurface)
        : TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          );
    final hintStyle = express
        ? ExpressType.body.at(13.5, color: muted)
        : minimal
        ? MinimalType.body(13.5, color: muted)
        : TextStyle(fontSize: 13.5, color: muted);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tile,
            const SizedBox(height: 20),
            Text(title, style: titleStyle),
            const SizedBox(height: 8),
            Text(
              context.l10n.pane_hint,
              textAlign: TextAlign.center,
              style: hintStyle,
            ),
          ],
        ),
      ),
    );
  }
}

class _NavRail extends StatelessWidget {
  const _NavRail({
    required this.tabs,
    required this.current,
    required this.compact,
    required this.onSelect,
  });

  static const _width = 212.0;

  final List<_Tab> tabs;
  final _Tab current;
  final bool compact;
  final void Function(_Tab tab) onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: compact ? 76 : _width,
      child: SafeArea(
        right: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(compact ? 12 : 14, 22, compact ? 12 : 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _RailBrand(compact: compact),
              const SizedBox(height: 26),
              for (final tab in tabs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _RailItem(
                    icon: _iconOf(tab),
                    label: _labelOf(context, tab),
                    selected: tab == current,
                    compact: compact,
                    onTap: () => onSelect(tab),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailBrand extends StatelessWidget {
  const _RailBrand({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(left: compact ? 0 : 6),
      child: Row(
        mainAxisAlignment:
            compact ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.asset(
              'assets/icon.png',
              width: 30,
              height: 30,
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (!compact) ...[
          const SizedBox(width: 10),
          Text(
            // plus: the fork's app name.
            'Streak+',
            style: settings.isExpressStyle
                ? ExpressType.headline.at(
                    17,
                    weight: 800,
                    color: scheme.onSurface,
                  )
                : settings.isMinimalStyle
                ? MinimalType.title(17, weight: 700, color: scheme.onSurface)
                : TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
          ),
          ],
        ],
      ),
    );
  }
}

// plus: keeps every visited tab alive (state + scroll positions) like
// the IndexedStack it replaces, but each page can slide horizontally
// for the nav-bar drag preview. Pages a full slot away are Offstage —
// still laid out, just not painted or hit-tested.
class _TabCarousel extends StatelessWidget {
  const _TabCarousel({
    required this.tabs,
    required this.position,
    required this.active,
    required this.visited,
    required this.pageOf,
  });

  final List<_Tab> tabs;
  final double position;
  final _Tab active;
  final Set<_Tab> visited;
  final Widget Function(_Tab tab) pageOf;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < tabs.length; i++)
              _CarouselPage(
                distance: i - position,
                slide: box.maxWidth * rtl,
                child: TickerMode(
                  enabled: tabs[i] == active,
                  child: visited.contains(tabs[i])
                      ? pageOf(tabs[i])
                      : const SizedBox.expand(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CarouselPage extends StatelessWidget {
  const _CarouselPage({
    required this.distance,
    required this.slide,
    required this.child,
  });

  /// Signed tab distance from the carousel position (fractional while a
  /// preview slide is in flight).
  final double distance;

  /// Pixel offset of one full tab slot, sign-flipped for RTL.
  final double slide;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (distance.abs() >= 1) return Offstage(child: child);
    return Transform.translate(
      offset: Offset(distance * slide, 0),
      child: child,
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = selected ? scheme.primary : context.tokens.muted;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: selected ? 0.14 : 0),
              borderRadius: BorderRadius.circular(14),
            ),
            child: compact
                ? Tooltip(
                    message: label,
                    child: Icon(icon, size: 19, color: tint),
                  )
                : Row(
              children: [
                Icon(icon, size: 19, color: tint),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: tint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
