import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
import 'package:streak/features/statistics/pages/statistics_page.dart';

import '../support/app_harness.dart';

// plus: Insights header — the Stats|Coach selector must render below the
// title row (app bar / headline) in every design style, never under the
// status bar overlapping the title.
void main() {
  useEmptyStore();

  const styles = <String, Map<String, Object>>{
    'classic': {},
    'minimal': {'appStyle': 1},
    'express': {'appStyle': 2},
  };

  for (final entry in styles.entries) {
    testWidgets('Insights header in ${entry.key} style', (tester) async {
      await pumpScreen(
        tester,
        const StatisticsPage(),
        settings: entry.value,
      );

      expect(find.text('Insights'), findsWidgets);
      expect(find.text('Statistics'), findsNothing);
      expect(find.text('Stats'), findsOneWidget);
      expect(find.text('Coach'), findsOneWidget);

      final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
      final selectorTop =
          tester.getTopLeft(find.byType(SegmentedSelector)).dy;
      expect(selectorTop, greaterThanOrEqualTo(appBarBottom - 0.5));
    });
  }
}
