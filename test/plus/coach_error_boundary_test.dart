import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_report.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/features/coach/pages/coach_chat_page.dart';
import 'package:streak/features/coach/pages/coach_settings_page.dart';
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/state/coach_providers_controller.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/habits/data/habit_note.dart';
import 'package:streak/services/plus/secure_key_store.dart';

import '../support/app_harness.dart';

class _MemoryKeyStore extends SecureKeyStore {
  final map = <String, String>{};
  @override
  Future<String?> readKey(String providerId) async => map[providerId];
  @override
  Future<void> writeKey(String providerId, String key) async =>
      map[providerId] = key;
  @override
  Future<void> deleteKey(String providerId) async => map.remove(providerId);
}

/// messages getter blows up — exercises the chat-body error boundary.
class _ThrowingMessagesController extends CoachChatController {
  _ThrowingMessagesController({required CoachProvidersController providers})
      : super(providers: providers, persist: false);
  @override
  List<CoachChatMessage> get messages => throw StateError('boom');
}

/// conversations getter blows up — exercises the history-list boundary.
class _ThrowingConversationsController extends CoachChatController {
  _ThrowingConversationsController() : super(persist: false);
  @override
  List<CoachConversation> get conversations =>
      throw StateError('boom');
}

Future<void> _seedProvider() async {
  await LocalStore.writeCoachProvider(
    CoachProvider.create(
      name: 'P',
      baseUrl: 'https://fake.test/v1',
      model: 'm',
    ).copyWith(isActive: true),
  );
  await LocalStore.writeCoachSettings(const CoachSettings(
    coachName: 'Sage',
    disclosureAcceptedAt: 1,
    updatedAt: 1,
  ));
}

void main() {
  useEmptyStore();

  group('old-format coach data', () {
    testWidgets('pre-conversations messages migrate and render in chat',
        (tester) async {
      await tester.runAsync(() async {
        await _seedProvider();
        // Rows written before the conversations feature: no
        // conversationId — stored maps simply lack the key.
        await LocalStore.writeCoachMessage(CoachChatMessage.create(
          role: CoachChatMessage.roleUser,
          content: 'hello from the old format',
          localDate: '2025-11-30',
        ));
        await LocalStore.writeCoachMessage(CoachChatMessage.create(
          role: CoachChatMessage.roleAssistant,
          content: 'old reply here',
          localDate: '2025-11-30',
        ));
        await LocalStore.migrateCoachConversations();
      });

      // Insights → Coach renders the migrated thread (the text shows
      // twice: conversation-title header + the user bubble).
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('hello from the old format'), findsWidgets);
      expect(find.text('old reply here'), findsOneWidget);
    });

    testWidgets('migrated chat appears in settings chat history',
        (tester) async {
      await tester.runAsync(() async {
        await _seedProvider();
        await LocalStore.writeCoachMessage(CoachChatMessage.create(
          role: CoachChatMessage.roleUser,
          content: 'history seed message',
          localDate: '2025-11-30',
        ));
        await LocalStore.migrateCoachConversations();
      });

      // Settings → AI coach → Chat history lists the migrated chat,
      // titled from the first user message.
      await pumpScreen(tester, const CoachSettingsPage());
      await tester.scrollUntilVisible(
        find.text('history seed message'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('history seed message'), findsWidgets);
    });
  });

  group('coach error boundary', () {
    testWidgets('malformed habit-note date cannot crash the briefing card',
        (tester) async {
      await tester.runAsync(() async {
        await _seedProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
          contextFingerprint: 'stale',
          generatedAtMs: DateTime.now().millisecondsSinceEpoch,
          providerName: 'P',
        ));
        // A corrupt stored note date used to throw inside
        // _snapshotInput → isBriefingStale → card build.
        await LocalStore.writeNote(HabitNote(
          id: 'n1',
          habitId: 'h1',
          date: 'not-a-date',
          type: NoteType.note,
          text: 'x',
          createdAt: DateTime(2025, 1, 1),
        ));
      });

      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('Brief text here'), findsOneWidget);
      expect(find.text("Couldn't load chats"), findsNothing);
    });

    testWidgets('chat body shows retry card when messages fail',
        (tester) async {
      await tester.runAsync(_seedProvider);
      final providers = CoachProvidersController(keyStore: _MemoryKeyStore());
      addTearDown(providers.dispose);
      await pumpScreen(
        tester,
        Scaffold(
          body: CoachChatView(
            controller: _ThrowingMessagesController(providers: providers),
          ),
        ),
      );
      expect(find.text("Couldn't load chats"), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('chat history shows retry card when conversations fail',
        (tester) async {
      await tester.runAsync(_seedProvider);
      await pumpScreen(
        tester,
        ChangeNotifierProvider<CoachChatController>.value(
          value: _ThrowingConversationsController(),
          child: const CoachSettingsPage(),
        ),
      );
      await tester.scrollUntilVisible(
        find.text("Couldn't load chats"),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text("Couldn't load chats"), findsOneWidget);
    });
  });
}
