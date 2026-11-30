import 'package:flutter/foundation.dart' show debugPrint;
import 'package:streak/services/notification_service.dart';

/// Plus-side wallet alert plumbing (docs/plus/phase-3.md §3).
///
/// Thin wrapper over [NotificationService.showWalletBudgetAlert] so
/// `WalletController` and tests stay decoupled from the notifications
/// plugin: the controller injects its own sink and this service is only
/// the production default. Returns whether the alert was handed to the
/// plugin — the controller persists its dedup key only on success.
class WalletAlertService {
  const WalletAlertService._();

  /// Shows an immediate local notification for a crossed budget
  /// threshold. [title]/[body] are already localized by the caller.
  static Future<bool> show(String title, String body) async {
    try {
      await NotificationService().showWalletBudgetAlert(
        title: title,
        body: body,
      );
      return true;
    } catch (e) {
      debugPrint('Wallet budget alert failed: $e');
      return false;
    }
  }
}
