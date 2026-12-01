import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/services/home_widget_service.dart';
import 'package:streak/services/todos_widget_service.dart';

/// Guards the applicationId/namespace split: Kotlin widget providers are
/// compiled into the gradle `namespace` (`com.streak.app`) while the app
/// id is `com.sira.streakplus`. `home_widget`'s `androidName` resolves
/// against the applicationId, so every Dart-side update must pass
/// `qualifiedAndroidName` — and every name used must exist as a
/// `<receiver>` in AndroidManifest.xml.
void main() {
  final repoRoot = Directory.current;
  final gradle = File('${repoRoot.path}/android/app/build.gradle.kts');
  final manifest =
      File('${repoRoot.path}/android/app/src/main/AndroidManifest.xml');

  String read(File f) {
    expect(f.existsSync(), isTrue, reason: 'missing ${f.path}');
    return f.readAsStringSync();
  }

  test('widget package matches the gradle namespace, not applicationId', () {
    final ns = RegExp(r'namespace\s*=\s*"([^"]+)"')
        .firstMatch(read(gradle))
        ?.group(1);
    final appId = RegExp(r'applicationId\s*=\s*"([^"]+)"')
        .firstMatch(read(gradle))
        ?.group(1);
    expect(ns, isNotNull, reason: 'namespace not found in build.gradle.kts');
    expect(appId, isNotNull);
    expect(HomeWidgetService.androidPackage, ns);
    // The whole point of qualifiedAndroidName: these differ.
    expect(appId, isNot(equals(ns)));
  });

  test('every Dart widget name is a manifest receiver in the namespace', () {
    final receivers = RegExp(r'android:name="\.([A-Za-z0-9_]+)"')
        .allMatches(read(manifest))
        .map((m) => m.group(1)!)
        .toSet();
    expect(receivers, isNotEmpty);

    final dartNames = [
      ...HomeWidgetService.providers,
      TodosWidgetService.provider,
    ];
    expect(dartNames.toSet(), hasLength(dartNames.length),
        reason: 'duplicate provider name in Dart');
    for (final name in dartNames) {
      expect(
        receivers,
        contains(name),
        reason: '$name is used from Dart but missing from '
            'AndroidManifest.xml receivers',
      );
    }
  });
}
