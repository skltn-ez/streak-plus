import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/responsive.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/pages/coach_settings_page.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/coach/widgets/coach_briefing_card.dart';
import 'package:streak/features/coach/widgets/coach_kit.dart';
import 'package:streak/features/coach/widgets/coach_message_bubble.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';

/// The Coach segment of Insights (phase-coach §5): the daily-briefing
/// card pinned at the top, then the persisted chat thread from
/// `plus_coach_messages`, the composer, streaming deltas, retry/stop,
/// suggestion confirm cards and "Clear history". This is the ONLY coach
/// surface — no entry points exist on other screens.
class CoachChatPage extends StatelessWidget {
  const CoachChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<CoachChatController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // plus: the daily briefing lives here — hidden without a
        // configured provider; generation only on an explicit tap.
        Padding(
          padding: EdgeInsets.fromLTRB(
            16 + MediaQuery.paddingOf(context).left,
            8,
            16 + MediaQuery.paddingOf(context).right,
            0,
          ),
          child: const CoachBriefingCard(),
        ),
        Expanded(child: CoachChatView(controller: controller)),
      ],
    );
  }
}

class CoachChatView extends StatefulWidget {
  const CoachChatView({super.key, required this.controller});

  final CoachChatController controller;

  @override
  State<CoachChatView> createState() => _CoachChatViewState();
}

class _CoachChatViewState extends State<CoachChatView> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  // plus: keep the tail pinned while the composer grows or the keyboard
  // opens — but never yank the list when the user scrolled up to read.
  bool _stickToBottom = true;
  double _lastInset = 0;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInputChanged);
    _scroll.addListener(_onScroll);
    _focus.addListener(_onComposerFocus);
    // plus: consume a pending "open this conversation" request from the
    // settings Chat history list (survives until the Coach segment is
    // built, so it also works on first visit).
    CoachChatController.openConversationRequest.addListener(_consumeOpen);
    _consumeOpen();
  }

  @override
  void dispose() {
    CoachChatController.openConversationRequest
        .removeListener(_consumeOpen);
    _input.removeListener(_onInputChanged);
    _input.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _focus.removeListener(_onComposerFocus);
    _focus.dispose();
    super.dispose();
  }

  // plus: a user-driven scroll (not the programmatic tail-pinning) folds
  // the expanded daily briefing.
  bool _onUserScroll(UserScrollNotification notification) {
    CoachChatController.briefingCollapseSignal.value++;
    return false;
  }

  void _onComposerFocus() {
    if (_focus.hasFocus) {
      CoachChatController.briefingCollapseSignal.value++;
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    _stickToBottom =
        position.maxScrollExtent - position.pixels < 96;
  }

  void _onInputChanged() {
    if (_stickToBottom) _jumpToEnd();
  }

  void _consumeOpen() {
    final request = CoachChatController.openConversationRequest;
    final id = request.value;
    if (id == null) return;
    request.value = null;
    widget.controller.openConversation(id);
  }

  void _jumpToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _stickToBottom = true;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    await sendCoachMessage(context, widget.controller, text);
    _jumpToEnd();
  }

  @override
  Widget build(BuildContext context) {
    // plus: keyboard opening shrinks the viewport — keep the last message
    // visible when the user was already at the tail.
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset > _lastInset && _stickToBottom) _jumpToEnd();
    _lastInset = inset;

    final l10n = context.l10n;
    final controller = widget.controller;
    final name = context
        .watch<CoachProvidersController>()
        .coachSettings
        .coachName;
    // plus: the header names the ACTIVE conversation; a fresh chat shows
    // the generic label until the first message titles it.
    final conversationTitle = controller.activeConversation?.title ?? '';
    final headerTitle = conversationTitle.isNotEmpty
        ? conversationTitle
        : l10n.plus_coach_new_chat;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        // Keep the tail pinned while a reply streams in.
        if (controller.isSending || controller.streamingText != null) {
          _jumpToEnd();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                20 + MediaQuery.paddingOf(context).left,
                10,
                20 + MediaQuery.paddingOf(context).right,
                4,
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.sparkles,
                    size: 16,
                    color: context.colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sheetHeadingStyle(context, size: 15),
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.plus_coach_new_chat,
                    icon: const Icon(LucideIcons.messageSquarePlus, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: controller.isSending
                        ? null
                        : controller.startNewChat,
                  ),
                ],
              ),
            ),
            Expanded(
              child: NotificationListener<UserScrollNotification>(
                onNotification: _onUserScroll,
                child: _body(context, l10n, controller, name),
              ),
            ),
            _Composer(
              controller: _input,
              focusNode: _focus,
              hint: l10n.plus_coach_input_hint(name),
              sending: controller.isSending,
              canSend: controller.hasProvider,
              onSend: _send,
              onStop: controller.stop,
            ),
          ],
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    CoachChatController controller,
    String name,
  ) {
    if (!controller.hasProvider) {
      return _NoProvider(l10n: l10n);
    }
    // plus: error boundary — a failure reading/rendering stored chats
    // shows a retry card instead of the release-mode grey ErrorWidget.
    final List<CoachChatMessage> messages;
    final String? streaming;
    try {
      messages = controller.messages;
      streaming = controller.streamingText;
    } catch (error) {
      return CoachLoadErrorCard(
        error: error,
        onRetry: controller.reload,
      );
    }
    final empty =
        messages.isEmpty && !controller.isSending && streaming == null;

    if (empty) {
      // plus: centers when there's room, scrolls when the keyboard and
      // briefing card squeeze the viewport.
      return LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.sparkles,
                      size: 34,
                      color: context.colors.primary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.plus_coach_chat_empty_title,
                      textAlign: TextAlign.center,
                      style: sheetHeadingStyle(context, size: 17),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.plus_coach_chat_empty_sub,
                      textAlign: TextAlign.center,
                      style: sheetBodyStyle(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final wide = isWideLayout(context);
    return ListView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(
        wide ? 24 : 16,
        12,
        wide ? 24 : 16,
        12,
      ),
      children: [
        for (final message in messages)
          CoachMessageBubble(message: message, controller: controller),
        // In-flight reply: live partial text as an assistant bubble, or
        // the "thinking" hint until the first delta arrives.
        if (streaming != null && streaming.isNotEmpty)
          CoachMessageBubble(
            message: CoachChatMessage.create(
              role: CoachChatMessage.roleAssistant,
              content: streaming,
              localDate: _todayKey,
            ),
            controller: controller,
          )
        else if (controller.isSending)
          Padding(
            padding: const EdgeInsets.only(bottom: 10, right: 40),
            child: Text(
              l10n.plus_coach_thinking(name),
              style: sheetBodyStyle(context, size: 12.5),
            ),
          ),
      ],
    );
  }

  String get _todayKey => fuelDayKey(AppClock.today());
}

