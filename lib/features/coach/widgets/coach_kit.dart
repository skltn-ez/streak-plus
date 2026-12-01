import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';

/// Shared helpers for the Streak+ coach surfaces (phase-coach §5–§7).
/// The coach lives only in Insights → Coach — there are no entry points
/// on other screens.

/// Maps a stored `CoachErrorKind.name` (+ optional HTTP status) to the
/// `plus_coach_err_*` copy. Unknown names fall back to the generic text.
String coachErrorText(
  AppLocalizations l10n,
  String? kind,
  int? status,
) {
  final code = status?.toString() ?? '—';
  return switch (kind) {
    'unreachable' => l10n.plus_coach_err_unreachable,
    'offline' => l10n.plus_coach_err_offline,
    'keyRejected' => l10n.plus_coach_err_key_rejected,
    'badUrl' => l10n.plus_coach_err_bad_url,
    'rateLimited' => l10n.plus_coach_err_rate_limited,
    'timeout' => l10n.plus_coach_err_timeout,
    'generic' => l10n.plus_coach_err_generic(code),
    _ => l10n.plus_coach_err_generic(code),
  };
}

/// The PLAN §9.7 first-use disclosure dialog. Returns true only when the
/// user accepted; the caller then calls
/// [CoachChatController.acceptDisclosure] and retries the action.
Future<bool> showCoachDisclosure(
  BuildContext context,
  CoachChatController controller,
) async {
  final l10n = context.l10n;
  final settings = context.read<CoachProvidersController>().coachSettings;
  final provider = controller.activeProvider;
  final spending = settings.shareSpendingWithCoach
      ? l10n.plus_coach_disclosure_spending
      : '';
  final accepted = await showAppConfirmDialog(
    context,
    title: l10n.plus_coach_disclosure_title,
    message: l10n.plus_coach_disclosure_body(
      provider?.name ?? '',
      settings.coachName,
      spending,
    ),
    confirmLabel: l10n.plus_coach_disclosure_accept,
    cancelLabel: l10n.cancel,
    icon: LucideIcons.sparkles,
    danger: false,
  );
  if (accepted == true) {
    await controller.acceptDisclosure();
    return true;
  }
  return false;
}

/// Sends [text] through [controller], showing the disclosure dialog first
/// when the gate has not been accepted yet (the send is retried once
/// after acceptance).
Future<void> sendCoachMessage(
  BuildContext context,
  CoachChatController controller,
  String text,
) async {
  final sent = await controller.send(text);
  if (sent || !controller.awaitingDisclosure || !context.mounted) return;
  final accepted = await showCoachDisclosure(context, controller);
  if (accepted && context.mounted) {
    await controller.send(text);
  }
}

/// plus: scoped error boundary content for the coach surfaces. Shown
/// instead of the release-mode grey ErrorWidget when stored coach data
/// fails to load or render — one bad record must never blank the chat
/// or the history list. Tap anywhere retries via [onRetry] (typically
/// `CoachChatController.reload`). [error] is shown as a small detail
/// line; in release builds its toString may be terse, the full report
/// still reaches logcat via the FlutterError hook in main().
class CoachLoadErrorCard extends StatelessWidget {
  const CoachLoadErrorCard({
    super.key,
    required this.onRetry,
    this.error,
  });

  final VoidCallback onRetry;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.triangleAlert,
              size: 30,
              color: context.tokens.muted,
            ),
            const SizedBox(height: 10),
            Text(
              l10n.plus_coach_load_error_title,
              textAlign: TextAlign.center,
              style: sheetHeadingStyle(context, size: 16),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.plus_coach_load_error_hint,
              textAlign: TextAlign.center,
              style: sheetBodyStyle(context, color: context.tokens.muted),
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(
                '$error',
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: sheetBodyStyle(context, size: 11),
              ),
            ],
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(LucideIcons.rotateCcw, size: 15),
              label: Text(l10n.plus_coach_retry),
              style: TextButton.styleFrom(
                foregroundColor: context.colors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Same gate for the briefing button.
Future<void> generateCoachBriefing(
  BuildContext context,
  CoachChatController controller,
) async {
  await controller.generateBriefing();
  if (!controller.awaitingDisclosure || !context.mounted) return;
  final accepted = await showCoachDisclosure(context, controller);
  if (accepted && context.mounted) {
    await controller.generateBriefing();
  }
}
