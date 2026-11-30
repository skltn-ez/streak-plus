import 'dart:async';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/add_fab.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/time_picker.dart';
import 'package:streak/features/calendar/data/calendar_repository.dart';
import 'package:streak/features/calendar/data/class_schedule.dart';
import 'package:streak/features/calendar/data/timetable_discovery.dart';
import 'package:streak/features/calendar/pages/calendar_settings_page.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// Class timetable (phase-calendar): Streak+-created weekly classes plus
/// classes discovered from the chosen timetable calendar — recurring
/// series by RRULE, repeated one-off events grouped by title + weekday +
/// time. Foreign events are shown but never modified by Streak+; on a
/// read-only calendar adding/editing is disabled.
///
/// Reachable from Settings → Streak+ → Calendar and from the Calendar
/// segment's toolbar. Style-branched shell like CoachSettingsPage; class
/// cards and the editor sheet reuse the Fuel kit so all three app styles
/// render.
class TimetablePage extends StatefulWidget {
  const TimetablePage({super.key});

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> {
  bool _showHidden = false;

  /// Loads the timetable calendar's events when the chosen calendar
  /// changed (or on first visit). Runs post-frame — never during build.
  void _ensureTimetableEvents(CalendarController? controller) {
    if (controller == null) return;
    final uniId = controller.uniCalendarId;
    if (uniId == null ||
        controller.timetableCalendarId == uniId ||
        controller.timetableLoading) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(() async {
          // plus: same cold-start probe as the month view — without it a
          // persisted `enabled` + stale `denied` shows an empty timetable.
          await controller.ensureProbed();
          await controller.loadTimetable(today: AppClock.today());
        }());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    context.watch<SettingsController>();
    final controller = context.watch<CalendarController?>();
    _ensureTimetableEvents(controller);
    final children = _body(context, controller);

    if (context.read<SettingsController>().isExpressStyle) {
      return ExpressScaffold(
        title: context.l10n.plus_cal_timetable_title,
        children: children,
      );
    }
    if (context.read<SettingsController>().isMinimalStyle) {
      return MinimalPage(
        title: context.l10n.plus_cal_timetable_title,
        children: children,
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.plus_cal_timetable_title)),
      floatingActionButton: _fab(context, controller),
      body: ListView(
        padding: context.pagePadding(16, 8, 16, 96),
        children: children,
      ),
    );
  }

  /// Adding/editing needs a writable timetable calendar — on a
  /// read-only (subscribed/shared) calendar classes can only be shown.
  bool _canEdit(CalendarController? controller) =>
      controller != null &&
      controller.uniCalendarId != null &&
      controller.uniCalendar?.readOnly != true;

  Widget? _fab(BuildContext context, CalendarController? controller) {
    if (!_canEdit(controller)) return null;
    return AddFab(
      icon: LucideIcons.plus,
      label: context.l10n.plus_cal_add_class,
      onPressed: () => _openEditor(context),
    );
  }

