import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_button.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/utils/responsive.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// plus: the one bottom-right add button for Streak+ tabs — an icon-only
/// circular "+" in every style ([ExpressFab] for express, a round
/// [FloatingActionButton] for classic, a raised circle for minimal).
/// [label] is the accessibility label/tooltip, never shown as text.
/// Bottom padding lifts it clear of the floating nav bar on narrow
/// layouts. Never create per-feature variants; pass
/// [icon]/[label]/[onPressed].
class AddFab extends StatelessWidget {
  AddFab({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  // plus: extended FABs share a default hero tag — several tabs stay mounted
  // at once, so each AddFab needs its own or route transitions crash.
  final Object _heroTag = Object();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    // plus: the lift is only needed while a bottom nav bar is present —
    // side-rail layouts keep the FAB on the bottom edge.
    final wide = hasSideRail(context);
    if (settings.isExpressStyle) {
      return Padding(
        padding: EdgeInsets.only(bottom: wide ? 0 : 74),
        child: ExpressFab(icon: icon, label: label, onPressed: onPressed),
      );
    }
    if (settings.isMinimalStyle) {
      return Padding(
        padding: EdgeInsets.only(bottom: wide ? 0 : 20),
        child: Semantics(
          button: true,
          label: label,
          child: MinimalPress(
            onTap: onPressed,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: minimalRaised(context),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(icon, size: 24, color: context.colors.onSurface),
            ),
          ),
        ),
      );
    }
    return Padding(
      // plus: lifts the FAB clear of the 64dp ClassicNavBar.
      padding: EdgeInsets.only(bottom: wide ? 0 : 72),
      child: FloatingActionButton(
        heroTag: _heroTag,
        tooltip: label,
        onPressed: onPressed,
        child: Icon(icon, size: 24),
      ),
    );
  }
}
