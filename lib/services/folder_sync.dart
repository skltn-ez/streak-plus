import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:streak/core/database/local_store.dart';
import 'package:streak/features/habits/data/completion.dart';
import 'package:streak/features/island/data/island_piece.dart';
import 'package:streak/services/backup_service.dart';
import 'package:streak/services/notification_service.dart';
// plus: phase 3 wallet
import 'package:streak/features/wallet/data/wallet_settings.dart';
// plus: phase 4 coach
import 'package:streak/features/coach/data/coach_settings.dart';
// plus: phase 4 coach (lane U) — message/report types are inferred at
// the _records call sites; no explicit references needed here.
import 'package:streak/services/plus/secure_key_store.dart';

class FolderSync {
  const FolderSync._();

  static const _prefix = 'streak_backup_';
  static const _seenKey = 'folderSeenAt';
  static const _seenByKey = 'folderSeenBy';

  static bool get isSet =>
      LocalStore.setting('autoBackupFolder', '').isNotEmpty;

  static final _peeked =
      <String, ({DateTime modified, DateTime? at, String device})>{};

  static Future<int> pull() async {
    final folder = LocalStore.setting('autoBackupFolder', '');
    if (folder.isEmpty) return 0;
    try {
      final since = DateTime.tryParse(LocalStore.setting(_seenKey, ''));
      final seen = {
        for (final MapEntry(:key, :value)
            in LocalStore.settingMap(_seenByKey).entries)
          if (DateTime.tryParse('$value') case final at?) key: at,
      };
      final batch = incoming(Directory(folder), since, seen);
      if (batch.isEmpty) return 0;
      var brought = 0;
      var latest = since;
      for (final data in batch) {
        brought += await _absorb(data);
        final at = data.exportedAt!;
        if (data.device.isEmpty) {
          if (latest == null || at.isAfter(latest)) latest = at;
        } else {
          final known = seen[data.device];
          if (known == null || at.isAfter(known)) seen[data.device] = at;
        }
      }
      if (latest != null && latest != since) {
        await LocalStore.writeSetting(_seenKey, latest.toIso8601String());
      }
      await LocalStore.writeSetting(_seenByKey, {
        for (final MapEntry(:key, :value) in seen.entries)
          key: value.toIso8601String(),
      });
      return brought;
    } catch (e) {
      debugPrint('Could not read the shared folder: $e');
      return 0;
    }
  }

  static List<BackupData> incoming(
    Directory dir,
    DateTime? since, [
    Map<String, DateTime> seen = const {},
  ]) {
    final self = LocalStore.deviceId;
    bool taken(DateTime? at, String device) {
      final mark = device.isEmpty ? since : seen[device];
      return at == null ||
          device == self ||
          (mark != null && !at.isAfter(mark));
    }

    final found = <BackupData>[];
    for (final file in backupsIn(dir)) {
      final name = _name(file);
      if (name.endsWith('_$self.json')) continue;
      final DateTime modified;
      try {
        modified = file.lastModifiedSync();
      } catch (_) {
        continue;
      }
      final peek = _peeked[file.path];
      if (peek != null &&
          peek.modified == modified &&
          taken(peek.at, peek.device)) {
        continue;
      }
      final BackupData data;
      try {
        data = BackupService.parse(file.readAsStringSync());
      } catch (e) {
        debugPrint('Skipping $name: $e');
        _peeked.remove(file.path);
        continue;
      }
      final empty = data.isEmpty && data.deleted.isEmpty;
      _peeked[file.path] = (
        modified: modified,
        at: empty ? null : data.exportedAt,
        device: data.device,
      );
      if (empty || taken(data.exportedAt, data.device)) continue;
      found.add(data);
    }
    return found..sort((a, b) => a.exportedAt!.compareTo(b.exportedAt!));
  }

  static List<File> backupsIn(Directory dir) {
    if (!dir.existsSync()) return const [];
    return dir
        .listSync()
        .whereType<File>()
        .where((f) => _name(f).startsWith(_prefix) && _name(f).endsWith('.json'))
        .toList()
      ..sort((a, b) => _name(b).compareTo(_name(a)));
  }

