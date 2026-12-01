import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_switch.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:intl/intl.dart';
import 'package:streak/app/home_shell.dart';
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/settings/widgets/minimal_settings_widgets.dart';
import 'package:streak/features/settings/state/settings_controller.dart';
import 'package:streak/services/plus/coach_client.dart';

/// AI-coach settings (Streak+ phase 4, docs/plus/phase-coach.md §1/§2):
/// coach name, personality, the opt-in spending toggle and the provider
/// list (add / edit / activate / test / delete).
///
/// Renders in all three app styles — the page shell branches on
/// [SettingsController] while the body reuses the style-agnostic
/// [FuelCard]/[AppTextField]/[FuelButton] kit like the Wallet pages do.
/// Chat history UI is Lane U's; there is intentionally no History section
/// here yet.
class CoachSettingsPage extends StatelessWidget {
  const CoachSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds when the app style flips; the view watches it again anyway.
    context.watch<SettingsController>();

    // The controller is registered app-wide at integration time; when it
    // is absent (e.g. an isolated widget test) the page still works by
    // owning a local instance — LocalStore is the shared source of truth.
    final provided = context.read<CoachProvidersController?>() != null;
    final child = const _CoachSettingsView();
    if (provided) return child;
    return ChangeNotifierProvider(
      create: (_) => CoachProvidersController(),
      child: child,
    );
  }
}

class _CoachSettingsView extends StatelessWidget {
  const _CoachSettingsView();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();

    if (settings.isExpressStyle) {
      return ExpressScaffold(
        title: l10n.plus_coach_settings_title,
        subtitle: l10n.plus_coach_settings_sub,
        children: _sections(context),
      );
    }
    if (settings.isMinimalStyle) {
      return MinimalPage(
        title: l10n.plus_coach_settings_title,
        subtitle: l10n.plus_coach_settings_sub,
        children: _sections(context),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.plus_coach_settings_title)),
      body: ListView(
        padding: context.pagePadding(16, 8, 16, 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
            child: Text(
              l10n.plus_coach_settings_sub,
              style: sheetBodyStyle(context, color: context.tokens.muted),
            ),
          ),
          ..._sections(context),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context) => [
        const _CoachProfileCard(),
        const SizedBox(height: 18),
        // plus: context expansion — per-section "What the coach can see"
        // toggles (habits/notes, todos, calendar, focus, spending).
        SectionLabel(context.l10n.plus_coach_context_sections),
        const SizedBox(height: 8),
        const _ContextSectionsCard(),
        const SizedBox(height: 18),
        SectionLabel(context.l10n.plus_coach_providers),
        const SizedBox(height: 8),
        const _ProvidersSection(),
        const SizedBox(height: 18),
        // plus: multi-chat follow-up — conversation list with
        // rename/delete; tapping one opens it in Insights → Coach.
        SectionLabel(context.l10n.plus_coach_chat_history),
        const SizedBox(height: 8),
        const _HistorySection(),
      ];
}

// ---------------------------------------------------------------------------
// Coach profile card: name, personality, share-spending toggle
// ---------------------------------------------------------------------------

class _CoachProfileCard extends StatefulWidget {
  const _CoachProfileCard();

  @override
  State<_CoachProfileCard> createState() => _CoachProfileCardState();
}

class _CoachProfileCardState extends State<_CoachProfileCard> {
  late final TextEditingController _name;
  late final TextEditingController _persona;
  String? _personaError;

  CoachProvidersController get _controller =>
      context.read<CoachProvidersController>();

  @override
  void initState() {
    super.initState();
    final settings = context.read<CoachProvidersController>().coachSettings;
    _name = TextEditingController(text: settings.coachName);
    _persona = TextEditingController(text: settings.personality);
  }

  @override
  void dispose() {
    _name.dispose();
    _persona.dispose();
    super.dispose();
  }

