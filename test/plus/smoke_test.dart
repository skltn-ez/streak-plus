import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';

import '../support/app_harness.dart';

void main() {
  useEmptyStore();

  // plus: Phase 0 smoke test — proves the test harness and LocalStore work.
  test('LocalStore round-trips a setting', () async {
    await LocalStore.writeSetting('plus_smoke', 'ok');
    expect(LocalStore.setting<String>('plus_smoke', ''), 'ok');
    expect(LocalStore.setting<int>('plus_missing', -1), -1);
  });
}
