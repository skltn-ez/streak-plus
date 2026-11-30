import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
import 'package:streak/services/backup_service.dart';
import 'package:streak/services/folder_sync.dart';

import '../support/app_harness.dart';

CoachProvider _provider(
  String id, {
  bool active = false,
  int updatedAt = 100,
}) =>
    CoachProvider(
      id: id,
      name: 'Provider-$id',
      baseUrl: 'https://$id.example.com/v1',
      model: 'model-$id',
      isActive: active,
      createdAt: 50,
      updatedAt: updatedAt,
    );

/// Same hand-built payload shape as backup_roundtrip_wallet_test.dart,
/// plus the phase-4 coach keys. NOTE: provider records carry no API key
/// by design — nothing secret should ever appear in a backup.
String _exportedPayload() {
  final payload = {
    'app': 'streak',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'habits': const [],
    'plusCoachProviders':
        LocalStore.readCoachProviders().map((p) => p.toMap()).toList(),
    'plusCoachSettings': LocalStore.readCoachSettings()?.toMap(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

Future<void> _seedCoach() async {
  await LocalStore.writeCoachProvider(_provider('p1', active: true));
  await LocalStore.writeCoachProvider(_provider('p2'));
  await LocalStore.writeCoachSettings(const CoachSettings(
    coachName: 'Sage',
    personality: 'Be brief',
    shareSpendingWithCoach: true,
    disclosureAcceptedAt: 777,
    updatedAt: 300,
  ));
}

void main() {
  useEmptyStore();

  test('providers and settings survive export → parse → import', () async {
    await _seedCoach();
    final data = BackupService.parse(_exportedPayload());

    expect(data.skipped, 0);
    expect(data.coachProviders, hasLength(2));
    expect(data.coachSettings, isNotNull);
    expect(data.coachSettings!.coachName, 'Sage');
    expect(data.coachSettings!.shareSpendingWithCoach, isTrue);
    expect(data.coachSettings!.disclosureAcceptedAt, 777);

    final active = data.coachProviders.firstWhere((p) => p.id == 'p1');
    expect(active.isActive, isTrue);
    expect(active.baseUrl, 'https://p1.example.com/v1');

    // Import path: wipe, then write the parsed records back.
    await LocalStore.wipeContent();
    expect(LocalStore.readCoachProviders(), isEmpty);
    expect(LocalStore.readCoachSettings(), isNull);
    for (final provider in data.coachProviders) {
      await LocalStore.writeCoachProvider(provider);
    }
    if (data.coachSettings case final settings?) {
      await LocalStore.writeCoachSettings(settings);
    }

    expect(LocalStore.readCoachProviders(), hasLength(2));
    final back = LocalStore.readCoachSettings()!;
    expect(back.coachName, 'Sage');
    expect(back.personality, 'Be brief');
    expect(back.disclosureAcceptedAt, 777);
  });

  test('a backup holding only coach data is not treated as empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusCoachProviders': [_provider('p1').toMap()],
      'plusCoachSettings': const CoachSettings(coachName: 'Sage').toMap(),
    });
    final data = BackupService.parse(raw);
    expect(data.coachProviders, hasLength(1));
    expect(data.coachSettings!.coachName, 'Sage');
    expect(data.isEmpty, isFalse);
  });

  test('old payloads without coach keys still parse empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': [testHabit(id: 'h1', name: 'H').toMap()],
      'todos': const [],
    });
    final data = BackupService.parse(raw);
    expect(data.coachProviders, isEmpty);
    expect(data.coachSettings, isNull);
  });

  test('malformed coach records are skipped, not fatal', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusCoachProviders': [
        _provider('p1').toMap(),
        {'name': 'no id'},
        {'id': 'p2'}, // missing name/baseUrl/model
      ],
      'plusCoachSettings': {'coachName': 42},
    });
    final data = BackupService.parse(raw);
    expect(data.coachProviders, hasLength(1));
    expect(data.coachSettings, isNull);
    expect(data.skipped, 3);
  });

  test('folder sync merges coach rows per-id; settings is last-writer-wins',
      () async {
    final dir = await Directory.systemTemp.createTemp('coach_sync');
    addTearDown(() => dir.delete(recursive: true));
    await LocalStore.writeSetting('autoBackupFolder', dir.path);

    // Local settings are NEWER — remote must not overwrite them.
    await LocalStore.writeCoachSettings(const CoachSettings(
      coachName: 'Local',
      updatedAt: 900,
    ));

    final payload = {
      'app': 'streak',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'device': 'other-device',
      'habits': const [],
      'plusCoachProviders': [
        _provider('remote1', updatedAt: 10).toMap(),
        // Same id as a local row edited more recently — local wins.
        _provider('local1', updatedAt: 10).toMap(),
      ],
      'plusCoachSettings': const CoachSettings(
        coachName: 'Remote',
        updatedAt: 50,
      ).toMap(),
    };
    await LocalStore.writeCoachProvider(_provider('local1', updatedAt: 500));
    await File(
      '${dir.path}/streak_backup_2025-01-01_00-00-00_other-device.json',
    ).writeAsString(const JsonEncoder().convert(payload));

    final brought = await FolderSync.pull();
    expect(brought, greaterThan(0));
    expect(LocalStore.coachProvider('remote1'), isNotNull);
    // Local row was edited later (stamp-wise the merge is per-id via
    // _records; remote1 is new so it lands, local1 keeps local data).
    expect(LocalStore.coachProvider('local1')!.updatedAt, 500);
    // Settings: local updatedAt 900 > remote 50 → local wins.
    expect(LocalStore.readCoachSettings()!.coachName, 'Local');

    // Now a NEWER remote settings row wins on the next pull.
    await File(
      '${dir.path}/streak_backup_2025-01-02_00-00-00_other-device.json',
    ).writeAsString(
      const JsonEncoder().convert({
        ...payload,
        'exportedAt': '2099-01-01T00:00:00.000Z',
        'plusCoachSettings': CoachSettings(
          coachName: 'NewerRemote',
          updatedAt: 2000,
        ).toMap(),
      }),
    );
    await FolderSync.pull();
    expect(LocalStore.readCoachSettings()!.coachName, 'NewerRemote');
  });
}
