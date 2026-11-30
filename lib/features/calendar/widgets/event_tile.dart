import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/sheet_type.dart';

/// Accent colour for [event]: its calendar's colour first, then the event's
/// own colour, then the theme primary.
Color eventAccentColor(
  BuildContext context,
  List<Calendar> calendars,
  Event event,
) {
  for (final calendar in calendars) {
    if (calendar.id == event.calendarId && calendar.color != null) {
      return calendar.color!;
    }
  }
  return event.color ?? context.colors.primary;
}

/// One device-calendar event row — used by the Calendar month day sheet and
/// the Plan timeline's inline events. [color] is the calendar's colour (or
/// the theme accent fallback); the left bar carries it.
class CalendarEventTile extends StatelessWidget {
  const CalendarEventTile({
    super.key,
    required this.event,
    required this.color,
    required this.onTap,
  });

  final Event event;
  final Color color;
  final VoidCallback onTap;

  String _timeLabel(BuildContext context) {
    if (event.isAllDay) return context.l10n.plus_cal_all_day;
    final start = TimeOfDay.fromDateTime(event.startDate).format(context);
    final end = TimeOfDay.fromDateTime(event.endDate).format(context);
    return '$start – $end';
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.muted;
    final location = event.location;

    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.colors.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 34,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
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
                      style: sheetOptionStyle(context),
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
                      style: sheetBodyStyle(context, size: 12.5, color: muted),
                    ),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