  static Future<int> _absorb(BackupData data) =>
      LocalStore.quietly(() => _take(data));

  static Future<int> _take(BackupData data) async {
    final stamps = data.changes;
    var brought =
        LocalStore.setting('autoSync', false) ? await _forget(data.deleted) : 0;

    for (final theirs in data.habits) {
      final id = theirs.id;
      if (_buried(id, stamps[id])) continue;
      final ours = LocalStore.habit(id);
      final newer = _theirsNewer(stamps[id], id);
      final ourCut = LocalStore.clearedAt(id);
      final theirCut = data.cleared[id];
      final cut = _later(ourCut, theirCut);
      final theirDays = _since(theirs.completions, cut, theirCut);
      final merged = ours == null
          ? theirs.copyWith(completions: theirDays)
          : (newer ? theirs : ours).copyWith(
              completions: _newestDays(
                id,
                _since(ours.completions, cut, ourCut),
                theirDays,
                data.days,
              ),
              missReasons: newer
                  ? {...ours.missReasons, ...theirs.missReasons}
                  : {...theirs.missReasons, ...ours.missReasons},
            );
      if (cut != null && cut != ourCut) {
        await LocalStore.stampCleared([id], cut);
      }
      if (ours != null && _same(ours.toMap(), merged.toMap())) continue;
      brought++;
      await LocalStore.writeHabit(merged);
      if (newer) await _adopt(id, stamps[id]);
    }
    if (LocalStore.setting('autoSync', false)) {
      await LocalStore.stampDays({
        for (final MapEntry(:key, :value) in data.days.entries)
          if (value > (LocalStore.days[key] ?? 0)) key: value,
      });
    }

    for (final category in data.categories) {
      await LocalStore.mergeCategory(category);
    }
    brought += await mergeIsland(data.settings);
    bool orphan(String habitId) =>
        LocalStore.habit(habitId) == null && LocalStore.deletedAt(habitId) != null;
    brought += await _records(data.notes.where((n) => !orphan(n.habitId)), stamps,
        (n) => n.id, LocalStore.note, (n) => n.toMap(), LocalStore.writeNote);
    brought += await _records(data.focus.where((f) => !orphan(f.habitId)), stamps,
        (f) => f.id, LocalStore.focusSession, (f) => f.toMap(), LocalStore.writeFocusSession);
    brought += await _records(data.todos, stamps, (t) => t.id,
        LocalStore.todo, (t) => t.toMap(), LocalStore.writeTodo);
    brought += await _records(data.todoTags, stamps, (t) => t.id,
        LocalStore.todoTag, (t) => t.toMap(), LocalStore.writeTodoTag);
    // plus: fuel records merge per-id like todos; the profile is a
    // singleton merged last-writer-wins by updatedAt (same choice as the
    // manual backup import — see habits_controller._applyBackup).
    brought += await _records(data.weightEntries, stamps, (w) => w.id,
        LocalStore.weightEntry, (w) => w.toMap(), LocalStore.writeWeightEntry);
    brought += await _records(data.nutritionTargets, stamps, (t) => t.id,
        LocalStore.nutritionTarget, (t) => t.toMap(), LocalStore.writeNutritionTarget);
    // plus: phase 2 nutrition — same per-id merge; log days key on localDate.
    brought += await _records(data.foods, stamps, (f) => f.id,
        LocalStore.food, (f) => f.toMap(), LocalStore.writeFood);
    brought += await _records(data.meals, stamps, (m) => m.id,
        LocalStore.meal, (m) => m.toMap(), LocalStore.writeMeal);
    brought += await _records(data.foodLogDays, stamps, (d) => d.localDate,
        LocalStore.foodLogDay, (d) => d.toMap(), LocalStore.writeFoodLogDay);
    brought += await _records(data.waterEntries, stamps, (w) => w.id,
        LocalStore.waterEntry, (w) => w.toMap(), LocalStore.writeWaterEntry);
    // plus: phase 3 wallet — transactions and category prefs merge
    // per-id like todos; the settings singleton merges last-writer-wins
    // by updatedAt with the alert dedup keys unioned (same choice as
    // the profile above).
    brought += await _records(data.walletTransactions, stamps, (t) => t.id,
        LocalStore.walletTransaction, (t) => t.toMap(),
        LocalStore.writeWalletTransaction);
    brought += await _records(data.walletCategoryPrefs, stamps, (p) => p.id,
        LocalStore.walletCategoryPref, (p) => p.toMap(),
        LocalStore.writeWalletCategoryPref);
    final theirWallet = data.walletSettings;
    if (theirWallet != null) {
      final ours = LocalStore.readWalletSettings();
      if (ours == null) {
        await LocalStore.writeWalletSettings(theirWallet);
        brought++;
      } else {
        final newer = theirWallet.updatedAt > ours.updatedAt;
        final base = newer ? theirWallet : ours;
        final mergedKeys = {...base.alertedKeys, ...theirWallet.alertedKeys};
        if (newer || mergedKeys.length != base.alertedKeys.length) {
          await LocalStore.writeWalletSettings(base.copyWith(
            alertedKeys: mergedKeys,
            updatedAt: newer ? theirWallet.updatedAt : ours.updatedAt,
          ));
          brought++;
        }
      }
    }
    // plus: phase 4 coach — provider records merge per-id like todos;
    // the settings singleton merges last-writer-wins by updatedAt (same
    // rule as wallet_settings/plus_profile above).
    brought += await _records(data.coachProviders, stamps, (p) => p.id,
        LocalStore.coachProvider, (p) => p.toMap(), LocalStore.writeCoachProvider);
    final theirCoach = data.coachSettings;
    if (theirCoach != null) {
      final ours = LocalStore.readCoachSettings();
      if (ours == null || theirCoach.updatedAt > ours.updatedAt) {
        await LocalStore.writeCoachSettings(theirCoach);
        brought++;
      }
    }
    // plus: phase 4 coach (lane U) — messages/reports merge per-id like
    // todos; clear-history deletions propagate through _removed stamps.
    brought += await _records(data.coachMessages, stamps, (m) => m.id,
        LocalStore.coachMessage, (m) => m.toMap(), LocalStore.writeCoachMessage);
    brought += await _records(data.coachReports, stamps, (r) => r.id,
        LocalStore.coachReport, (r) => r.toMap(), LocalStore.writeCoachReport);
    // plus: coach conversations (multi-chat follow-up) — merge per-id
    // like the other coach records, then fold any orphans.
    brought += await _records(data.coachConversations, stamps, (c) => c.id,
        LocalStore.coachConversation, (c) => c.toMap(),
        LocalStore.writeCoachConversation);
    await LocalStore.migrateCoachConversations();
    // plus: phase-calendar — class schedules merge per-id like coach
    // conversations; the settings map merges last-writer-wins by the
    // updatedAt stamp the controller writes into it.
    brought += await _records(data.classSchedules, stamps, (c) => c.id,
        LocalStore.classSchedule, (c) => c.toMap(),
        LocalStore.writeClassSchedule);
    final theirCalendar = data.calendarSettings;
    if (theirCalendar != null) {
      final ours = LocalStore.readCalendarSettings();
      final theirAt =
          (theirCalendar['updatedAt'] as num?)?.toInt() ?? 0;
      final ourAt = (ours?['updatedAt'] as num?)?.toInt() ?? 0;
      if (ours == null || theirAt > ourAt) {
        await LocalStore.writeCalendarSettings(theirCalendar);
        brought++;
      }
    }
    final theirProfile = data.plusProfile;
    if (theirProfile != null) {
      final ourProfile = LocalStore.readPlusProfile();
      if (ourProfile == null || theirProfile.updatedAt > ourProfile.updatedAt) {
        await LocalStore.writePlusProfile(theirProfile);
        brought++;
      }
    }
    return brought;
  }

