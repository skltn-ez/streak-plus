import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/widgets/add_fab.dart';

import '../support/app_harness.dart';

// plus: the shared AddFab is an icon-only circular "+" — the label is the
// accessibility label/tooltip and never renders as text, in every style.

Widget _host() => Scaffold(
      body: const SizedBox.expand(),
      floatingActionButton: AddFab(
        icon: LucideIcons.plus,
        label: 'New',
        onPressed: () {},
      ),
    );

Finder _semanticsLabel(String label) => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == label,
    );

void main() {
  useEmptyStore();

  testWidgets('AddFab is icon-only in classic style', (tester) async {
    await pumpScreen(tester, _host());
    await tester.pumpAndSettle();

    expect(find.text('New'), findsNothing);
    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(fab.tooltip, 'New');
    expect(fab.child, isA<Icon>());
  });

  testWidgets('AddFab is icon-only in minimal style', (tester) async {
    await pumpScreen(tester, _host(), settings: {'appStyle': 1});
    await tester.pumpAndSettle();

    expect(find.text('New'), findsNothing);
    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
    expect(_semanticsLabel('New'), findsWidgets);
  });

  testWidgets('AddFab is icon-only in express style', (tester) async {
    await pumpScreen(tester, _host(), settings: {'appStyle': 2});
    await tester.pumpAndSettle();

    expect(find.text('New'), findsNothing);
    expect(find.byType(ExpressFab), findsOneWidget);
    expect(_semanticsLabel('New'), findsWidgets);
  });
}
