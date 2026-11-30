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
import 'package:streak/features/coach/state/coach_chat_controller.dart';
import 'package:streak/features/coach/widgets/coach_briefing_card.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';

import '../support/app_harness.dart';

/// plus: the briefing card cross-fades via AnimatedCrossFade, which keeps
/// the hidden child mounted at opacity 0 — finders still see it, so
/// visibility assertions read the nearest FadeTransition's opacity.
double _opacityOf(WidgetTester tester, String text) {
  final ancestor = find.ancestor(
    of: find.text(text),
    matching: find.byType(FadeTransition),
  );
  return tester.widget<FadeTransition>(ancestor.first).opacity.value;
}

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

    // plus: briefing collapse — after today's briefing was read once the
    // card folds to a one-line "tap to read" row; tapping expands it in
    // place and the read marker persists for the day.
    testWidgets('read briefing collapses to a one-line row', (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
          contextFingerprint: 'stale',
          generatedAtMs: DateTime.now().millisecondsSinceEpoch,
          providerName: 'P',
        ));
        await LocalStore.writeSetting(
          'coachBriefingReadDay',
          fuelDayKey(AppClock.today()),
        );
      });
      await pumpScreen(
        tester,
        const Scaffold(body: CoachBriefingCard()),
      );
      expect(find.text('Daily briefing · tap to read'), findsOneWidget);
      expect(_opacityOf(tester, 'Brief text here'), 0);
      expect(_opacityOf(tester, 'Refresh'), 0);

      await tester.tap(find.text('Daily briefing · tap to read'));
      await tester.pumpAndSettle();
      expect(find.text('Brief text here'), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);
    });

    testWidgets('unread briefing shows expanded and marks itself read',
        (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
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

      // The first expanded display writes today's read marker, so the
      // next visit starts collapsed.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(
        LocalStore.setting('coachBriefingReadDay', ''),
        fuelDayKey(AppClock.today()),
      );
    });

    // plus: auto-collapse — the expanded briefing folds on an outside
    // tap, a chat scroll, composer focus and a Stats|Coach segment
    // switch (or a tab switch, via TickerMode).
    Future<void> seedExpandedBriefing(WidgetTester tester) =>
        tester.runAsync(() async {
          await _seedCoachProvider();
          await LocalStore.writeCoachReport(CoachReport(
            id: 'r1',
            kind: CoachReport.kindDailyBriefing,
            localDate: fuelDayKey(AppClock.today()),
            content: 'Brief text here',
            contextFingerprint: 'stale',
            generatedAtMs: DateTime.now().millisecondsSinceEpoch,
            providerName: 'P',
          ));
        });

    testWidgets('collapses on a tap outside the card', (tester) async {
      await seedExpandedBriefing(tester);
      await pumpScreen(
        tester,
        const Scaffold(
          body: Column(
            children: [
              CoachBriefingCard(),
              Expanded(child: Center(child: Text('chat area'))),
            ],
          ),
        ),
      );
      expect(find.text('Brief text here'), findsOneWidget);

      // A tap inside the card (the briefing text) keeps it open.
      await tester.tap(find.text('Brief text here'));
      await tester.pumpAndSettle();
      expect(find.text('Brief text here'), findsOneWidget);

      await tester.tap(find.text('chat area'));
      await tester.pumpAndSettle();
      expect(_opacityOf(tester, 'Brief text here'), 0);
      expect(find.text('Daily briefing · tap to read'), findsOneWidget);
    });

    testWidgets('collapses when the Insights segment switches away',
        (tester) async {
      await seedExpandedBriefing(tester);
      await pumpScreen(
        tester,
        const Scaffold(body: CoachBriefingCard()),
      );
      expect(find.text('Brief text here'), findsOneWidget);

      // Simulate the pager reporting Coach (1) then Stats (0).
      CoachChatController.insightsSegment.value = 1;
      await tester.pump();
      CoachChatController.insightsSegment.value = 0;
      await tester.pumpAndSettle();

      expect(_opacityOf(tester, 'Brief text here'), 0);
      expect(find.text('Daily briefing · tap to read'), findsOneWidget);
      addTearDown(() => CoachChatController.insightsSegment.value = 0);
    });

    testWidgets('collapses when the composer gains focus', (tester) async {
      await seedExpandedBriefing(tester);
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('Brief text here'), findsOneWidget);

      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      expect(_opacityOf(tester, 'Brief text here'), 0);
      expect(find.text('Daily briefing · tap to read'), findsOneWidget);
    });

    testWidgets('collapses when the chat is scrolled', (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
          contextFingerprint: 'stale',
          generatedAtMs: DateTime.now().millisecondsSinceEpoch,
          providerName: 'P',
        ));
        final conversation = CoachConversation.create(title: 'Chat');
        await LocalStore.writeCoachConversation(conversation);
        for (var i = 0; i < 30; i++) {
          await LocalStore.writeCoachMessage(CoachChatMessage.create(
            role: CoachChatMessage.roleUser,
            content: 'message $i',
            createdAtMs: i,
            localDate: '2025-01-01',
            conversationId: conversation.id,
          ));
        }
      });
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));
      expect(find.text('Brief text here'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();

      expect(_opacityOf(tester, 'Brief text here'), 0);
      expect(find.text('Daily briefing · tap to read'), findsOneWidget);
    });

    // plus: the expand/collapse swap animates (~250 ms, standard ease)
    // instead of jumping — size, fade and chevron move together.
    testWidgets('expand and collapse animate instead of jumping',
        (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
          contextFingerprint: 'stale',
          generatedAtMs: DateTime.now().millisecondsSinceEpoch,
          providerName: 'P',
        ));
        await LocalStore.writeSetting(
          'coachBriefingReadDay',
          fuelDayKey(AppClock.today()),
        );
      });
      await pumpScreen(
        tester,
        const Scaffold(body: CoachBriefingCard()),
      );
      expect(_opacityOf(tester, 'Brief text here'), 0);
      final collapsedHeight =
          tester.getSize(find.byType(AnimatedCrossFade)).height;

      await tester.tap(find.text('Daily briefing · tap to read'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Mid-flight: fading in, height between the two states.
      final midOpacity = _opacityOf(tester, 'Brief text here');
      expect(midOpacity, greaterThan(0));
      expect(midOpacity, lessThan(1));
      final midHeight =
          tester.getSize(find.byType(AnimatedCrossFade)).height;
      expect(midHeight, greaterThan(collapsedHeight));

      await tester.pumpAndSettle();
      expect(_opacityOf(tester, 'Brief text here'), 1);
      final expandedHeight =
          tester.getSize(find.byType(AnimatedCrossFade)).height;
      expect(expandedHeight, greaterThan(collapsedHeight));

      await tester.tap(find.byTooltip('Hide briefing'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final closingOpacity = _opacityOf(tester, 'Brief text here');
      expect(closingOpacity, lessThan(1));
      expect(closingOpacity, greaterThan(0));
      final closingHeight =
          tester.getSize(find.byType(AnimatedCrossFade)).height;
      expect(closingHeight, lessThan(expandedHeight));

      await tester.pumpAndSettle();
      expect(_opacityOf(tester, 'Brief text here'), 0);
      expect(
        tester.getSize(find.byType(AnimatedCrossFade)).height,
        collapsedHeight,
      );
    });

    testWidgets('reduce-motion swaps instantly', (tester) async {
      await tester.runAsync(() async {
        await _seedCoachProvider();
        await LocalStore.writeCoachReport(CoachReport(
          id: 'r1',
          kind: CoachReport.kindDailyBriefing,
          localDate: fuelDayKey(AppClock.today()),
          content: 'Brief text here',
          contextFingerprint: 'stale',
          generatedAtMs: DateTime.now().millisecondsSinceEpoch,
          providerName: 'P',
        ));
        await LocalStore.writeSetting(
          'coachBriefingReadDay',
          fuelDayKey(AppClock.today()),
        );
      });
      await pumpScreen(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: true),
            child: const Scaffold(body: CoachBriefingCard()),
          ),
        ),
      );
      // Reduce-motion mounts only the visible card — plain finders.
      expect(find.text('Brief text here'), findsNothing);

      await tester.tap(find.text('Daily briefing · tap to read'));
      // A single pump — no settle — must already show the expanded card.
      await tester.pump();
      expect(find.text('Brief text here'), findsOneWidget);
      expect(find.text('Daily briefing · tap to read'), findsNothing);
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

    // plus: composer — grows to ~5 lines, send stays inside on the right,
    // clears the floating nav bar and rides the keyboard.
    testWidgets('composer clears the floating nav bar', (tester) async {
      await tester.runAsync(_seedCoachProvider);
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.maxLines, 5);

      final screenBottom =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final send = find.widgetWithIcon(IconButton, LucideIcons.send);
      // The nav bar floats up to ~76px + 12px offset above the bottom
      // inset; the composer must end above it.
      expect(
        tester.getBottomRight(send).dy,
        lessThan(screenBottom - 80),
      );
    });

    testWidgets('composer rides the keyboard', (tester) async {
      await tester.runAsync(_seedCoachProvider);
      // plus: the home shell uses resizeToAvoidBottomInset: false — the
      // composer lifts itself via viewInsets instead.
      await pumpScreen(
        tester,
        const Scaffold(
          resizeToAvoidBottomInset: false,
          body: CoachChatPage(),
        ),
      );

      final send = find.widgetWithIcon(IconButton, LucideIcons.send);
      final before = tester.getBottomRight(send).dy;

      tester.view.viewInsets =
          FakeViewPadding(bottom: 400 * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();

      final screenBottom =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final after = tester.getBottomRight(send).dy;
      expect(after, lessThan(before - 300));
      expect(after, greaterThan(screenBottom - 500));
      expect(after, lessThan(screenBottom - 300));
    });

    // plus: composer pill — a single-line rounded pill (~52px) with the
    // send button inside on the right; it grows only as the text wraps,
    // up to 5 lines, then scrolls internally.
    testWidgets('composer is a pill with send inside', (tester) async {
      await tester.runAsync(_seedCoachProvider);
      await pumpScreen(tester, const Scaffold(body: CoachChatPage()));

      Finder pill() => find.ancestor(
            of: find.byType(TextField),
            matching: find.byWidgetPredicate((w) {
              if (w is! Container) return false;
              final d = w.decoration;
              return d is BoxDecoration && d.borderRadius != null;
            }),
          );

      expect(pill(), findsOneWidget);
      expect(
        find.descendant(
          of: pill(),
          matching: find.widgetWithIcon(IconButton, LucideIcons.send),
        ),
        findsOneWidget,
      );

      final single = tester.getSize(pill()).height;
      expect(single, greaterThanOrEqualTo(48));
      expect(single, lessThanOrEqualTo(60));

      // Wrapped text grows the pill…
      await tester.enterText(
        find.byType(TextField),
        'one\ntwo\nthree\nfour',
      );
      await tester.pump();
      final grown = tester.getSize(pill()).height;
      expect(grown, greaterThan(single));

      // …but it stops at 5 lines and scrolls internally instead.
      await tester.enterText(
        find.byType(TextField),
        List.filled(12, 'line').join('\n'),
      );
      await tester.pump();
      final capped = tester.getSize(pill()).height;
      expect(capped, lessThan(200));
      await tester.enterText(
        find.byType(TextField),
        List.filled(30, 'line').join('\n'),
      );
      await tester.pump();
      expect(tester.getSize(pill()).height, capped);
    });
  });

  // plus: phase 4 follow-up — the coach lives only in Insights → Coach;
  // there are no ✨ sheet entry points on other screens anymore.
}