  static Future<int> mergeIsland(Map<String, Object?> theirs) async {
    final owned = {
      ...LocalStore.setting<List<dynamic>>('islandOwned', const []).whereType<String>(),
    };
    final prices = {for (final piece in islandPieces) piece.id: piece.price};
    var added = 0;
    var price = 0;
    for (final id in (theirs['islandOwned'] as List? ?? const []).whereType<String>()) {
      if (!owned.add(id)) continue;
      added++;
      price += prices[id] ?? 0;
    }
    if (added == 0) return 0;
    await LocalStore.writeSetting('islandOwned', owned.toList());
    await LocalStore.writeSetting('islandSpent', LocalStore.setting('islandSpent', 0) + price);
    return 1;
  }

  static Future<int> _forget(Map<String, int> deleted) async {
    var brought = 0;
    for (final MapEntry(key: id, value: at) in deleted.entries) {
      final known = LocalStore.deletedAt(id);
      if (known != null && known >= at) continue;
      final edited = LocalStore.changedAt(id);
      if (edited != null && edited > at) continue;
      if (await _remove(id)) brought++;
      await LocalStore.stampDeleted(id, at);
    }
    return brought;
  }

  static Future<bool> _remove(String id) async {
    final notifications = NotificationService();
    if (LocalStore.habit(id) != null) {
      try {
        await notifications.cancelFor(id);
      } catch (e) {
        debugPrint('Could not cancel the reminders of $id: $e');
      }
      await LocalStore.removeHabit(id);
      await LocalStore.removeNotesFor(id);
      await LocalStore.removeFocusFor(id);
      return true;
    }
    if (LocalStore.todo(id) != null) {
      try {
        await notifications.cancelTodo(id);
      } catch (e) {
        debugPrint('Could not cancel the reminder of $id: $e');
      }
      await LocalStore.removeTodo(id);
      return true;
    }
    if (LocalStore.note(id) != null) {
      await LocalStore.removeNote(id);
      return true;
    }
    if (LocalStore.focusSession(id) != null) {
      await LocalStore.removeFocusSessions([id]);
      return true;
    }
    if (LocalStore.todoTag(id) != null) {
      await LocalStore.removeTodoTag(id);
      return true;
    }
    // plus:
    if (LocalStore.weightEntry(id) != null) {
      await LocalStore.removeWeightEntry(id);
      return true;
    }
    if (LocalStore.nutritionTarget(id) != null) {
      await LocalStore.removeNutritionTarget(id);
      return true;
    }
    // plus: phase 2 nutrition
    if (LocalStore.food(id) != null) {
      await LocalStore.removeFood(id);
      return true;
    }
    if (LocalStore.meal(id) != null) {
      await LocalStore.removeMeal(id);
      return true;
    }
    if (LocalStore.foodLogDay(id) != null) {
      await LocalStore.removeFoodLogDay(id);
      return true;
    }
    if (LocalStore.waterEntry(id) != null) {
      await LocalStore.removeWaterEntry(id);
      return true;
    }
    // plus: phase 3 wallet
    if (LocalStore.walletTransaction(id) != null) {
      await LocalStore.removeWalletTransaction(id);
      return true;
    }
    if (LocalStore.walletCategoryPref(id) != null) {
      await LocalStore.removeWalletCategoryPref(id);
      return true;
    }
    if (id == walletSettingsRecordId &&
        LocalStore.readWalletSettings() != null) {
      await LocalStore.removeWalletSettings();
      return true;
    }
    // plus: phase 4 coach — deleting a synced provider also drops its
    // secure-store key (best effort: the plugin may be unavailable in
    // tests/desktop, and a missing key only breaks that provider).
    if (LocalStore.coachProvider(id) != null) {
      await LocalStore.removeCoachProvider(id);
      try {
        await const SecureKeyStore().deleteKey(id);
      } catch (e) {
        debugPrint('Could not delete the coach key of $id: $e');
      }
      return true;
    }
    if (id == coachSettingsRecordId &&
        LocalStore.readCoachSettings() != null) {
      await LocalStore.removeCoachSettings();
      return true;
    }
    // plus: phase 4 coach (lane U)
    if (LocalStore.coachMessage(id) != null) {
      await LocalStore.removeCoachMessage(id);
      return true;
    }
    if (LocalStore.coachReport(id) != null) {
      await LocalStore.removeCoachReport(id);
      return true;
    }
    // plus: phase-calendar
    if (LocalStore.classSchedule(id) != null) {
      await LocalStore.removeClassSchedule(id);
      return true;
    }
    if (id == LocalStore.calendarSettingsRecordId &&
        LocalStore.readCalendarSettings() != null) {
      await LocalStore.removeCalendarSettings();
      return true;
    }
    return false;
  }

