import 'dart:async';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_switch.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/calendar/data/calendar_repository.dart';
import 'package:streak/features/calendar/pages/timetable_page.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/settings/widgets/minimal_settings_widgets.dart';

/// Settings → Streak+ → Calendar (phase-calendar, docs/plus/phase-calendar.md):
/// the opt-in device-calendar toggle, the "show events from" calendar
/// checklist, the Uni timetable-calendar picker and the class timetable entry.
///
/// Renders in all three app styles like CoachSettingsPage — the shell
/// branches on [SettingsController] while the body reuses the
/// style-agnostic FuelCard/FuelButton kit.
///
/// The controller is provider-registered app-wide; when absent (isolated
/// widget tests) the page renders the disabled state.
class CalendarSettingsPage extends StatelessWidget {
  const CalendarSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    context.watch<SettingsController>();
    final controller = context.watch<CalendarController?>();

    if (context.read<SettingsController>().isExpressStyle) {
      return ExpressScaffold(
        title: context.l10n.plus_calendar_title,
        subtitle: context.l10n.plus_calendar_row_sub,
        children: _sections(context, controller),
      );
    }
    if (context.read<SettingsController>().isMinimalStyle) {
      return MinimalPage(
        title: context.l10n.plus_calendar_title,
        subtitle: context.l10n.plus_calendar_row_sub,
        children: _sections(context, controller),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.plus_calendar_title)),
      body: ListView(
        padding: context.pagePadding(16, 8, 16, 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
            child: Text(
              context.l10n.plus_calendar_row_sub,
              style: sheetBodyStyle(context, color: context.tokens.muted),
            ),
          ),
          ..._sections(context, controller),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, CalendarController? controller) {
    return [
      _EnableCard(controller: controller),
      if (controller != null && controller.enabled) ...[
        const SizedBox(height: 18),
        if (controller.permission == CalendarPermissionStatus.granted) ...[
          _CalendarsCard(controller: controller),
          const SizedBox(height: 18),
          _UniCard(controller: controller),
        ] else ...[
          // plus: enabled but permission was revoked — refresh() keeps
          // enabled=true while clearing calendars/events.
          _PermissionCard(controller: controller),
        ],
        const SizedBox(height: 18),
        _TimetableRow(controller: controller),
      ],
    ];
  }
}

// ---------------------------------------------------------------------------
// Enable toggle card
// ---------------------------------------------------------------------------

class _EnableCard extends StatefulWidget {
  const _EnableCard({required this.controller});

  final CalendarController? controller;

  @override
  State<_EnableCard> createState() => _EnableCardState();
}