  List<Widget> _body(BuildContext context, CalendarController? controller) {
    final l10n = context.l10n;
    if (controller == null) {
      return [
        FuelCard(
          child: Text(
            l10n.plus_cal_no_uni,
            style: sheetBodyStyle(context, color: context.tokens.muted),
          ),
        ),
      ];
    }

    // plus: permission is verified state, not a persisted flag — show
    // the access card (with a working retry) instead of an empty list.
    if (controller.permission != CalendarPermissionStatus.granted) {
      return [_AccessCard(controller: controller)];
    }

    if (controller.uniCalendarId == null) {
      return [
        _NoUniCard(controller: controller),
        const SizedBox(height: 14),
      ];
    }

    final uni = controller.uniCalendar;
    final readOnly = uni?.readOnly ?? false;

    // plus: discovered foreign entries — managed ones are rendered from
    // controller.classes instead so nothing shows twice.
    final entries = discoverTimetableClasses(
      events: controller.timetableEvents,
      managed: controller.classes,
      hiddenKeys: controller.hiddenTimetableKeys,
      readOnly: readOnly,
    );
    final visible = [
      for (final e in entries)
        if (!e.isManaged && !e.hidden) e,
    ];
    final hidden = [
      for (final e in entries)
        if (!e.isManaged && e.hidden) e,
    ];

    // Merge managed classes and discovered entries into one list sorted
    // by first weekday then start time.
    final items = <({int day, int minute, Widget card})>[
      for (final cls in controller.classes)
        (
          day: cls.weekdays.isEmpty ? 8 : cls.weekdays.first,
          minute: cls.startMinute,
          card: _ClassCard(cls: cls),
        ),
      for (final e in visible)
        (
          day: e.weekdays.isEmpty ? 8 : e.weekdays.first,
          minute: e.startMinute,
          card: _ForeignClassCard(entry: e, hidden: false),
        ),
    ]..sort((a, b) {
        final byDay = a.day.compareTo(b.day);
        if (byDay != 0) return byDay;
        final byTime = a.minute.compareTo(b.minute);
        if (byTime != 0) return byTime;
        return 0;
      });

    final children = <Widget>[
      if (readOnly)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _ReadOnlyBanner(calendarName: uni?.name ?? ''),
        ),
      if (controller.timetableLoading && controller.timetableEvents.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (controller.timetableError != null &&
          controller.timetableEvents.isEmpty)
        _TimetableErrorCard(
          controller: controller,
          onRetry: () => unawaited(
            controller.loadTimetable(today: AppClock.today()),
          ),
        )
      else if (items.isEmpty)
        _EmptyTimetableCard(controller: controller),
      for (final item in items) ...[
        item.card,
        const SizedBox(height: 10),
      ],
      if (hidden.isNotEmpty) ...[
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () => setState(() => _showHidden = !_showHidden),
          icon: Icon(
            _showHidden ? LucideIcons.chevronDown : LucideIcons.chevronRight,
            size: 16,
          ),
          label: Text(
            '${l10n.plus_cal_hidden_classes} (${hidden.length})',
          ),
        ),
        if (_showHidden)
          for (final e in hidden) ...[
            _ForeignClassCard(entry: e, hidden: true),
            const SizedBox(height: 10),
          ],
      ],
      if (_canEdit(controller))
        FuelButton(
          label: l10n.plus_cal_add_class,
          icon: LucideIcons.plus,
          tonal: true,
          onPressed: () => _openEditor(context),
        ),
    ];
    return children;
  }

  Future<void> _openEditor(BuildContext context, [ClassSchedule? cls]) {
    return showFuelSheet<bool>(
      context,
      _ClassEditorSheet(existing: cls),
    ).then((saved) {
      if (saved == true && context.mounted) {
        AppSnackbar.success(context, context.l10n.save);
      }
    });
  }
}

// ---------------------------------------------------------------------------
// Permission-needed card (plus: shared retryAccess path)
// ---------------------------------------------------------------------------

