import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_report.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/features/coach/pages/coach_chat_page.dart';
import 'package:streak/features/coach/widgets/coach_briefing_card.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';

import '../support/app_harness.dart';

Future<void> _seedCoachProvider() async {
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

  group('CoachBriefingCard', () {
    testWidgets('hidden entirely without a provider', (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(body: CoachBriefingCard()),
      );
      expect(find.text('Daily briefing'), findsNothing);
      expect(find.text('Generate briefing'), findsNothing);
    });

    testWidgets('offers generation when no report is cached', (tester) async {
      await tester.runAsync(_seedCoachProvider);
      await pumpScreen(
        tester,
        const Scaffold(body: CoachBriefingCard()),
      );
      expect(find.text('Daily briefing'), findsOneWidget);
      expect(find.text('Generate briefing'), findsOneWidget);
    });

    testWidgets('shows the cached report and a stale Refresh', (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
          // Wrong fingerprint → the card must offer Refresh.
          contextFingerprint: 'stale',
          generatedAtMs: DateTime.now().millisecondsSinceEpoch,
          providerName: 'P',
        ));
      });
      await pumpScreen(
        tester,
        const Scaffold(body: CoachBriefingCard()),
      );
      expect(find.text('Brief text here'), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);
    });
  });

  group('CoachChatPage', () {
    testWidgets('zero-provider state with disabled composer', (tester) async {
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('Set up your coach first'), findsOneWidget);
      final send = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, LucideIcons.send),
      );
      expect(send.onPressed, isNull);
    });

    testWidgets('empty state and enabled composer with a provider',
        (tester) async {
      await tester.runAsync(_seedCoachProvider);
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('Ask your coach anything'), findsOneWidget);
      final send = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, LucideIcons.send),
      );
      expect(send.onPressed, isNotNull);
    });

    testWidgets('stored messages render as bubbles', (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        final conversation = CoachConversation.create(title: 'Hello');
        await LocalStore.writeCoachConversation(conversation);
        await LocalStore.writeCoachMessage(CoachChatMessage.create(
          role: CoachChatMessage.roleUser,
          content: 'Hello coach',
          createdAtMs: 1,
          localDate: '2025-01-01',
          conversationId: conversation.id,
        ));
        await LocalStore.writeCoachMessage(CoachChatMessage.create(
          role: CoachChatMessage.roleAssistant,
          content: 'Hi! How can I help?',
          createdAtMs: 2,
          localDate: '2025-01-01',
          conversationId: conversation.id,
        ));
      });
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('Hello coach'), findsOneWidget);
      expect(find.text('Hi! How can I help?'), findsOneWidget);
    });
  });

  // plus: phase 4 follow-up — the coach lives only in Insights → Coach;
  // there are no ✨ sheet entry points on other screens anymore.
}