/// Zero-provider state (phase-coach §1): honest setup card pointing to
/// the coach settings — the rest of the app is unaffected.
class _NoProvider extends StatelessWidget {
  const _NoProvider({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    // plus: same scrollable-center treatment as the chat empty state.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.sparkles,
                    size: 34,
                    color: context.tokens.muted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.plus_coach_no_provider_title,
                    textAlign: TextAlign.center,
                    style: sheetHeadingStyle(context, size: 17),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.plus_coach_no_provider_chat_sub,
                    textAlign: TextAlign.center,
                    style: sheetBodyStyle(context),
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(
                    onPressed: () =>
                        AppNavigator.push(const CoachSettingsPage()),
                    icon: const Icon(LucideIcons.settings, size: 16),
                    label: Text(l10n.plus_coach_open_settings),
                    style: TextButton.styleFrom(
                      foregroundColor: context.colors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Composer row: multiline field + send/stop button. Send is disabled
/// without an active provider (the empty state above explains why).
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.sending,
    required this.canSend,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final bool sending;
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = context.colors;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // plus: the tab bar floats ~88px above the gesture inset — the
    // composer must end above it; with the keyboard open it rides the
    // keyboard instead.
    final bottom = keyboard > 0
        ? keyboard + 10
        : MediaQuery.viewPaddingOf(context).bottom + 88;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottom),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      // plus: a single-line rounded pill (~52px) that grows only as the
      // text wraps, up to 5 lines, then scrolls inside; the send/stop
      // button lives inside the pill on the right.
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                // plus: single line that grows to ~5 lines before scrolling.
                minLines: 1,
                maxLines: 5,
                style: TextStyle(color: scheme.onSurface, fontSize: 16),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(
                    color: context.tokens.muted,
                    fontSize: 16,
                  ),
                  filled: false,
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 15,
                  ),
                ),
              ),
            ),
            sending
                ? IconButton.filled(
                    onPressed: onStop,
                    icon: const Icon(LucideIcons.square, size: 16),
                    tooltip: l10n.plus_coach_stop,
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      padding: const EdgeInsets.all(10),
                      minimumSize: const Size(0, 0),
                    ),
                  )
                : IconButton.filled(
                    onPressed: canSend ? onSend : null,
                    icon: const Icon(LucideIcons.send, size: 18),
                    tooltip: l10n.plus_coach_send,
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      disabledBackgroundColor: scheme.surface,
                      disabledForegroundColor: context.tokens.muted,
                      padding: const EdgeInsets.all(10),
                      minimumSize: const Size(0, 0),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}
