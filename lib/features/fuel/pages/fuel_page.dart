import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/widgets/app_empty_state.dart';

// plus: Phase 0 stub — Phase 1 replaces this with the Weight/Goals segments.
class FuelPage extends StatelessWidget {
  const FuelPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: AppEmptyState(
          icon: LucideIcons.flame,
          title: context.l10n.plus_fuel_empty,
          message: context.l10n.plus_fuel_empty_sub,
        ),
      );
}
