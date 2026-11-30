import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/glass.dart';
import 'package:streak/core/widgets/morph_menu.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/coach/pages/coach_chat_page.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/state/nutrition_controller.dart';
import 'package:streak/features/habits/state/habits_controller.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/features/wallet/state/wallet_controller.dart';

/// Shared helpers + the ✨ header button for the Streak+ coach surfaces
/// (phase-coach §5–§7).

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

/// Localized label for a coach-sheet origin key (the same keys the
/// controller sends as `current_screen` in the context JSON).
String coachScreenLabel(AppLocalizations l10n, String screen) =>
    switch (screen) {
      'today' => l10n.today,
      'plan_timeline' => l10n.plus_plan_timeline,
      'plan_todos' => l10n.todos,
      'fuel_nutrition' => l10n.plus_nutrition_segment,
      'fuel_weight' => l10n.plus_fuel_weight_segment,
      'fuel_goals' => l10n.plus_fuel_goals_segment,
      'wallet' => l10n.plus_wallet,
      'insights_stats' => l10n.statistics,
      'insights_coach' => l10n.plus_coach,
      _ => screen,
    };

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
/// after acceptance). [screen] is the sheet-origin key riding in the
/// context JSON.
Future<void> sendCoachMessage(
  BuildContext context,
  CoachChatController controller,
  String text, {
  String? screen,
}) async {
  final sent = await controller.send(text, screen: screen);
  if (sent || !controller.awaitingDisclosure || !context.mounted) return;
  final accepted = await showCoachDisclosure(context, controller);
  if (accepted && context.mounted) {
    await controller.send(text, screen: screen);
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

/// ✨ button for every tab header (phase-coach §6). Renders the
/// style-matched icon button and opens the coach sheet knowing which
/// [screen] launched it.
class CoachSheetButton extends StatelessWidget {
  const CoachSheetButton({super.key, required this.screen});

  /// Origin key ('today', 'fuel_nutrition', …) — see
  /// [coachScreenLabel] and the controller's `_screenNotes`.
  final String screen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    void open() => showCoachSheet(context, screen: screen);
    if (context.watch<SettingsController>().isExpressStyle) {
      return ExpressIconButton(
        icon: LucideIcons.sparkles,
        tooltip: l10n.plus_coach,
        onPressed: open,
      );
    }
    if (context.watch<SettingsController>().isMinimalStyle) {
      return MorphMenuButton(
        icon: LucideIcons.sparkles,
        tooltip: l10n.plus_coach,
        style: MorphMenuStyle.paper(context),
        onTap: open,
      );
    }
    return GlassIconButton(
      icon: LucideIcons.sparkles,
      tooltip: l10n.plus_coach,
      onTap: open,
    );
  }
}

/// The ✨ coach bottom sheet (phase-coach §6): stateless per open — a
/// fresh ephemeral [CoachChatController] (persist: false) is created for
/// the sheet's lifetime and disposed with it. The request context
/// carries `current_screen` so the coach knows which screen launched it.
Future<void> showCoachSheet(BuildContext context, {required String screen}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.88,
      child: SafeArea(
        top: false,
        child: _CoachSheetBody(screen: screen),
      ),
    ),
  );
}

class _CoachSheetBody extends StatefulWidget {
  const _CoachSheetBody({required this.screen});

  final String screen;

  @override
  State<_CoachSheetBody> createState() => _CoachSheetBodyState();
}

class _CoachSheetBodyState extends State<_CoachSheetBody> {
  late final CoachChatController _controller;

  @override
  void initState() {
    super.initState();
    // Stateless per open: nothing is read from or written to the
    // plus_coach_messages box for this conversation.
    _controller = CoachChatController(
      providers: context.read<CoachProvidersController>(),
      fuel: context.read<FuelController>(),
      nutrition: context.read<NutritionController>(),
      wallet: context.read<WalletController>(),
      habits: context.read<HabitsController>(),
      persist: false,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = context
        .watch<CoachProvidersController>()
        .coachSettings
        .coachName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.plus_coach_sheet_title(name),
                style: sheetTitleStyle(context, size: 18),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.plus_coach_sheet_sub(
                  coachScreenLabel(l10n, widget.screen),
                ),
                style: sheetBodyStyle(context),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: CoachChatView(
            controller: _controller,
            screen: widget.screen,
            showHeader: false,
          ),
        ),
      ],
    );
  }
}
