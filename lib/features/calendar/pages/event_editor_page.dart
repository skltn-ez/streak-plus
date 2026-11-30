import 'dart:async';

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_switch.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/time_picker.dart';
import 'package:streak/features/calendar/data/calendar_repository.dart';
import 'package:streak/features/calendar/state/calendar_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:streak/core/widgets/sheet_type.dart';

/// Create/edit a device-calendar event (phase-calendar). Writes through
/// [CalendarController.saveEvent] / [deleteEvent]; recurring occurrences are
/// edited per-occurrence via `instanceId` (class timetable events are edited
/// in TimetablePage instead).
class EventEditorPage extends StatefulWidget {
  const EventEditorPage({super.key, this.event, this.initialDate});

  /// Non-null → edit mode for this occurrence.
  final Event? event;

  /// Prefill for the start date in create mode.
  final DateTime? initialDate;

  @override
  State<EventEditorPage> createState() => _EventEditorPageState();
}

class _EventEditorPageState extends State<EventEditorPage> {
  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _notes;

  late DateTime _start;
  late DateTime _end;
  late bool _allDay;
  late String? _calendarId;
  String? _error;
  bool _saving = false;

  CalendarController? get _controller =>
      context.read<CalendarController?>();

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    final initial = widget.initialDate ?? AppClock.today();
    _title = TextEditingController(text: event?.title ?? '');
    _location = TextEditingController(text: event?.location ?? '');
    _notes = TextEditingController(text: event?.description ?? '');
    _allDay = event?.isAllDay ?? false;
    _start = event?.startDate ?? DateTime(initial.year, initial.month, initial.day, 9);
    _end = event?.endDate ??
        DateTime(initial.year, initial.month, initial.day, 10);
    _calendarId = event?.calendarId ?? _defaultCalendarId();
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// First writable, non-hidden calendar — the sane default for new events.
  String? _defaultCalendarId() {
    final controller = _controller;
    if (controller == null) return null;
    for (final c in controller.calendars) {
      if (!c.hidden && !c.readOnly) return c.id;
    }
    for (final c in controller.calendars) {
      if (!c.hidden) return c.id;
    }
    return null;
  }

  /// Calendars the picker offers: writable ones; the event's own calendar is
  /// kept selectable even when read-only so edits don't lose their target.
  List<Calendar> _pickableCalendars() {
    final controller = _controller;
    if (controller == null) return const [];
    final writable = [
      for (final c in controller.calendars)
        if (!c.hidden && !c.readOnly) c,
    ];
    final own = widget.event?.calendarId;
    if (own != null && !writable.any((c) => c.id == own)) {
      for (final c in controller.calendars) {
        if (c.id == own) return [c, ...writable];
      }
    }
    return writable;
  }

  Future<void> _pickCalendar() async {
    final options = _pickableCalendars();
    if (options.isEmpty) return;
    final l10n = context.l10n;
    await showOptionSheet(
      context,
      title: l10n.plus_cal_calendar_label,
      options: [for (final c in options) c.name],
      index: options.indexWhere((c) => c.id == _calendarId).clamp(0, options.length - 1),
      onSelected: (i) => setState(() => _calendarId = options[i].id),
    );
  }

