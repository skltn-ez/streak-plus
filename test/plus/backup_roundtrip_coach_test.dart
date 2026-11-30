import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_report.dart';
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
    // plus: phase 4 coach (lane U)
    'plusCoachMessages':
        LocalStore.readCoachMessages().map((m) => m.toMap()).toList(),
    'plusCoachReports':
        LocalStore.readCoachReports().map((r) => r.toMap()).toList(),
    // plus: coach conversations (multi-chat follow-up)
    'plusCoachConversations': LocalStore.readCoachConversations()
        .map((c) => c.toMap())
        .toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

CoachChatMessage _message(
  String id, {
  String role = 'user',
  String conversationId = '',
}) =>
    CoachChatMessage(
      id: id,
      role: role,
      content: 'content-$id',
      createdAtMs: 100,
      localDate: '2025-01-01',
      conversationId: conversationId,
    );

CoachConversation _conversation(String id, {String title = 'Chat'}) =>
    CoachConversation(
      id: id,
      title: title,
      createdAtMs: 90,
      updatedAtMs: 90,
    );

CoachReport _report(String id) => CoachReport(
      id: id,
      kind: CoachReport.kindDailyBriefing,
      localDate: '2025-01-01',
      content: 'briefing-$id',
      contextFingerprint: 'fp-$id',
      generatedAtMs: 200,
      providerName: 'P',
    );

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
  // plus: phase 4 coach (lane U) — chat history + briefing cache.
  // plus: conversations — messages carry their conversationId.
  await LocalStore.writeCoachConversation(_conversation('c1', title: 'Protein'));
  await LocalStore.writeCoachMessage(_message('m1', conversationId: 'c1'));
  await LocalStore.writeCoachMessage(
    _message('m2',
        role: CoachChatMessage.roleAssistant, conversationId: 'c1'),
  );
  await LocalStore.writeCoachReport(_report('r1'));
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
    // plus: lane U — chat history + briefing cache round-trip too.
    expect(data.coachMessages, hasLength(2));
    expect(data.coachReports, hasLength(1));
    expect(data.coachReports.single.content, 'briefing-r1');
    // plus: conversations round-trip too.
    expect(data.coachConversations, hasLength(1));
    expect(data.coachConversations.single.title, 'Protein');

    final active = data.coachProviders.firstWhere((p) => p.id == 'p1');
    expect(active.isActive, isTrue);
    expect(active.baseUrl, 'https://p1.example.com/v1');

    // Import path: wipe, then write the parsed records back.
    await LocalStore.wipeContent();
    expect(LocalStore.readCoachProviders(), isEmpty);
    expect(LocalStore.readCoachSettings(), isNull);
    expect(LocalStore.readCoachMessages(), isEmpty);
    expect(LocalStore.readCoachReports(), isEmpty);
    expect(LocalStore.readCoachConversations(), isEmpty);
    for (final provider in data.coachProviders) {
      await LocalStore.writeCoachProvider(provider);
    }
    if (data.coachSettings case final settings?) {
      await LocalStore.writeCoachSettings(settings);
    }
    for (final message in data.coachMessages) {
      await LocalStore.writeCoachMessage(message);
    }
    for (final report in data.coachReports) {
      await LocalStore.writeCoachReport(report);
    }
    for (final conversation in data.coachConversations) {
      await LocalStore.writeCoachConversation(conversation);
    }

    expect(LocalStore.readCoachProviders(), hasLength(2));
    final back = LocalStore.readCoachSettings()!;
    expect(back.coachName, 'Sage');
    expect(back.personality, 'Be brief');
    expect(back.disclosureAcceptedAt, 777);
    expect(LocalStore.readCoachMessages(), hasLength(2));
    expect(LocalStore.readCoachReports().single.id, 'r1');
    expect(LocalStore.readCoachConversations().single.id, 'c1');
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
      'plusCoachMessages': [
        _message('remote-m', conversationId: 'rc1').toMap(),
        // Identical content under the same id — must not duplicate.
        _message('shared-m', conversationId: 'rc1').toMap(),
      ],
      'plusCoachReports': [_report('remote-r').toMap()],
      // plus: coach conversations (multi-chat follow-up)
      'plusCoachConversations': [
        _conversation('rc1', title: 'Remote chat').toMap(),
      ],
    };
    await LocalStore.writeCoachProvider(_provider('local1', updatedAt: 500));
    // plus: lane U — messages/reports merge per-id too. A local-only
    // message must survive; a remote-only one must land; an identical
    // shared id must not duplicate.
    // plus: conversations — local thread 'lc1' + remote thread 'rc1'.
    await LocalStore.writeCoachConversation(
        _conversation('lc1', title: 'Local chat'));
    await LocalStore.writeCoachMessage(
        _message('local-m', conversationId: 'lc1'));
    await LocalStore.writeCoachMessage(
        _message('shared-m', conversationId: 'lc1'));
    await LocalStore.writeCoachReport(_report('local-r'));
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
    // Messages: remote-only lands, local-only kept, shared id not duped.
    expect(LocalStore.coachMessage('remote-m'), isNotNull);
    expect(LocalStore.coachMessage('local-m'), isNotNull);
    expect(
      LocalStore.readCoachMessages().where((m) => m.id == 'shared-m'),
      hasLength(1),
    );
    expect(LocalStore.coachReport('remote-r'), isNotNull);
    expect(LocalStore.coachReport('local-r'), isNotNull);
    // Conversations: remote thread lands next to the local one; messages
    // keep their conversationId (no orphan folding needed).
    expect(LocalStore.coachConversation('rc1'), isNotNull);
    expect(LocalStore.coachConversation('lc1'), isNotNull);
    expect(LocalStore.readCoachConversations(), hasLength(2));
    expect(LocalStore.coachMessage('remote-m')!.conversationId, 'rc1');
    expect(LocalStore.coachMessage('local-m')!.conversationId, 'lc1');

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
