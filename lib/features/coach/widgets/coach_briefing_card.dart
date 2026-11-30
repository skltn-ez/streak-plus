import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/coach/data/coach_report.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';

/// The daily-briefing card on Today (phase-coach §7). Hidden entirely
/// without a configured provider; shows the cached report for today's
/// `localDate` with its generation time, offers "Refresh" only when the
/// context fingerprint went stale, and "Generate briefing" when there is
/// no report yet. Rendering NEVER triggers a request — generation only
/// happens on an explicit tap, at most once per tap.
class CoachBriefingCard extends StatelessWidget {
  const CoachBriefingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<CoachChatController>();
    // Honest empty state: no provider → no card at all.
    if (!controller.hasProvider) return const SizedBox.shrink();

    final l10n = context.l10n;
    final todayKey = fuelDayKey(AppClock.today());
    final report = controller.briefingFor(todayKey);
    final generating = controller.briefingGenerating;
    final stale = report != null && controller.isBriefingStale(report);
    final locale = Localizations.localeOf(context).toString();

    return FuelCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.sparkles,
                size: 17,
                color: context.colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.plus_coach_briefing,
                  style: sheetHeadingStyle(context, size: 15),
                ),
              ),
              if (report != null)
                Flexible(
                  child: Text(
                    _generatedLabel(l10n, report, locale, stale: stale),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sheetBodyStyle(context, size: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (report != null) ...[
            Text(
              report.content,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: context.colors.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            if (stale)
              Align(
                alignment: Alignment.centerLeft,
                child: FuelButton(
                  label: l10n.plus_coach_refresh_briefing,
                  icon: LucideIcons.refreshCw,
                  expand: false,
                  tonal: true,
                  onPressed: generating
                      ? null
                      : () => generateCoachBriefing(context, controller),
                ),
              ),
          ] else ...[
            Text(l10n.plus_coach_briefing_sub, style: sheetBodyStyle(context)),
            const SizedBox(height: 10),
            FuelButton(
              label: generating
                  ? l10n.plus_coach_generating
                  : l10n.plus_coach_generate_briefing,
              icon: LucideIcons.sparkles,
              tonal: true,
              onPressed: generating
                  ? null
                  : () => generateCoachBriefing(context, controller),
            ),
          ],
          if (controller.briefingError != null) ...[
            const SizedBox(height: 8),
            Text(
              l10n.plus_coach_briefing_error,
              style: sheetBodyStyle(context, size: 12),
            ),
          ],
        ],
      ),
    );
  }

  /// "Generated 14:32" — or the stale variant "Generated {time} — your
  /// data has changed since".
  String _generatedLabel(
    AppLocalizations l10n,
    CoachReport report,
    String locale, {
    required bool stale,
  }) {
    final time = DateFormat('HH:mm', locale)
        .format(DateTime.fromMillisecondsSinceEpoch(report.generatedAtMs));
    if (!stale) return time;
    return l10n.plus_coach_briefing_stale(time);
  }
}
