// plus: phase-calendar — backup + folder-sync round-trip for the two new
// payload keys: plusCalendarSettings (single map) and plusClassSchedules
// (per-id records). Mirrors backup_roundtrip_coach_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/calendar/data/class_schedule.dart';
import 'package:streak/services/backup_service.dart';
import 'package:streak/services/folder_sync.dart';

import '../support/app_harness.dart';

ClassSchedule _class(String id, {String name = 'Math'}) => ClassSchedule(
      id: id,
      name: name,
      weekdays: const [1, 3, 5],
      startMinute: 9 * 60,
      endMinute: 10 * 60 + 30,
      room: 'A-101',
      teacher: 'Smith',
      semesterStart: DateTime(2025, 1, 6),
      semesterEnd: DateTime(2025, 1, 31),
      eventId: 'evt-$id',
      calendarId: 'uni-1',
      eventMissing: id == 'c2',
    );

Map<String, dynamic> _settings({int updatedAt = 100, String uni = 'uni-1'}) =>
    {
      'enabled': true,
      'selectedCalendarIds': ['a', 'b'],
      'uniCalendarId': uni,
      'updatedAt': updatedAt,
    };

String _exportedPayload() {
  final payload = {
    'app': 'streak',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'habits': const [],
    'plusCalendarSettings': LocalStore.readCalendarSettings(),
    'plusClassSchedules':
        LocalStore.readClassSchedules().map((c) => c.toMap()).toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

Future<void> _seedCalendar() async {
  await LocalStore.writeCalendarSettings(_settings());
  await LocalStore.writeClassSchedule(_class('c1'));
  await LocalStore.writeClassSchedule(_class('c2', name: 'Physics'));
}

void main() {
  useEmptyStore();

  test('settings and class schedules survive export → parse → import',
      () async {
    await _seedCalendar();
    final data = BackupService.parse(_exportedPayload());

    expect(data.skipped, 0);
    expect(data.calendarSettings, isNotNull);
    expect(data.calendarSettings!['enabled'], isTrue);
    expect(data.calendarSettings!['uniCalendarId'], 'uni-1');
    expect(data.calendarSettings!['selectedCalendarIds'], ['a', 'b']);
    expect(data.classSchedules, hasLength(2));
    final c1 = data.classSchedules.firstWhere((c) => c.id == 'c1');
    expect(c1.name, 'Math');
    expect(c1.eventId, 'evt-c1');
    expect(c1.calendarId, 'uni-1');
    expect(c1.weekdays, [1, 3, 5]);
    expect(c1.semesterStart, DateTime(2025, 1, 6));
    final c2 = data.classSchedules.firstWhere((c) => c.id == 'c2');
    expect(c2.eventMissing, isTrue);

    // Import path: wipe, then write the parsed records back.
    await LocalStore.wipeContent();
    expect(LocalStore.readCalendarSettings(), isNull);
    expect(LocalStore.readClassSchedules(), isEmpty);

    if (data.calendarSettings case final settings?) {
      await LocalStore.writeCalendarSettings(settings);
    }
    for (final cls in data.classSchedules) {
      await LocalStore.writeClassSchedule(cls);
    }

    final back = LocalStore.readCalendarSettings()!;
    expect(back['enabled'], isTrue);
    expect(back['uniCalendarId'], 'uni-1');
    final classes = LocalStore.readClassSchedules();
    expect(classes, hasLength(2));
    expect(classes.firstWhere((c) => c.id == 'c2').eventMissing, isTrue);
  });

  test('a backup holding only calendar data is not treated as empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusCalendarSettings': _settings(),
      'plusClassSchedules': [_class('c1').toMap()],
    });
    final data = BackupService.parse(raw);
    expect(data.calendarSettings, isNotNull);
    expect(data.classSchedules, hasLength(1));
    expect(data.isEmpty, isFalse);
  });

  test('old payloads without calendar keys still parse empty', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': [testHabit(id: 'h1', name: 'H').toMap()],
    });
    final data = BackupService.parse(raw);
    expect(data.calendarSettings, isNull);
    expect(data.classSchedules, isEmpty);
  });

  test('malformed class schedules are skipped, not fatal', () {
    final raw = json.encode({
      'app': 'streak',
      'habits': const [],
      'plusCalendarSettings': {'enabled': 'yes'}, // wrong types tolerated
      'plusClassSchedules': [
        _class('c1').toMap(),
        {'name': 'no id'},
        'garbage',
      ],
    });
    final data = BackupService.parse(raw);
    expect(data.classSchedules, hasLength(1));
    expect(data.classSchedules.single.id, 'c1');
    expect(data.calendarSettings, {'enabled': 'yes'});
    expect(data.skipped, 2);
  });

  test('folder sync merges class schedules per-id; settings is '
      'last-writer-wins', () async {
    final dir = await Directory.systemTemp.createTemp('calendar_sync');
    addTearDown(() => dir.delete(recursive: true));
    await LocalStore.writeSetting('autoBackupFolder', dir.path);

    // Local settings are NEWER — remote must not overwrite them.
    await LocalStore.writeCalendarSettings(_settings(updatedAt: 900));

    final payload = {
      'app': 'streak',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'device': 'other-device',
      'habits': const [],
      'plusCalendarSettings': _settings(updatedAt: 50, uni: 'remote-uni'),
      'plusClassSchedules': [
        _class('remote-1', name: 'Remote').toMap(),
        // Same id as a local row — local was written after tracking
        // started, so the stamp makes remote lose.
        _class('local-1', name: 'RemoteVersion').toMap(),
      ],
    };
    await LocalStore.writeClassSchedule(_class('local-1', name: 'Local'));
    await File(
      '${dir.path}/streak_backup_2025-01-01_00-00-00_other-device.json',
    ).writeAsString(const JsonEncoder().convert(payload));

    final brought = await FolderSync.pull();
    expect(brought, greaterThan(0));
    expect(LocalStore.classSchedule('remote-1'), isNotNull);
    expect(LocalStore.classSchedule('remote-1')!.name, 'Remote');
    // Local row wins for the shared id.
    expect(LocalStore.classSchedule('local-1')!.name, 'Local');
    // Settings: local updatedAt 900 > remote 50 → local wins.
    expect(LocalStore.readCalendarSettings()!['uniCalendarId'], 'uni-1');

    // A NEWER remote settings row wins on the next pull.
    await File(
      '${dir.path}/streak_backup_2025-01-02_00-00-00_other-device.json',
    ).writeAsString(
      const JsonEncoder().convert({
        ...payload,
        'exportedAt': '2099-01-01T00:00:00.000Z',
        'plusCalendarSettings': _settings(updatedAt: 2000, uni: 'newer'),
      }),
    );
    await FolderSync.pull();
    expect(LocalStore.readCalendarSettings()!['uniCalendarId'], 'newer');
  });
}