  static bool _buried(String id, int? theirs) {
    final gone = LocalStore.deletedAt(id);
    return gone != null && (theirs == null || theirs <= gone);
  }

  static Future<int> _records<T>(
    Iterable<T> items,
    Map<String, int> stamps,
    String Function(T) idOf,
    T? Function(String) ours,
    Map<String, dynamic> Function(T) mapOf,
    Future<void> Function(T) write,
  ) async {
    var brought = 0;
    for (final theirs in items) {
      final id = idOf(theirs);
      if (_buried(id, stamps[id])) continue;
      final mine = ours(id);
      if (mine != null &&
          (!_theirsNewer(stamps[id], id) || _same(mapOf(mine), mapOf(theirs)))) {
        continue;
      }
      brought++;
      await write(theirs);
      await _adopt(id, stamps[id]);
    }
    return brought;
  }

  static Map<String, Completion> _newestDays(
    String id,
    Map<String, Completion> ours,
    Map<String, Completion> theirs,
    Map<String, int> stamps,
  ) {
    final out = mergeCompletions(ours, theirs);
    if (!LocalStore.setting('autoSync', false)) return out;
    for (final day in {...ours.keys, ...theirs.keys}) {
      final mine = LocalStore.days['$id|$day'];
      final other = stamps['$id|$day'];
      if (mine == null && other == null) continue;
      final theirsWin = other != null && (mine == null || other > mine);
      final pick = theirsWin ? theirs[day] : ours[day];
      pick == null ? out.remove(day) : out[day] = pick;
    }
    return out;
  }