class _AccessCard extends StatelessWidget {
  const _AccessCard({required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.calendarClock, size: 20, color: context.tokens.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.plus_calendar_permission_needed,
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
            onPressed: () => unawaited(controller.retryAccess()),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// No-Uni hint
// ---------------------------------------------------------------------------

class _NoUniCard extends StatelessWidget {
  const _NoUniCard({required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.triangleAlert, size: 20, color: context.tokens.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(l10n.plus_cal_no_uni, style: sheetOptionStyle(context)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FuelButton(
            label: l10n.plus_calendar_timetable,
            icon: LucideIcons.settings2,
            tonal: true,
            onPressed: () => AppNavigator.push(const CalendarSettingsPage()),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Read-only / error / empty states
// ---------------------------------------------------------------------------

class _ReadOnlyBanner extends StatelessWidget {
  const _ReadOnlyBanner({required this.calendarName});

  final String calendarName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Row(
        children: [
          Icon(LucideIcons.eye, size: 18, color: context.tokens.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              calendarName.isEmpty
                  ? l10n.plus_cal_read_only_badge
                  : l10n.plus_cal_classes_readonly_in(calendarName),
              style: sheetBodyStyle(context, size: 12.5, color: context.tokens.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimetableErrorCard extends StatelessWidget {
  const _TimetableErrorCard({required this.controller, required this.onRetry});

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
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

class _EmptyTimetableCard extends StatelessWidget {
  const _EmptyTimetableCard({required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final uniName = controller.uniCalendar?.name ??
        controller.uniCalendarId ??
        '';
    final start = controller.timetableStart;
    final end = controller.timetableEnd;
    final startText = start == null
        ? ''
        : fuelDayText(ClassSchedule.isoDate(start), locale);
    final endText = end == null
        ? ''
        : fuelDayText(ClassSchedule.isoDate(end), locale);

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.plus_cal_timetable_empty(uniName, startText, endText),
            style: sheetOptionStyle(context),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.plus_cal_timetable_sync_hint,
            style: sheetBodyStyle(context, size: 12.5, color: context.tokens.muted),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Foreign (calendar-discovered) class card — shown, hideable, never edited
// ---------------------------------------------------------------------------

class _ForeignClassCard extends StatelessWidget {
  const _ForeignClassCard({required this.entry, required this.hidden});

  final TimetableEntry entry;
  final bool hidden;

  Future<void> _openInCalendar(BuildContext context) async {
    final event = entry.representative;
    if (event == null) return;
    final l10n = context.l10n;
    // plus: opens the device Calendar app at the event's start — the
    // provider event id is not a Google Calendar deep-link id.
    final uri = Uri.parse(
      'content://com.android.calendar.time/'
      '${event.startDate.millisecondsSinceEpoch}',
    );
    try {
      final ok = await launchUrl(uri);
      if (!ok && context.mounted) {
        AppSnackbar.error(context, l10n.plus_cal_open_failed);
      }
    } catch (_) {
      if (context.mounted) {
        AppSnackbar.error(context, l10n.plus_cal_open_failed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    final controller = context.read<CalendarController?>();

    final details = <String>[
      if (entry.location != null && entry.location!.trim().isNotEmpty)
        entry.location!.trim(),
      if (entry.description != null && entry.description!.trim().isNotEmpty)
        entry.description!.trim(),
    ].join(' · ');

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(entry.title, style: sheetOptionStyle(context)),
              ),
              _ForeignBadge(label: l10n.plus_cal_from_calendar),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final day in entry.weekdays)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.colors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _dowLabel(context, day),
                    style: sheetLabelStyle(
                      context,
                      size: 11,
                      color: context.colors.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_minutesLabel(entry.startMinute)} – ${_minutesLabel(entry.endMinute)}',
            style: sheetBodyStyle(context, size: 13, color: muted),
          ),
          if (details.isNotEmpty)
            Text(details, style: sheetBodyStyle(context, size: 12.5, color: muted)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => _openInCalendar(context),
                icon: Icon(LucideIcons.externalLink, size: 15),
                label: Text(l10n.plus_cal_open_in_calendar),
              ),
              if (controller != null)
                TextButton.icon(
                  onPressed: () => controller.toggleHiddenTimetableKey(entry.key),
                  icon: Icon(
                    hidden ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 15,
                  ),
                  label: Text(
                    hidden ? l10n.plus_cal_unhide_class : l10n.plus_cal_hide_class,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ForeignBadge extends StatelessWidget {
  const _ForeignBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: sheetLabelStyle(context, size: 10.5, color: context.tokens.muted),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Class card
// ---------------------------------------------------------------------------

String _dowLabel(BuildContext context, int weekday) {
  final l10n = context.l10n;
  return switch (weekday) {
    1 => l10n.plus_cal_dow_mon,
    2 => l10n.plus_cal_dow_tue,
    3 => l10n.plus_cal_dow_wed,
    4 => l10n.plus_cal_dow_thu,
    5 => l10n.plus_cal_dow_fri,
    6 => l10n.plus_cal_dow_sat,
    _ => l10n.plus_cal_dow_sun,
  };
}

String _minutesLabel(int minute) {
  final clamped = minute.clamp(0, 24 * 60 - 1);
  return '${(clamped ~/ 60).toString().padLeft(2, '0')}:'
      '${(clamped % 60).toString().padLeft(2, '0')}';
}

class _ClassCard extends StatelessWidget {
  const _ClassCard({required this.cls});

  final ClassSchedule cls;

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: cls.name,
      message: l10n.plus_cal_delete_class_confirm,
      confirmLabel: l10n.delete,
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await context.read<CalendarController>().deleteClass(cls.id);
    } on StateError {
      if (context.mounted) {
        AppSnackbar.error(context, l10n.plus_cal_no_uni);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final muted = context.tokens.muted;

    final details = <String>[
      if (cls.room != null && cls.room!.trim().isNotEmpty) cls.room!.trim(),
      if (cls.teacher != null && cls.teacher!.trim().isNotEmpty)
        cls.teacher!.trim(),
    ].join(' · ');

    return FuelCard(
      onTap: () => showFuelSheet<bool>(
        context,
        _ClassEditorSheet(existing: cls),
      ).then((saved) {
        if (saved == true && context.mounted) {
          AppSnackbar.success(context, l10n.save);
        }
      }),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(cls.name, style: sheetOptionStyle(context)),
              ),
              IconButton(
                tooltip: l10n.delete,
                icon: Icon(LucideIcons.trash2, size: 17, color: muted),
                visualDensity: VisualDensity.compact,
                onPressed: () => _delete(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final day in cls.weekdays)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.colors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _dowLabel(context, day),
                    style: sheetLabelStyle(
                      context,
                      size: 11,
                      color: context.colors.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_minutesLabel(cls.startMinute)} – ${_minutesLabel(cls.endMinute)}',
            style: sheetBodyStyle(context, size: 13, color: muted),
          ),
          if (details.isNotEmpty)
            Text(details, style: sheetBodyStyle(context, size: 12.5, color: muted)),
          Text(
            '${fuelDayText(ClassSchedule.isoDate(cls.semesterStart), locale)}'
            ' – '
            '${fuelDayText(ClassSchedule.isoDate(cls.semesterEnd), locale)}',
            style: sheetBodyStyle(context, size: 12.5, color: muted),
          ),
          if (cls.eventMissing) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.plus_cal_missing_event,
                    style: sheetBodyStyle(context, size: 12.5, color: context.tokens.danger),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    try {
                      await context
                          .read<CalendarController>()
                          .recreateClassEvent(cls.id);
                    } on StateError {
                      if (context.mounted) {
                        AppSnackbar.error(context, l10n.plus_cal_no_uni);
                      }
                    }
                  },
                  child: Text(l10n.plus_cal_recreate_event),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Class editor sheet
// ---------------------------------------------------------------------------

class _ClassEditorSheet extends StatefulWidget {
  const _ClassEditorSheet({this.existing});

  final ClassSchedule? existing;

  @override
  State<_ClassEditorSheet> createState() => _ClassEditorSheetState();
}

class _ClassEditorSheetState extends State<_ClassEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _room;
  late final TextEditingController _teacher;
  late List<int> _weekdays;
  late int _startMinute;
  late int _endMinute;
  late DateTime _semesterStart;
  late DateTime _semesterEnd;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final today = AppClock.today();
    _name = TextEditingController(text: existing?.name ?? '');
    _room = TextEditingController(text: existing?.room ?? '');
    _teacher = TextEditingController(text: existing?.teacher ?? '');
    _weekdays = List.of(existing?.weekdays ?? const []);
    _startMinute = existing?.startMinute ?? 9 * 60;
    _endMinute = existing?.endMinute ?? 10 * 60 + 30;
    _semesterStart = existing?.semesterStart ?? today;
    _semesterEnd = existing?.semesterEnd ??
        DateTime(today.year, today.month + 4, today.day);
  }

  @override
  void dispose() {
    _name.dispose();
    _room.dispose();
    _teacher.dispose();
    super.dispose();
  }

  String _timeLabel(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60).format(context);

  Future<void> _pickTime(bool start) async {
    final picked = await pickTime(
      context,
      TimeOfDay(
        hour: (start ? _startMinute : _endMinute) ~/ 60,
        minute: (start ? _startMinute : _endMinute) % 60,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final minute = picked.hour * 60 + picked.minute;
      if (start) {
        _startMinute = minute;
      } else {
        _endMinute = minute;
      }
    });
  }

  Future<void> _pickDate(bool start) async {
    final current = start ? _semesterStart : _semesterEnd;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _semesterStart = picked.atMidnight;
      } else {
        _semesterEnd = picked.atMidnight;
      }
    });
  }

  void _toggleDay(int weekday) {
    setState(() {
      if (_weekdays.contains(weekday)) {
        _weekdays.remove(weekday);
      } else {
        _weekdays = [..._weekdays, weekday]..sort();
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l10n.plus_cal_name_required);
      return;
    }
    final existing = widget.existing;
    final cls = ClassSchedule(
      id: existing?.id ?? 'local-${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      weekdays: _weekdays,
      startMinute: _startMinute,
      endMinute: _endMinute,
      room: _room.text.trim().isEmpty ? null : _room.text.trim(),
      teacher: _teacher.text.trim().isEmpty ? null : _teacher.text.trim(),
      semesterStart: _semesterStart,
      semesterEnd: _semesterEnd,
      // plus: edits keep the event mapping; recreate happens via its own
      // action on the card.
      eventId: existing?.eventId,
      calendarId: existing?.calendarId,
      eventMissing: existing?.eventMissing ?? false,
    );
    if (!cls.isValid) {
      setState(() => _error = l10n.plus_cal_time_invalid);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<CalendarController>().saveClass(cls);
      if (mounted) Navigator.of(context).pop(true);
    } on StateError {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = l10n.plus_cal_no_uni;
        });
      }
    } on CalendarException {
      // plus: provider failures (e.g. read-only calendar) surface in the
      // sheet instead of crashing.
      if (mounted) {
        setState(() {
          _saving = false;
          _error = l10n.plus_calendar_events_failed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();

    return FuelSheetScaffold(
      title: widget.existing == null
          ? l10n.plus_cal_add_class
          : l10n.plus_cal_edit_class,
      icon: LucideIcons.graduationCap,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        FuelFieldLabel(l10n.plus_cal_class_name),
        AppTextField(controller: _name, hint: l10n.plus_cal_class_name),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_cal_days_label),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var day = 1; day <= 7; day++)
              _DayChip(
                label: _dowLabel(context, day),
                selected: _weekdays.contains(day),
                onTap: () => _toggleDay(day),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FuelPickField(
                icon: LucideIcons.clock,
                label: l10n.plus_cal_start_time,
                value: _timeLabel(_startMinute),
                onTap: () => _pickTime(true),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FuelPickField(
                icon: LucideIcons.clock,
                label: l10n.plus_cal_end_time,
                value: _timeLabel(_endMinute),
                onTap: () => _pickTime(false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_cal_room),
        AppTextField(controller: _room, hint: l10n.plus_cal_room),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_cal_teacher),
        AppTextField(controller: _teacher, hint: l10n.plus_cal_teacher),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FuelPickField(
                icon: LucideIcons.calendarDays,
                label: l10n.plus_cal_semester_start,
                value: fuelDayText(ClassSchedule.isoDate(_semesterStart), locale),
                onTap: () => _pickDate(true),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FuelPickField(
                icon: LucideIcons.calendarDays,
                label: l10n.plus_cal_semester_end,
                value: fuelDayText(ClassSchedule.isoDate(_semesterEnd), locale),
                onTap: () => _pickDate(false),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: sheetBodyStyle(context, size: 13, color: context.tokens.danger),
          ),
        ],
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary.withValues(alpha: 0.16)
                : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? scheme.primary : Colors.transparent,
              width: 1.4,
            ),
          ),
          child: Text(
            label,
            style: sheetOptionStyle(
              context,
              size: 13,
              selected: selected,
              color: selected ? scheme.primary : null,
            ),
          ),
        ),
      ),
    );
  }
}