class _EnableCardState extends State<_EnableCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // plus: `enabled` persists but the permission tier does not — probe
    // the OS once per session so this page never shows a stale denial.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = widget.controller;
      if (controller != null && controller.enabled) {
        unawaited(controller.ensureProbed());
      }
    });
  }

  /// plus: set when the last enable attempt was denied — the controller
  /// keeps enabled=false in that case, so the toggle alone gives no
  /// feedback; the prompt below explains and offers the re-grant path.
  bool _failed = false;

  Future<void> _toggle(bool on) async {
    final controller = widget.controller;
    if (controller == null || _busy) return;
    setState(() => _busy = true);
    try {
      await controller.setEnabled(on);
      if (mounted) {
        setState(() => _failed = on && !controller.enabled);
      }
    } on CalendarException {
      if (mounted) {
        setState(() => _failed = on);
        AppSnackbar.error(context, context.l10n.plus_calendar_events_failed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller = widget.controller;
    final enabled = controller?.enabled ?? false;

    Widget switcher(bool value, ValueChanged<bool> onChanged) {
      if (context.watch<SettingsController>().isExpressStyle) {
        return ExpressSwitch(value: value, onChanged: onChanged);
      }
      return Switch(value: value, onChanged: onChanged);
    }

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          LucideIcons.calendarDays,
                          size: 20,
                          color: context.colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.plus_calendar_enable,
                            style: sheetOptionStyle(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 30),
                      child: Text(
                        l10n.plus_calendar_enable_sub,
                        style: sheetBodyStyle(
                          context,
                          size: 12.5,
                          color: context.tokens.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              switcher(enabled && !_busy, _toggle),
            ],
          ),
          if (_failed && widget.controller != null) ...[
            const SizedBox(height: 12),
            _PermissionPrompt(controller: widget.controller!),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Permission states
// ---------------------------------------------------------------------------

/// Explainer + re-grant/retry button shared by the standalone permission
/// card (enabled but revoked) and the inline prompt inside the enable card
/// (enable attempt denied — the controller keeps enabled=false then).
class _PermissionPrompt extends StatelessWidget {
  const _PermissionPrompt({required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final denied = controller.permission == CalendarPermissionStatus.denied ||
        controller.permission == CalendarPermissionStatus.restricted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              LucideIcons.calendarClock,
              size: 20,
              color: context.tokens.muted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                denied
                    ? l10n.plus_calendar_permission_revoked
                    : l10n.plus_calendar_permission_needed,
                style: sheetOptionStyle(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FuelButton(
          label: denied ? l10n.shortcuts_settings : l10n.plus_cal_retry,
          icon: denied ? LucideIcons.settings2 : LucideIcons.refreshCw,
          tonal: true,
          // plus: retryAccess re-checks the OS state first — a grant
          // made in system settings clears the prompt without toggling.
          onPressed: () => unawaited(controller.retryAccess()),
        ),
      ],
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    return FuelCard(
      child: _PermissionPrompt(controller: controller),
    );
  }
}

// ---------------------------------------------------------------------------
// "Show events from" calendar checklist
// ---------------------------------------------------------------------------

class _CalendarsCard extends StatelessWidget {
  const _CalendarsCard({required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final calendars = controller.calendars.where((c) => !c.hidden).toList();

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FuelFieldLabel(l10n.plus_calendar_calendars_label),
          Text(
            l10n.plus_calendar_calendars_sub,
            style: sheetBodyStyle(
              context,
              size: 12.5,
              color: context.tokens.muted,
            ),
          ),
          const SizedBox(height: 8),
          if (calendars.isEmpty)
            Text(
              l10n.plus_calendar_no_calendars,
              style: sheetBodyStyle(context, color: context.tokens.muted),
            )
          else
            // plus: grouped by account — the account email heads each
            // section, calendar name first in each row.
            for (final group in _groupByAccount(context, calendars)) ...[
              _AccountHeader(label: group.key),
              for (final calendar in group.value)
                _CalendarCheckRow(
                  calendar: calendar,
                  selected: controller.showAllCalendars ||
                      controller.selectedCalendarIds.contains(calendar.id),
                  onTap: () => controller.toggleCalendar(calendar.id),
                ),
            ],
        ],
      ),
    );
  }
}

/// Groups calendars by account, preserving first-seen order.
List<MapEntry<String, List<Calendar>>> _groupByAccount(
    BuildContext context, List<Calendar> calendars) {
  final groups = <String, List<Calendar>>{};
  for (final c in calendars) {
    groups.putIfAbsent(calendarGroupKey(context, c), () => []).add(c);
  }
  return groups.entries.toList();
}

class _AccountHeader extends StatelessWidget {
  const _AccountHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(
        label,
        style: sheetLabelStyle(context, size: 12, color: context.tokens.muted),
      ),
    );
  }
}

class _CalendarCheckRow extends StatelessWidget {
  const _CalendarCheckRow({
    required this.calendar,
    required this.selected,
    required this.onTap,
  });

  final Calendar calendar;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    final color = calendar.color ?? context.colors.primary;
    final account = calendar.accountName;

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            calendar.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetOptionStyle(context),
                          ),
                        ),
                        if (calendar.readOnly) ...[
                          const SizedBox(width: 6),
                          const _ReadOnlyBadge(),
                        ],
                      ],
                    ),
                    if (account != null && account.isNotEmpty)
                      Text(
                        account,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sheetBodyStyle(context, size: 12, color: muted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                selected ? LucideIcons.checkSquare : LucideIcons.square,
                size: 20,
                color: selected ? context.colors.primary : muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyBadge extends StatelessWidget {
  const _ReadOnlyBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        context.l10n.plus_cal_read_only_badge,
        style: sheetLabelStyle(context, size: 10.5, color: context.tokens.muted),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Uni (timetable) calendar picker
// ---------------------------------------------------------------------------

/// Timetable-calendar candidates: every non-hidden calendar, writable
/// and read-only — existing class calendars (e.g. a subscribed "Herald")
/// can be picked for reading; the UI disables adding when read-only.
/// Sorted by name for findability.
List<Calendar> timetableCalendarOptions(List<Calendar> calendars) {
  final options =
      calendars.where((c) => !c.hidden).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return options;
}

/// Group key for the "Calendars to show" checklist: the account email,
/// or a local label when the platform exposes none.
String calendarGroupKey(BuildContext context, Calendar c) {
  final account = c.accountName?.trim();
  if (account != null && account.isNotEmpty) return account;
  return context.l10n.plus_cal_account_local;
}

class _UniCard extends StatelessWidget {
  const _UniCard({required this.controller});

  final CalendarController controller;

  Future<void> _pick(BuildContext context) async {
    final l10n = context.l10n;
    final options = timetableCalendarOptions(controller.calendars);
    if (options.isEmpty) return;
    final labels = [
      l10n.off,
      for (final c in options)
        c.readOnly ? '${c.name} (${l10n.plus_cal_read_only_badge})' : c.name,
    ];
    final current = controller.uniCalendarId;
    final currentIndex = current == null
        ? 0
        : options.indexWhere((c) => c.id == current) + 1;
    await showOptionSheet(
      context,
      title: l10n.plus_calendar_uni_label,
      options: labels,
      index: currentIndex.clamp(0, labels.length - 1),
      onSelected: (i) =>
          unawaited(controller.setUniCalendar(i == 0 ? null : options[i - 1].id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final options = timetableCalendarOptions(controller.calendars);
    final selected = controller.uniCalendar;

    // plus: the subtitle names the chosen calendar — "Weekly classes
    // become recurring events in Herald" — or prompts for a pick.
    final String subtitle;
    if (selected == null) {
      subtitle = l10n.plus_cal_pick_calendar;
    } else if (selected.readOnly) {
      subtitle = l10n.plus_cal_classes_readonly_in(selected.name);
    } else {
      subtitle = l10n.plus_cal_classes_in(selected.name);
    }

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FuelFieldLabel(l10n.plus_calendar_uni_label),
          Text(
            l10n.plus_calendar_uni_sub,
            style: sheetBodyStyle(
              context,
              size: 12.5,
              color: context.tokens.muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: sheetBodyStyle(
              context,
              size: 12.5,
              color: context.tokens.muted,
            ),
          ),
          const SizedBox(height: 10),
          if (options.isEmpty)
            Text(
              l10n.plus_calendar_uni_empty,
              style: sheetBodyStyle(context, color: context.tokens.muted),
            )
          else
            FuelPickField(
              icon: LucideIcons.calendarRange,
              label: l10n.plus_calendar_uni_label,
              value: selected?.name ?? l10n.off,
              onTap: () => _pick(context),
            ),
          // plus: read-only calendars are pickable for reading existing
          // classes but can't receive new ones.
          if (selected != null && selected.readOnly)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Icon(LucideIcons.eye, size: 14, color: context.tokens.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.plus_cal_classes_readonly_in(selected.name),
                      style: sheetBodyStyle(
                        context,
                        size: 12,
                        color: context.tokens.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Class timetable entry row
// ---------------------------------------------------------------------------

class _TimetableRow extends StatelessWidget {
  const _TimetableRow({required this.controller});

  final CalendarController controller;

  String _timetableSubtitle(BuildContext context, CalendarController c) {
    final l10n = context.l10n;
    final uni = c.uniCalendar;
    if (uni == null) return l10n.plus_cal_pick_calendar;
    if (uni.readOnly) return l10n.plus_cal_classes_readonly_in(uni.name);
    return l10n.plus_cal_classes_in(uni.name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      onTap: () => AppNavigator.push(const TimetablePage()),
      child: Row(
        children: [
          Icon(
            LucideIcons.graduationCap,
            size: 20,
            color: context.colors.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.plus_calendar_timetable, style: sheetOptionStyle(context)),
                const SizedBox(height: 2),
                // plus: name the chosen calendar instead of saying "Uni".
                Text(
                  _timetableSubtitle(context, controller),
                  style: sheetBodyStyle(
                    context,
                    size: 12.5,
                    color: context.tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 18, color: context.tokens.muted),
        ],
      ),
    );
  }
}
