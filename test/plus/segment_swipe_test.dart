import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/app/plan_page.dart';
import 'package:streak/core/widgets/segment_pager.dart';
import 'package:streak/core/widgets/view_selector.dart';
import 'package:streak/features/fuel/pages/fuel_page.dart';

import '../support/app_harness.dart';

// plus: SegmentPager — horizontal swipes switch tab segments synced with
// the segmented control, taps still work, inner horizontal scrollers keep
// their own gestures, and reduce-motion makes taps jump instantly.
void main() {
  useEmptyStore();

  double pageOf(WidgetTester tester) {
    final pager = tester
        .widgetList<PageView>(find.byType(PageView))
        .first;
    return pager.controller!.page ?? -1;
  }

  Offset swipeStart(WidgetTester tester) {
    final rect = tester.getRect(find.byType(PageView));
    return Offset(rect.center.dx, rect.bottom - 48);
  }

  testWidgets('plan page swipes and taps switch segments', (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(
      tester,
      const PlanPage(),
      settings: {'todosEnabled': true},
    );

    expect(find.byType(ViewSelector), findsOneWidget);
    expect(pageOf(tester), 0);

    // plus: phase-calendar — Plan is Timeline · Calendar · To-Do.
    await tester.flingFrom(swipeStart(tester), const Offset(-200, 0), 900);
    await tester.pumpAndSettle();
    expect(pageOf(tester), 1);

    await tester.flingFrom(swipeStart(tester), const Offset(-200, 0), 900);
    await tester.pumpAndSettle();
    expect(pageOf(tester), 2);

    await tester.flingFrom(swipeStart(tester), const Offset(200, 0), 900);
    await tester.pumpAndSettle();
    expect(pageOf(tester), 1);

    await tester.tap(
      find.descendant(
        of: find.byType(ViewSelector),
        matching: find.text('To-Do'),
      ),
    );
    await tester.pumpAndSettle();
    expect(pageOf(tester), 2);
  });

  testWidgets('fuel page swipes through segments and taps back',
      (tester) async {
    await pumpScreen(tester, const FuelPage());
    expect(pageOf(tester), 0);
    // plus: Fuel now uses the same shared selector as Plan (ViewSelector
    // in the default classic style).
    expect(find.byType(ViewSelector), findsOneWidget);

    Finder segment(String label) => find.descendant(
          of: find.byType(ViewSelector),
          matching: find.text(label),
        );

    await tester.flingFrom(swipeStart(tester), const Offset(-200, 0), 900);
    await tester.pumpAndSettle();
    expect(pageOf(tester), 1);

    await tester.flingFrom(swipeStart(tester), const Offset(-200, 0), 900);
    await tester.pumpAndSettle();
    expect(pageOf(tester), 2);

    await tester.tap(segment('Nutrition'));
    await tester.pumpAndSettle();
    expect(pageOf(tester), 0);

    await tester.tap(segment('Goals'));
    await tester.pumpAndSettle();
    expect(pageOf(tester), 2);
  });

  testWidgets('an inner horizontal scroller keeps its own gesture',
      (tester) async {
    final listController = ScrollController();
    addTearDown(listController.dispose);
    await pumpScreen(tester, _PagerDemo(listController: listController));

    expect(pageOf(tester), 0);

    // Dragging on the horizontal list scrolls it; the page does not move.
    await tester.fling(
      find.byKey(const Key('hlist')),
      const Offset(-200, 0),
      800,
    );
    await tester.pumpAndSettle();
    expect(listController.offset, greaterThan(0));
    expect(pageOf(tester), 0);

    // Dragging on plain content swipes the page.
    await tester.fling(
      find.byKey(const Key('swipeZone')),
      const Offset(-200, 0),
      800,
    );
    await tester.pumpAndSettle();
    expect(pageOf(tester), 1);

    // Tapping a segment still switches.
    await tester.tap(find.text('C'));
    await tester.pumpAndSettle();
    expect(pageOf(tester), 2);
  });

  testWidgets('reduce motion makes segment taps jump instantly',
      (tester) async {
    await seedHabits(tester, [testHabit(id: 'a', name: 'Read')]);
    await pumpScreen(
      tester,
      const _NoMotion(child: PlanPage()),
      settings: {'todosEnabled': true},
    );

    await tester.tap(
      find.descendant(
        of: find.byType(ViewSelector),
        matching: find.text('To-Do'),
      ),
    );
    // A single frame is enough: jumpToPage does not animate.
    await tester.pump();
    // plus: phase-calendar — To-Do is the third segment now.
    expect(pageOf(tester), 2);
    await tester.pumpAndSettle();
  });
}

class _NoMotion extends StatelessWidget {
  const _NoMotion({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child,
    );
  }
}

class _PagerDemo extends StatelessWidget {
  const _PagerDemo({required this.listController});

  final ScrollController listController;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SegmentPager(
        children: [
          Column(
            children: [
              Container(
                key: const Key('swipeZone'),
                height: 120,
                color: Colors.grey,
              ),
              Expanded(
                child: ListView(
                  key: const Key('hlist'),
                  scrollDirection: Axis.horizontal,
                  controller: listController,
                  children: [
                    for (var i = 0; i < 30; i++)
                      Container(
                        width: 100,
                        height: double.infinity,
                        color: Colors.teal,
                        child: Center(child: Text('$i')),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Container(
            color: Colors.red,
            child: const Center(child: Text('PAGE ONE')),
          ),
          Container(
            color: Colors.blue,
            child: const Center(child: Text('PAGE TWO')),
          ),
        ],
        headerBuilder: (context, index, fraction, onSelect) => ViewSelector(
          labels: const ['A', 'B', 'C'],
          index: index,
          fraction: fraction,
          onChanged: onSelect,
        ),
      ),
    );
  }
}