  Future<void> _pickDate(bool start) async {
    final current = start ? _start : _end;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final day = picked.atMidnight;
      if (start) {
        _start = _allDay ? day : DateTime(day.year, day.month, day.day, _start.hour, _start.minute);
      } else {
        _end = _allDay ? day : DateTime(day.year, day.month, day.day, _end.hour, _end.minute);
      }
    });
  }

  Future<void> _pickTime(bool start) async {
    final current = start ? _start : _end;
    final picked = await pickTime(
      context,
      TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = DateTime(_start.year, _start.month, _start.day, picked.hour, picked.minute);
      } else {
        _end = DateTime(_end.year, _end.month, _end.day, picked.hour, picked.minute);
      }
    });
  }

  String _dateLabel(DateTime d) =>
      DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(d);

  String _timeLabel(DateTime d) =>
      TimeOfDay.fromDateTime(d).format(context);

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final controller = _controller;
    if (controller == null) return;

    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = l10n.plus_cal_name_required);
      return;
    }
    final calendarId = _calendarId;
    if (calendarId == null) {
      setState(() => _error = l10n.plus_cal_no_events);
      return;
    }

    // All-day events use half-open floating dates: the picked end day is
    // exclusive, so store the following midnight.
    final startDate = _allDay
        ? _start.atMidnight
        : _start;
    final endDate = _allDay
        ? _end.atMidnight.addDays(1)
        : _end;
    if (!endDate.isAfter(startDate)) {
      setState(() => _error = l10n.plus_cal_time_invalid);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await controller.saveEvent(
        instanceId: widget.event?.instanceId,
        title: title,
        calendarId: calendarId,
        startDate: startDate,
        endDate: endDate,
        isAllDay: _allDay,
        location: _location.text.trim().isEmpty ? null : _location.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      );
      if (mounted) AppNavigator.pop();
    } on CalendarException {
      if (mounted) {
        setState(() => _saving = false);
        AppSnackbar.error(context, l10n.plus_calendar_events_failed);
      }
    }
  }

  Future<void> _delete() async {
    final event = widget.event;
    final controller = _controller;
    if (event == null || controller == null) return;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: event.title,
      message: l10n.plus_cal_delete_event_confirm,
      confirmLabel: l10n.delete,
    );
    if (confirmed != true || !mounted) return;
    try {
      await controller.deleteEvent(event);
      if (mounted) AppNavigator.pop();
    } on CalendarException {
      if (mounted) {
        AppSnackbar.error(context, l10n.plus_calendar_events_failed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    context.watch<CalendarController?>();
    final style = context.watch<SettingsController>();
    final calendars = _pickableCalendars();
    String? selectedCalendar;
    for (final c in calendars) {
      if (c.id == _calendarId) selectedCalendar = c.name;
    }

    final fields = <Widget>[
      FuelFieldLabel(l10n.plus_cal_event_title),
      AppTextField(controller: _title, hint: l10n.plus_cal_event_title),
      const SizedBox(height: 14),
      FuelFieldLabel(l10n.plus_cal_calendar_label),
      FuelPickField(
        icon: LucideIcons.calendarDays,
        label: l10n.plus_cal_calendar_label,
        value: selectedCalendar ?? l10n.off,
        onTap: _pickCalendar,
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.plus_cal_all_day, style: sheetOptionStyle(context)),
                const SizedBox(height: 4),
                _AllDaySwitch(
                  value: _allDay,
                  onChanged: (v) => setState(() => _allDay = v),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: FuelPickField(
              icon: LucideIcons.calendarDays,
              label: l10n.plus_cal_start,
              value: _allDay
                  ? _dateLabel(_start)
                  : '${_dateLabel(_start)} ${_timeLabel(_start)}',
              onTap: () => _pickDate(true),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FuelPickField(
              icon: LucideIcons.calendarDays,
              label: l10n.plus_cal_end,
              value: _allDay
                  ? _dateLabel(_end)
                  : '${_dateLabel(_end)} ${_timeLabel(_end)}',
              onTap: () => _pickDate(false),
            ),
          ),
        ],
      ),
      if (!_allDay) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FuelButton(
                label: '${l10n.plus_cal_start} ${_timeLabel(_start)}',
                icon: LucideIcons.clock,
                tonal: true,
                expand: true,
                onPressed: () => _pickTime(true),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FuelButton(
                label: '${l10n.plus_cal_end} ${_timeLabel(_end)}',
                icon: LucideIcons.clock,
                tonal: true,
                expand: true,
                onPressed: () => _pickTime(false),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 14),
      FuelFieldLabel(l10n.plus_cal_location),
      AppTextField(controller: _location, hint: l10n.plus_cal_location),
      const SizedBox(height: 14),
      FuelFieldLabel(l10n.notes),
      AppTextField(controller: _notes, hint: l10n.notes, maxLines: 3),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(
          _error!,
          style: sheetBodyStyle(context, size: 13, color: context.tokens.danger),
        ),
      ],
      const SizedBox(height: 20),
      FuelButton(
        label: l10n.save,
        icon: LucideIcons.check,
        onPressed: _saving ? null : _save,
      ),
      if (widget.event != null) ...[
        const SizedBox(height: 10),
        FuelButton(
          label: l10n.delete,
          icon: LucideIcons.trash2,
          tonal: true,
          onPressed: _saving ? null : _delete,
        ),
      ],
    ];

    if (style.isExpressStyle) {
      return ExpressScaffold(
        title: widget.event == null ? l10n.plus_cal_new_event : l10n.edit,
        children: fields,
      );
    }
    if (style.isMinimalStyle) {
      return MinimalPage(
        title: widget.event == null ? l10n.plus_cal_new_event : l10n.edit,
        children: fields,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.event == null ? l10n.plus_cal_new_event : l10n.edit),
      ),
      body: ListView(
        padding: context.pagePadding(16, 8, 16, 40),
        children: fields,
      ),
    );
  }
}

class _AllDaySwitch extends StatelessWidget {
  const _AllDaySwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    if (context.watch<SettingsController>().isExpressStyle) {
      return ExpressSwitch(value: value, onChanged: onChanged);
    }
    return Switch(value: value, onChanged: onChanged);
  }
}
