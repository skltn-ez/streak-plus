import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/database/local_store.dart';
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
///
/// plus: once today's briefing has been read, the card collapses to a
/// one-line "tap to read" row so the chat keeps the remaining height;
/// it expands in place and the Refresh action stays inside the expanded
/// card. The read marker is a per-day setting, so each new day starts
/// expanded again.
class CoachBriefingCard extends StatefulWidget {
  const CoachBriefingCard({super.key});

  @override
  State<CoachBriefingCard> createState() => _CoachBriefingCardState();
}

class _CoachBriefingCardState extends State<CoachBriefingCard> {
  /// plus: null = follow the read-state default (collapsed after today's
  /// briefing was read); true/false = the user's explicit toggle.
  bool? _expanded;
  String _readMarkedFor = '';
  int _lastSegment = -1;
  ValueListenable<TickerModeData>? _tickerMode;

  static const _readKey = 'coachBriefingReadDay';

  @override
  void initState() {
    super.initState();
    _lastSegment = CoachChatController.insightsSegment.value;
    CoachChatController.insightsSegment.addListener(_onSegmentChanged);
    CoachChatController.briefingCollapseSignal.addListener(_requestCollapse);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // plus: the home shell wraps each tab in TickerMode(enabled: …) — a
    // disabled ticker means this page went offstage (tab switch), so the
    // expanded briefing folds.
    final ticker = TickerMode.getValuesNotifier(context);
    if (!identical(ticker, _tickerMode)) {
      _tickerMode?.removeListener(_onTickerMode);
      _tickerMode = ticker;
      _tickerMode?.addListener(_onTickerMode);
    }
  }

  @override
  void dispose() {
    CoachChatController.insightsSegment.removeListener(_onSegmentChanged);
    CoachChatController.briefingCollapseSignal
        .removeListener(_requestCollapse);
    _tickerMode?.removeListener(_onTickerMode);
    super.dispose();
  }

  void _onSegmentChanged() {
    final segment = CoachChatController.insightsSegment.value;
    if (segment == _lastSegment) return;
    _lastSegment = segment;
    // plus: only leaving Coach folds the card — arriving on it (the
    // pager's initial report, a pageRequest jump) must not.
    if (segment != 1) _requestCollapse();
  }

  void _onTickerMode() {
    if (!(_tickerMode?.value.enabled ?? true)) _requestCollapse();
  }

  /// plus: folds the expanded report back to the one-line row. No-op
  /// when there is no briefing report to fold or it is already folded.
  void _requestCollapse() {
    if (!mounted || _expanded == false) return;
    final controller = context.read<CoachChatController>();
    final todayKey = fuelDayKey(AppClock.today());
    if (controller.briefingFor(todayKey) == null) return;
    setState(() => _expanded = false);
  }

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

    if (report != null) {
      final readToday = LocalStore.setting(_readKey, '') == todayKey;
      final expanded = _expanded ?? !readToday;
      if (expanded && !readToday && _readMarkedFor != todayKey) {
        // First display today counts as read — next visit starts collapsed.
        _readMarkedFor = todayKey;
        _expanded = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(LocalStore.writeSetting(_readKey, todayKey));
        });
      }
      // plus: a tap anywhere outside the card folds it back to the
      // one-line row; taps inside (Refresh, the hide chevron, the
      // collapsed row itself) don't. The swap animates ~250 ms with a
      // standard ease — size, fade and chevron together; reduce-motion
      // jumps instantly.
      final still = MediaQuery.disableAnimationsOf(context);
      final collapsedCard = FuelCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => setState(() => _expanded = true),
        child: Row(
          children: [
            Icon(
              LucideIcons.sparkles,
              size: 17,
              color: context.colors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.plus_coach_briefing_collapsed,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sheetBodyStyle(context, size: 14),
              ),
            ),
            AnimatedRotation(
              turns: expanded ? 0.5 : 0,
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 250),
              curve: Curves.easeInOutCubic,
              child: Icon(
                LucideIcons.chevronDown,
                size: 16,
                color: context.tokens.muted,
              ),
            ),
          ],
        ),
      );
      final expandedCard = FuelCard(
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
                Flexible(
                  child: Text(
                    _generatedLabel(l10n, report, locale, stale: stale),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sheetBodyStyle(context, size: 11.5),
                  ),
                ),
                IconButton(
                  tooltip: l10n.plus_coach_briefing_hide,
                  icon: AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 250),
                    curve: Curves.easeInOutCubic,
                    child: const Icon(LucideIcons.chevronDown, size: 16),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _expanded = false),
                ),
              ],
            ),
            const SizedBox(height: 6),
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
      // plus: reduce-motion swaps the card instantly — AnimatedCrossFade
      // with a zero duration trips a RenderAnimatedSize layout bug.
      if (still) {
        return TapRegion(
          onTapOutside: (_) => _requestCollapse(),
          child: expanded ? expandedCard : collapsedCard,
        );
      }
      return TapRegion(
        onTapOutside: (_) => _requestCollapse(),
        child: AnimatedCrossFade(
          duration: const Duration(milliseconds: 250),
          sizeCurve: Curves.easeInOutCubic,
          firstCurve: Curves.easeOut,
          secondCurve: Curves.easeOut,
          crossFadeState: expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          firstChild: collapsedCard,
          secondChild: expandedCard,
        ),
      );
    }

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
            ],
          ),
          const SizedBox(height: 6),
          Text(l10n.plus_coach_briefing_sub, style: sheetBodyStyle(context)),
          const SizedBox(height: 10),
          FuelButton(
            label: generating
                ? l10n.plus_coach_generating
                : l10n.plus_coach_generate_briefing,
            icon: LucideIcons.sparkles,
            tonal: true,
            // plus: keep the card open so the fresh briefing is visible.
            onPressed: generating
                ? null
                : () {
                    setState(() => _expanded = true);
                    generateCoachBriefing(context, controller);
                  },
          ),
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