  static int? _later(int? a, int? b) =>
      a == null ? b : (b == null || a >= b ? a : b);

  static Map<String, Completion> _since(
    Map<String, Completion> days,
    int? cut,
    int? known,
  ) {
    if (cut == null || cut == known) return days;
    final end = DateTime.fromMillisecondsSinceEpoch(cut);
    final last = DateTime(end.year, end.month, end.day);
    return {
      for (final entry in days.entries)
        if (entry.value.day?.isAfter(last) ?? true) entry.key: entry.value,
    };
  }

  static bool _theirsNewer(int? theirs, String id) {
    final ours = LocalStore.changedAt(id);
    if (theirs == null) return ours == null;
    return ours == null || theirs > ours;
  }

  static Future<void> _adopt(String id, int? at) async {
    if (at != null) await LocalStore.stampChange(id, at);
  }

  static Map<String, Completion> mergeCompletions(
    Map<String, Completion> ours,
    Map<String, Completion> theirs,
  ) {
    final out = {...ours};
    for (final entry in theirs.entries) {
      final mine = out[entry.key];
      final other = entry.value;
      if (mine == null) {
        out[entry.key] = other;
        continue;
      }
      final kept = other.count > mine.count ||
              (other.count == mine.count &&
                  other.marks.length > mine.marks.length)
          ? other
          : mine;
      final spare = identical(kept, mine) ? other : mine;
      out[entry.key] = Completion(
        date: kept.date,
        count: kept.count,
        hour: kept.hour ?? spare.hour,
        minute: kept.hour != null ? kept.minute : spare.minute,
        marks: kept.marks,
        steps: {...mine.steps, ...other.steps},
        spent: kept.spent > 0 ? kept.spent : spare.spent,
      );
    }
    return out;
  }

  static bool _same(Map<String, dynamic> a, Map<String, dynamic> b) =>
      json.encode(a) == json.encode(b);

  static String _name(File file) => file.uri.pathSegments.last;
}
