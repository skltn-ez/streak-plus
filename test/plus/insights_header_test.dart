import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
import 'package:streak/features/statistics/pages/statistics_page.dart';

import '../support/app_harness.dart';

// plus: Insights header — there is no title anymore; the Stats|Coach
// selector is the first element directly under the status bar in every
// design style.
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

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Insights'), findsNothing);
      expect(find.text('Stats'), findsOneWidget);
      expect(find.text('Coach'), findsOneWidget);

      // The selector sits at the very top of the body — only the status
      // bar inset above it (0 in tests, so essentially the top edge).
      final selectorTop =
          tester.getTopLeft(find.byType(SegmentedSelector)).dy;
      expect(selectorTop, lessThan(20));
    });
  }
}
