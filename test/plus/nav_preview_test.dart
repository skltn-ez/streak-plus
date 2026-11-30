import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/app/classic_nav_bar.dart';
import 'package:streak/app/home_shell.dart';
import 'package:streak/app/plan_page.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';
import 'package:streak/features/habits/pages/home_page.dart';
import 'package:streak/features/wallet/pages/wallet_page.dart';

import '../support/app_harness.dart';

// plus: nav-bar slide-to-preview — drag across the floating bar switches
// the page live, haptic tick per crossing, vertical escape cancels.

Finder navIcon(IconData icon) => find.descendant(
      of: find.byType(ClassicNavBar),
      matching: find.byIcon(icon),
    );

int barIndex(WidgetTester tester) =>
    tester.widget<ClassicNavBar>(find.byType(ClassicNavBar)).index;

// plus: the carousel keeps TickerMode enabled only on the active tab, so
// this tells which tab's page is actually on screen mid-drag.
bool tabActive(WidgetTester tester, Type page) {
  final element = tester.element(find.byType(page, skipOffstage: false));
  return element.findAncestorWidgetOfExactType<TickerMode>()?.enabled ??
      false;
}

void main() {
  useEmptyStore();

  testWidgets('dragging across the bar previews Plan and Fuel, lands on Wallet',
      (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(tester, const HomeShell());

    final bar = tester.getRect(find.byType(ClassicNavBar));
    final start = tester.getCenter(navIcon(LucideIcons.house));
    final gesture = await tester.startGesture(
      Offset(start.dx, bar.center.dy),
    );

    // plus: ~45px steps cross one 70px slot each — first into Plan.
    // The 60ms pump lets the 200ms carousel slide bring the page in.
    await gesture.moveBy(const Offset(45, 0));
    await tester.pump(const Duration(milliseconds: 60));
    expect(barIndex(tester), 1, reason: 'finger over Plan previews it');
    expect(tabActive(tester, PlanPage), isTrue);

    await gesture.moveBy(const Offset(45, 0));
    await tester.pump(const Duration(milliseconds: 60));
    expect(barIndex(tester), 1);

    await gesture.moveBy(const Offset(45, 0));
    await tester.pump(const Duration(milliseconds: 60));
    expect(barIndex(tester), 2, reason: 'crossing Fuel previews it too');
    expect(tabActive(tester, FuelPage), isTrue);

    await gesture.moveBy(const Offset(45, 0));
    await tester.pump(const Duration(milliseconds: 60));
    expect(barIndex(tester), 3, reason: 'Wallet is under the finger');

    await gesture.up();
    await tester.pumpAndSettle();

    expect(barIndex(tester), 3);
    expect(find.byType(WalletPage), findsOneWidget);
    expect(tabActive(tester, WalletPage), isTrue);
  });

  testWidgets('dragging off the bar and lifting cancels back to Today',
      (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(tester, const HomeShell());

    final bar = tester.getRect(find.byType(ClassicNavBar));
    final start = tester.getCenter(navIcon(LucideIcons.house));
    final gesture = await tester.startGesture(
      Offset(start.dx, bar.center.dy),
    );

    await gesture.moveBy(const Offset(135, 0));
    await tester.pump();
    expect(barIndex(tester), greaterThan(0), reason: 'preview left Today');

    // plus: escape vertically well past the 48px threshold, then lift.
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(barIndex(tester), 0, reason: 'cancel returns to the start tab');
    expect(tabActive(tester, HomePage), isTrue);
  });

  testWidgets('a normal tap still switches tabs instantly', (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(tester, const HomeShell());

    await tester.tap(navIcon(LucideIcons.wallet));
    await tester.pumpAndSettle();

    expect(barIndex(tester), 3);
    expect(find.byType(WalletPage), findsOneWidget);
  });

  testWidgets('reduce-motion switches instantly without sliding',
      (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(tester, const HomeShell());

    final dispatcher =
        TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() => dispatcher.clearAccessibilityFeaturesTestValue());
    await tester.pump();

    final bar = tester.getRect(find.byType(ClassicNavBar));
    final start = tester.getCenter(navIcon(LucideIcons.house));
    final gesture = await tester.startGesture(
      Offset(start.dx, bar.center.dy),
    );

    await gesture.moveBy(const Offset(225, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(barIndex(tester), 3);
    expect(find.byType(WalletPage), findsOneWidget);
  });
}