  void _savePersona(String value) {
    if (value.length > maxCoachPersonalityLength) {
      setState(() => _personaError = context.l10n.plus_coach_personality_too_long);
      return;
    }
    if (_personaError != null) setState(() => _personaError = null);
    unawaited(
      _controller.saveCoachSettings(personality: value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FuelFieldLabel(l10n.plus_coach_name),
          AppTextField(
            controller: _name,
            hint: l10n.plus_coach_name_hint,
            onChanged: (v) =>
                unawaited(_controller.updateCoachName(v)),
          ),
          const SizedBox(height: 14),
          FuelFieldLabel(l10n.plus_coach_personality),
          AppTextField(
            controller: _persona,
            hint: l10n.plus_coach_personality_hint,
            maxLines: 3,
            onChanged: _savePersona,
          ),
          if (_personaError != null) ...[
            const SizedBox(height: 8),
            Text(
              _personaError!,
              style: sheetBodyStyle(context, color: context.tokens.danger),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "What the coach can see" — per-section context sharing toggles
// ---------------------------------------------------------------------------

class _ContextSectionsCard extends StatelessWidget {
  const _ContextSectionsCard();

  Widget _row(
    BuildContext context, {
    required String label,
    required String sub,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: sheetOptionStyle(context)),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: sheetBodyStyle(
                    context,
                    size: 12.5,
                    color: context.tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          if (context.watch<SettingsController>().isExpressStyle)
            ExpressSwitch(value: value, onChanged: onChanged)
          else
            Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<CoachProvidersController>().coachSettings;
    final controller = context.read<CoachProvidersController>();

    return FuelCard(
      child: Column(
        children: [
          _row(
            context,
            label: l10n.plus_coach_share_habits,
            sub: l10n.plus_coach_share_habits_sub,
            value: settings.shareHabitsWithCoach,
            onChanged: (v) => unawaited(controller.setShareHabits(v)),
          ),
          _row(
            context,
            label: l10n.plus_coach_share_todos,
            sub: l10n.plus_coach_share_todos_sub,
            value: settings.shareTodosWithCoach,
            onChanged: (v) => unawaited(controller.setShareTodos(v)),
          ),
          _row(
            context,
            label: l10n.plus_coach_share_calendar,
            sub: l10n.plus_coach_share_calendar_sub,
            value: settings.shareCalendarWithCoach,
            onChanged: (v) => unawaited(controller.setShareCalendar(v)),
          ),
          _row(
            context,
            label: l10n.plus_coach_share_focus,
            sub: l10n.plus_coach_share_focus_sub,
            value: settings.shareFocusWithCoach,
            onChanged: (v) => unawaited(controller.setShareFocus(v)),
          ),
          _row(
            context,
            label: l10n.plus_coach_share_spending,
            sub: l10n.plus_coach_share_spending_sub,
            value: settings.shareSpendingWithCoach,
            onChanged: (v) => unawaited(controller.setShareSpending(v)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Providers section
// ---------------------------------------------------------------------------

class _ProvidersSection extends StatelessWidget {
  const _ProvidersSection();

  Future<void> _openEditor(BuildContext context, [CoachProvider? provider]) async {
    final saved = await showFuelSheet<bool>(
      context,
      _ProviderSheet(provider: provider),
    );
    if (saved == true && context.mounted) {
      AppSnackbar.success(context, context.l10n.plus_coach_provider_saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller = context.watch<CoachProvidersController>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.providers.isEmpty)
          FuelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.bot, size: 20, color: context.tokens.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.plus_coach_no_provider,
                            style: sheetOptionStyle(context),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.plus_coach_no_provider_sub,
                            style: sheetBodyStyle(
                              context,
                              size: 12.5,
                              color: context.tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          for (final provider in controller.providers) ...[
            _ProviderCard(
              provider: provider,
              onEdit: () => _openEditor(context, provider),
            ),
            const SizedBox(height: 10),
          ],
        FuelButton(
          label: l10n.plus_coach_add_provider,
          icon: LucideIcons.plus,
          tonal: true,
          onPressed: () => _openEditor(context),
        ),
      ],
    );
  }
}

/// l10n text for a [CoachErrorKind] (test-connection result + save errors).
String coachErrorText(
  AppLocalizations l10n,
  CoachErrorKind kind, {
  int? statusCode,
}) =>
    switch (kind) {
      CoachErrorKind.unreachable => l10n.plus_coach_err_unreachable,
      CoachErrorKind.offline => l10n.plus_coach_err_offline,
      CoachErrorKind.keyRejected => l10n.plus_coach_err_key_rejected,
      CoachErrorKind.badUrl => l10n.plus_coach_err_bad_url,
      CoachErrorKind.rateLimited => l10n.plus_coach_err_rate_limited,
      CoachErrorKind.timeout => l10n.plus_coach_err_timeout,
      CoachErrorKind.generic =>
        l10n.plus_coach_err_generic('${statusCode ?? 'error'}'),
    };

/// l10n text for a [CoachProviderError] validation result.
String coachProviderErrorText(
  AppLocalizations l10n,
  CoachProviderError error,
) =>
    switch (error) {
      CoachProviderError.nameRequired => l10n.plus_coach_err_name_required,
      CoachProviderError.modelRequired => l10n.plus_coach_err_model_required,
      CoachProviderError.badUrl => l10n.plus_coach_err_bad_url,
      CoachProviderError.httpsOnly => l10n.plus_coach_err_https_only,
    };

class _ProviderCard extends StatefulWidget {
  const _ProviderCard({required this.provider, required this.onEdit});

  final CoachProvider provider;
  final VoidCallback onEdit;

  @override
  State<_ProviderCard> createState() => _ProviderCardState();
}

class _ProviderCardState extends State<_ProviderCard> {
  bool _testing = false;
  bool? _testOk;
  CoachErrorKind? _testError;
  int? _testStatus;

  CoachProvidersController get _controller =>
      context.read<CoachProvidersController>();

  Future<void> _test() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _testOk = null;
      _testError = null;
      _testStatus = null;
    });
    final provider = widget.provider;
    try {
      final client = await _controller.clientFor(provider);
      if (client == null) {
        // Record exists but its secure key does not — config problem.
        if (mounted) {
          setState(() {
            _testing = false;
            _testOk = false;
            _testError = CoachErrorKind.keyRejected;
          });
        }
        return;
      }
      await client.testConnection();
      if (mounted) {
        setState(() {
          _testing = false;
          _testOk = true;
        });
      }
    } on CoachException catch (e) {
      if (mounted) {
        setState(() {
          _testing = false;
          _testOk = false;
          _testError = e.kind;
          _testStatus = e.statusCode;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _testing = false;
          _testOk = false;
          _testError = CoachErrorKind.generic;
        });
      }
    }
  }

  Future<void> _setActive() async {
    await _controller.setActiveProvider(widget.provider.id);
  }

  Future<void> _delete() async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.plus_coach,
      message: l10n.plus_coach_provider_delete_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !mounted) return;
    await _controller.deleteProvider(widget.provider.id);
    if (mounted) {
      AppSnackbar.success(context, l10n.plus_coach_provider_deleted);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final provider = widget.provider;

    return FuelCard(
      onTap: widget.onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.bot, size: 20, color: context.colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            provider.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetOptionStyle(context),
                          ),
                        ),
                        if (provider.isActive) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.primary
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              l10n.plus_coach_provider_active,
                              style: sheetLabelStyle(
                                context,
                                size: 11,
                                color: context.colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${provider.model} · ${provider.baseUrl}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetBodyStyle(
                        context,
                        size: 12,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (!provider.isActive)
                TextButton(
                  onPressed: _setActive,
                  child: Text(l10n.plus_coach_provider_set_active),
                ),
              TextButton(
                onPressed: _testing ? null : _test,
                child: Text(
                  _testing ? l10n.plus_coach_testing : l10n.plus_coach_test_connection,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: l10n.delete,
                icon: Icon(LucideIcons.trash2, size: 17, color: tokens.muted),
                visualDensity: VisualDensity.compact,
                onPressed: _delete,
              ),
            ],
          ),
          if (_testOk == true)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                l10n.plus_coach_test_ok,
                style: sheetBodyStyle(context, size: 12.5, color: tokens.success),
              ),
            )
          else if (_testOk == false && _testError != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                coachErrorText(l10n, _testError!, statusCode: _testStatus),
                style: sheetBodyStyle(context, size: 12.5, color: tokens.danger),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Provider editor sheet
// ---------------------------------------------------------------------------

class _ProviderSheet extends StatefulWidget {
  const _ProviderSheet({this.provider});

  /// Null → add mode; non-null → edit (blank API key keeps the stored one).
  final CoachProvider? provider;

  @override
  State<_ProviderSheet> createState() => _ProviderSheetState();
}

class _ProviderSheetState extends State<_ProviderSheet> {
  late final TextEditingController _name;
  late final TextEditingController _baseUrl;
  late final TextEditingController _model;
  late final TextEditingController _apiKey;
  String? _error;
  bool _saving = false;

  CoachProvidersController get _controller =>
      context.read<CoachProvidersController>();

  @override
  void initState() {
    super.initState();
    final provider = widget.provider;
    _name = TextEditingController(text: provider?.name ?? '');
    _baseUrl = TextEditingController(text: provider?.baseUrl ?? '');
    _model = TextEditingController(text: provider?.model ?? '');
    _apiKey = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final name = _name.text;
    final baseUrl = _baseUrl.text;
    final model = _model.text;
    final key = _apiKey.text.trim();

    final invalid = validateCoachProvider(
      name: name,
      baseUrl: baseUrl,
      model: model,
    );
    if (invalid != null) {
      setState(() => _error = coachProviderErrorText(l10n, invalid));
      return;
    }
    final editing = widget.provider;
    if (editing == null && key.isEmpty) {
      setState(() => _error = l10n.plus_coach_err_key_required);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      if (editing == null) {
        await _controller.addProvider(
          name: name,
          baseUrl: baseUrl,
          model: model,
          apiKey: key,
        );
      } else {
        await _controller.updateProvider(
          editing.id,
          name: name,
          baseUrl: baseUrl,
          model: model,
          apiKey: key.isEmpty ? null : key,
        );
      }
    } on ArgumentError {
      if (!mounted) return;
      setState(() {
        _error = l10n.plus_coach_err_generic('invalid');
        _saving = false;
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final editing = widget.provider != null;

    return FuelSheetScaffold(
      title: editing ? l10n.plus_coach_edit_provider : l10n.plus_coach_add_provider,
      icon: LucideIcons.bot,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        FuelFieldLabel(l10n.plus_coach_provider_name),
        AppTextField(
          controller: _name,
          hint: l10n.plus_coach_provider_name,
        ),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_coach_provider_base_url),
        AppTextField(
          controller: _baseUrl,
          hint: l10n.plus_coach_provider_base_url_hint,
          keyboardType: TextInputType.url,
        ),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_coach_provider_model),
        AppTextField(
          controller: _model,
          hint: l10n.plus_coach_provider_model,
        ),
        const SizedBox(height: 14),
        FuelFieldLabel(l10n.plus_coach_provider_api_key),
        _ApiKeyField(controller: _apiKey),
        const SizedBox(height: 6),
        Text(
          l10n.plus_coach_provider_api_key_hint,
          style: sheetBodyStyle(context, size: 12, color: context.tokens.muted),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: sheetBodyStyle(context, color: context.tokens.danger),
          ),
        ],
      ],
    );
  }
}

/// Obscured text field matching [AppTextField]'s styling — AppTextField
/// has no `obscureText` option and API keys should not be shoulder-read.
class _ApiKeyField extends StatelessWidget {
  const _ApiKeyField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide.none,
    );
    return TextField(
      controller: controller,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      style: TextStyle(color: context.colors.onSurface, fontSize: 16),
      decoration: InputDecoration(
        hintText: context.l10n.plus_coach_provider_api_key,
        hintStyle: TextStyle(color: context.tokens.muted, fontSize: 16),
        filled: true,
        fillColor: context.colors.surfaceContainerHighest,
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: context.colors.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Chat history — conversation list (plus: multi-chat follow-up)
// ---------------------------------------------------------------------------

/// Ensures a [CoachChatController] is available for the history list —
/// app-wide in production; a local instance backed by LocalStore in
/// isolated tests (same fallback pattern as [CoachSettingsPage]).
class _HistorySection extends StatelessWidget {
  const _HistorySection();

  @override
  Widget build(BuildContext context) {
    try {
      context.read<CoachChatController>();
      return const _HistoryList();
    } on ProviderNotFoundException {
      return ChangeNotifierProvider(
        create: (c) => CoachChatController(
          providers: c.read<CoachProvidersController>(),
        ),
        child: const _HistoryList(),
      );
    }
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList();

  Future<void> _rename(
    BuildContext context,
    CoachConversation conversation,
    CoachChatController controller,
  ) async {
    final title = await showFuelSheet<String>(
      context,
      _RenameConversationSheet(initial: conversation.title),
    );
    if (title == null || title.trim().isEmpty || !context.mounted) return;
    await controller.renameConversation(conversation.id, title);
  }

  Future<void> _delete(
    BuildContext context,
    CoachConversation conversation,
    CoachChatController controller,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.plus_coach_delete_conversation,
      message: l10n.plus_coach_delete_conversation_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !context.mounted) return;
    await controller.deleteConversation(conversation.id);
  }

  Future<void> _actions(
    BuildContext context,
    CoachConversation conversation,
    CoachChatController controller,
  ) async {
    final l10n = context.l10n;
    final choice = await showFuelSheet<String>(
      context,
      _ConversationActionsSheet(
        title: conversation.title.isEmpty
            ? l10n.plus_coach_new_chat
            : conversation.title,
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'rename') {
      await _rename(context, conversation, controller);
    } else if (choice == 'delete') {
      await _delete(context, conversation, controller);
    }
  }

  Future<void> _deleteAll(
    BuildContext context,
    CoachChatController controller,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.plus_coach_delete_all_history,
      message: l10n.plus_coach_delete_all_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !context.mounted) return;
    await controller.deleteAllHistory();
    if (context.mounted) {
      AppSnackbar.success(context, l10n.plus_coach_history_cleared);
    }
  }

  String _subtitle(BuildContext context, CoachConversation c, int count) {
    final l10n = context.l10n;
    // plus: a corrupt timestamp must not take the whole history list
    // down — fall back to the message count alone.
    try {
      final locale = Localizations.localeOf(context).toString();
      final date = DateFormat.yMMMd(locale).format(
        DateTime.fromMillisecondsSinceEpoch(c.updatedAtMs),
      );
      return '$date · ${l10n.plus_coach_messages_count(count)}';
    } catch (_) {
      return l10n.plus_coach_messages_count(count);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // plus: error boundary — one bad record must never blank the chat
    // history; the card offers tap-to-retry via controller.reload().
    final CoachChatController controller;
    final List<CoachConversation> conversations;
    try {
      controller = context.watch<CoachChatController>();
      conversations = controller.conversations;
    } catch (error) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: CoachLoadErrorCard(
          error: error,
          onRetry: () => context.read<CoachChatController>().reload(),
        ),
      );
    }

    if (conversations.isEmpty) {
      return FuelCard(
        child: Row(
          children: [
            Icon(LucideIcons.messagesSquare,
                size: 20, color: context.tokens.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l10n.plus_coach_no_chats,
                style: sheetBodyStyle(
                  context,
                  size: 13,
                  color: context.tokens.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final conversation in conversations)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Dismissible(
              key: ValueKey('coach-conv-${conversation.id}'),
              direction: DismissDirection.endToStart,
              confirmDismiss: (_) => showAppConfirmDialog(
                context,
                title: context.l10n.plus_coach_delete_conversation,
                message: context.l10n.plus_coach_delete_conversation_confirm,
                confirmLabel: context.l10n.delete,
                icon: LucideIcons.trash2,
              ),
              onDismissed: (_) =>
                  controller.deleteConversation(conversation.id),
              background: Container(
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(end: 20),
                decoration: BoxDecoration(
                  color: context.tokens.danger.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  LucideIcons.trash2,
                  color: context.tokens.danger,
                  size: 20,
                ),
              ),
              child: GestureDetector(
                onLongPress: () =>
                    _actions(context, conversation, controller),
                child: FuelCard(
                  onTap: () => HomeShell.openCoach(conversation.id),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.messageSquare,
                        size: 20,
                        color: context.colors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              conversation.title.isEmpty
                                  ? l10n.plus_coach_new_chat
                                  : conversation.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sheetOptionStyle(context),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _subtitle(
                                context,
                                conversation,
                                controller.messageCountFor(conversation.id),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sheetBodyStyle(
                                context,
                                size: 12,
                                color: context.tokens.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 18,
                        color: context.tokens.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        FuelButton(
          label: l10n.plus_coach_delete_all_history,
          icon: LucideIcons.trash2,
          tonal: true,
          onPressed: () => _deleteAll(context, controller),
        ),
      ],
    );
  }
}

/// Long-press action sheet: rename or delete the conversation.
class _ConversationActionsSheet extends StatelessWidget {
  const _ConversationActionsSheet({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget action(String value, IconData icon, String label) => ListTile(
          leading: Icon(icon, size: 20, color: context.colors.primary),
          title: Text(label, style: sheetOptionStyle(context)),
          onTap: () => Navigator.of(context).pop(value),
        );
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sheetHeadingStyle(context, size: 15),
              ),
            ),
          ),
          action('rename', LucideIcons.pencil, l10n.plus_coach_rename),
          action('delete', LucideIcons.trash2,
              l10n.plus_coach_delete_conversation),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Rename sheet — pops with the trimmed new title (null on cancel).
class _RenameConversationSheet extends StatefulWidget {
  const _RenameConversationSheet({required this.initial});

  final String initial;

  @override
  State<_RenameConversationSheet> createState() =>
      _RenameConversationSheetState();
}

class _RenameConversationSheetState
    extends State<_RenameConversationSheet> {
  late final TextEditingController _title;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    final value = _title.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelSheetScaffold(
      title: l10n.plus_coach_rename_title,
      icon: LucideIcons.pencil,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        AppTextField(
          controller: _title,
          hint: l10n.plus_coach_new_chat,
          maxLines: 1,
        ),
      ],
    );
  }
}
