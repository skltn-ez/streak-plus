import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';

/// One chat bubble (phase-coach §5): user messages right-aligned in the
/// accent colour, assistant messages left in a muted card. Assistant
/// bubbles also render validated suggestion confirm cards, the
/// incomplete marker and the inline error + retry state — all driven by
/// the stored [CoachChatMessage], so they survive reloads.
class CoachMessageBubble extends StatelessWidget {
  const CoachMessageBubble({
    super.key,
    required this.message,
    required this.controller,
  });

  final CoachChatMessage message;
  final CoachChatController controller;

  @override
  Widget build(BuildContext context) {
    if (message.role == CoachChatMessage.roleSystemNotice) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Text(
            message.content,
            textAlign: TextAlign.center,
            style: sheetBodyStyle(context, size: 12),
          ),
        ),
      );
    }
    if (message.isUser) return _userBubble(context);
    return _assistantBubble(context);
  }

  Widget _userBubble(BuildContext context) {
    final scheme = context.colors;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Text(
          message.content,
          style: TextStyle(
            fontSize: 15,
            height: 1.35,
            color: scheme.onPrimary,
          ),
        ),
      ),
    );
  }

  Widget _assistantBubble(BuildContext context) {
    final l10n = context.l10n;
    final isError = message.errorKind != null;
    final text = message.content;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, right: 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isError
              ? context.tokens.danger.withValues(alpha: 0.10)
              : context.colors.surfaceContainerHighest,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(6),
            bottomRight: Radius.circular(18),
          ),
          border: isError
              ? Border.all(
                  color: context.tokens.danger.withValues(alpha: 0.35),
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isError)
              Text(
                coachErrorText(l10n, message.errorKind, message.errorStatus),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: context.tokens.danger,
                ),
              )
            else if (text.trim().isEmpty)
              // Failed/empty turns never render an empty bubble.
              const SizedBox.shrink()
            else
              Text(
                text,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: context.colors.onSurface,
                ),
              ),
            if (message.incomplete) ...[
              const SizedBox(height: 6),
              Text(
                l10n.plus_coach_incomplete,
                style: sheetBodyStyle(context, size: 12),
              ),
            ],
            if (isError || message.incomplete) ...[
              const SizedBox(height: 6),
              _RetryButton(controller: controller),
            ],
            for (var i = 0; i < message.suggestions.length; i++) ...[
              CoachSuggestionCard(
                message: message,
                index: i,
                controller: controller,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.controller});

  final CoachChatController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TextButton.icon(
      onPressed: controller.isSending ? null : () => controller.retry(),
      icon: const Icon(LucideIcons.rotateCcw, size: 15),
      label: Text(l10n.plus_coach_retry),
      style: TextButton.styleFrom(
        foregroundColor: context.colors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

/// Confirm card for one validated `target_change` suggestion
/// (phase-coach §8): pending shows Accept/Decline; resolved states show
/// the outcome. Accepting is the ONLY path that writes a target — it
/// goes through [CoachChatController.acceptSuggestion] → the
/// append-only `FuelController.addTarget` effective tomorrow.
class CoachSuggestionCard extends StatelessWidget {
  const CoachSuggestionCard({
    super.key,
    required this.message,
    required this.index,
    required this.controller,
  });

  final CoachChatMessage message;
  final int index;
  final CoachChatController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (index < 0 || index >= message.suggestions.length) {
      return const SizedBox.shrink();
    }
    final suggestion = message.suggestions[index];
    if (suggestion['type'] != 'target_change') {
      return const SizedBox.shrink();
    }
    final state = suggestion['state'] as String? ?? 'pending';
    final title = (suggestion['title'] as String?)?.trim();
    final current = context.watch<FuelController>().currentTarget;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.target,
                size: 15,
                color: context.colors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title == null || title.isEmpty
                      ? l10n.plus_coach_suggestion_target
                      : title,
                  style: sheetOptionStyle(context, size: 14, selected: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final row in _rows(l10n, suggestion, current))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                row,
                style: sheetBodyStyle(context, size: 12.5),
              ),
            ),
          const SizedBox(height: 4),
          if (state == 'pending')
            Row(
              children: [
                TextButton(
                  onPressed: () async {
                    final applied = await controller.acceptSuggestion(
                      message,
                      index,
                    );
                    if (!context.mounted) return;
                    if (applied) {
                      AppSnackbar.success(
                        context,
                        l10n.plus_coach_suggestion_applied,
                      );
                    }
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(l10n.plus_coach_suggestion_accept),
                ),
                TextButton(
                  onPressed: () async {
                    await controller.declineSuggestion(message, index);
                    if (!context.mounted) return;
                    AppSnackbar.info(
                      context,
                      l10n.plus_coach_suggestion_rejected,
                    );
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: context.tokens.muted,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(l10n.plus_coach_suggestion_decline),
                ),
              ],
            )
          else
            Text(
              state == 'accepted'
                  ? l10n.plus_coach_suggestion_applied
                  : l10n.plus_coach_suggestion_rejected,
              style: sheetBodyStyle(context, size: 12),
            ),
        ],
      ),
    );
  }

  /// One "label: from → to" row per proposed target field. `from` is the
  /// target currently in effect (null → shown as '—').
  List<String> _rows(
    AppLocalizations l10n,
    Map<String, Object?> suggestion,
    NutritionTarget? current,
  ) {
    int? proposed(String key) => switch (suggestion[key]) {
          final int v => v,
          final num v => v.toInt(),
          _ => null,
        };
    int? currentValue(String key) => switch (key) {
          'calories' => current?.calories,
          'proteinG' => current?.proteinG,
          'carbsG' => current?.carbsG,
          'fatG' => current?.fatG,
          _ => null,
        };

    final rows = <String>[];
    void add(String label, String key, String unit) {
      final to = proposed(key);
      if (to == null) return;
      final from = currentValue(key);
      rows.add(
        '$label: ${from == null ? '—' : '$from$unit'} → $to$unit',
      );
    }

    add(l10n.plus_calories, 'calories', ' ${l10n.plus_kcal}');
    add(l10n.plus_protein, 'proteinG', ' g');
    add(l10n.plus_carbs, 'carbsG', ' g');
    add(l10n.plus_fat, 'fatG', ' g');
    return rows;
  }
}
