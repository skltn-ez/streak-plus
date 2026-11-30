import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:streak/core/utils/app_dirs.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/services/backup_archive.dart';
import 'package:streak/services/import_service.dart';
import 'package:streak/features/focus/data/focus_session.dart';
import 'package:streak/features/habits/data/category.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/habits/data/habit_note.dart';
import 'package:streak/features/todos/data/todo.dart';
import 'package:streak/features/todos/data/todo_tag.dart';
// plus:
import 'package:streak/features/fuel/data/food_item.dart';
import 'package:streak/features/fuel/data/food_log_day.dart';
import 'package:streak/features/fuel/data/meal_entry.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/water_entry.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
// plus: phase 3 wallet
import 'package:streak/features/wallet/data/wallet_category.dart';
import 'package:streak/features/wallet/data/wallet_settings.dart';
import 'package:streak/features/wallet/data/wallet_transaction.dart';
// plus: phase 4 coach (provider records only — API keys never back up)
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
// plus: phase 4 coach (lane U)
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_report.dart';
// plus: phase-calendar
import 'package:streak/features/calendar/data/class_schedule.dart';
import 'package:streak/services/vault_writer.dart';

const _kBackupVersion = 2;
const _kAutoBackupKeep = 5;
const _kAutoArchiveKeep = 3;
const _kSafetyKeep = 3;

class BackupData {
  const BackupData({
    required this.habits,
    required this.notes,
    required this.focus,
    required this.todos,
    required this.todoTags,
    required this.categories,
    required this.skipped,
    this.exportedAt,
    this.settings = const {},
    this.device = '',
    this.changes = const {},
    this.deleted = const {},
    this.cleared = const {},
    this.days = const {},
    // plus:
    this.plusProfile,
    this.weightEntries = const [],
    this.nutritionTargets = const [],
    this.foods = const [],
    this.meals = const [],
    this.foodLogDays = const [],
    this.waterEntries = const [],
    // plus: phase 3 wallet
    this.walletTransactions = const [],
    this.walletCategoryPrefs = const [],
    this.walletSettings,
    // plus: phase 4 coach
    this.coachProviders = const [],
    this.coachSettings,
    // plus: phase 4 coach (lane U)
    this.coachMessages = const [],
    this.coachReports = const [],
    // plus: coach conversations (multi-chat follow-up)
    this.coachConversations = const [],
    // plus: phase-calendar
    this.calendarSettings,
    this.classSchedules = const [],
  });

  final List<Habit> habits;
  final List<HabitNote> notes;
  final List<FocusSession> focus;
  final List<Todo> todos;
  final List<TodoTag> todoTags;
  final List<Category> categories;
  final int skipped;
  final DateTime? exportedAt;
  final Map<String, Object?> settings;
  final String device;
  final Map<String, int> changes;
  final Map<String, int> deleted;
  final Map<String, int> cleared;
  final Map<String, int> days;
  // plus:
  final PlusProfile? plusProfile;
  final List<WeightEntry> weightEntries;
  final List<NutritionTarget> nutritionTargets;
  // plus: phase 2 nutrition
  final List<FoodItem> foods;
  final List<MealEntry> meals;
  final List<FoodLogDay> foodLogDays;
  final List<WaterEntry> waterEntries;
  // plus: phase 3 wallet
  final List<WalletTransaction> walletTransactions;
  final List<WalletCategoryPref> walletCategoryPrefs;
  final WalletSettings? walletSettings;
  // plus: phase 4 coach — provider records carry no API keys by design.
  final List<CoachProvider> coachProviders;
  final CoachSettings? coachSettings;
  // plus: phase 4 coach (lane U) — chat history + briefing cache.
  final List<CoachChatMessage> coachMessages;
  final List<CoachReport> coachReports;
  // plus: coach conversations (multi-chat follow-up).
  final List<CoachConversation> coachConversations;
  // plus: phase-calendar — settings singleton map + class timetable rows.
  final Map<String, Object?>? calendarSettings;
  final List<ClassSchedule> classSchedules;

  bool get isEmpty =>
      habits.isEmpty &&
      notes.isEmpty &&
      focus.isEmpty &&
      todos.isEmpty &&
      // plus:
      weightEntries.isEmpty &&
      nutritionTargets.isEmpty &&
      foods.isEmpty &&
      meals.isEmpty &&
      foodLogDays.isEmpty &&
      waterEntries.isEmpty &&
      // plus: phase 3 wallet
      walletTransactions.isEmpty &&
      walletCategoryPrefs.isEmpty &&
      walletSettings == null &&
      // plus: phase 4 coach
      coachProviders.isEmpty &&
      coachSettings == null &&
      // plus: phase 4 coach (lane U)
      coachMessages.isEmpty &&
      coachReports.isEmpty &&
      // plus: coach conversations (multi-chat follow-up)
      coachConversations.isEmpty &&
      // plus: phase-calendar
      (calendarSettings?.isEmpty ?? true) &&
      classSchedules.isEmpty &&
      plusProfile == null;
}

class BackupService {
  const BackupService._();

  static Map<String, Object?> _payload(List<Habit> habits) => {
        'app': 'streak',
        'version': _kBackupVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'device': LocalStore.deviceId,
        'changes': LocalStore.changes,
        'deleted': LocalStore.deleted,
        'cleared': LocalStore.cleared,
        'days': LocalStore.days,
        'habits': habits.map((h) => h.toMap()).toList(),
        'categories':
            LocalStore.readCategories().map((c) => c.toMap()).toList(),
        'notes': LocalStore.readNotes().map((n) => n.toMap()).toList(),
        'focus':
            LocalStore.readFocusSessions().map((f) => f.toMap()).toList(),
        'todos': LocalStore.readTodos().map((t) => t.toMap()).toList(),
        'todoTags': LocalStore.readTodoTags().map((t) => t.toMap()).toList(),
        // plus:
        'plusProfile': LocalStore.readPlusProfile()?.toMap(),
        'weightEntries':
            LocalStore.readWeightEntries().map((w) => w.toMap()).toList(),
        'nutritionTargets': LocalStore.readNutritionTargets()
            .map((t) => t.toMap())
            .toList(),
        // plus: phase 2 nutrition
        'plusFoods': LocalStore.readFoods().map((f) => f.toMap()).toList(),
        'plusMeals': LocalStore.readMeals().map((m) => m.toMap()).toList(),
        'plusFoodLogDays':
            LocalStore.readFoodLogDays().map((d) => d.toMap()).toList(),
        'plusWater':
            LocalStore.readWaterEntries().map((w) => w.toMap()).toList(),
        // plus: phase 3 wallet
        'plusWalletTxns': LocalStore.readWalletTransactions()
            .map((t) => t.toMap())
            .toList(),
        'plusWalletCatPrefs': LocalStore.readWalletCategoryPrefs()
            .map((p) => p.toMap())
            .toList(),
        'plusWalletSettings': LocalStore.readWalletSettings()?.toMap(),
        // plus: phase 4 coach — records only, never API keys.
        'plusCoachProviders': LocalStore.readCoachProviders()
            .map((p) => p.toMap())
            .toList(),
        'plusCoachSettings': LocalStore.readCoachSettings()?.toMap(),
        // plus: phase 4 coach (lane U)
        'plusCoachMessages': LocalStore.readCoachMessages()
            .map((m) => m.toMap())
            .toList(),
        'plusCoachReports': LocalStore.readCoachReports()
            .map((r) => r.toMap())
            .toList(),
        // plus: coach conversations (multi-chat follow-up)
        'plusCoachConversations': LocalStore.readCoachConversations()
            .map((c) => c.toMap())
            .toList(),
        // plus: phase-calendar
        'plusCalendarSettings': LocalStore.readCalendarSettings(),
        'plusClassSchedules': LocalStore.readClassSchedules()
            .map((c) => c.toMap())
            .toList(),
        'settings': {
          for (final key in backupSettingKeys)
            if (LocalStore.setting<Object?>(key, null) case final value?)
              key: value,
        },
      };

  static Map<String, Object?> _habitPayload(Habit habit) => {
        'app': 'streak',
        'version': _kBackupVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'habits': [habit.toMap()],
        'categories': LocalStore.readCategories()
            .where((c) => c.id == habit.category || c.name == habit.category)
            .map((c) => c.toMap())
            .toList(),
        'notes': LocalStore.readNotes()
            .where((n) => n.habitId == habit.id)
            .map((n) => n.toMap())
            .toList(),
        'focus': LocalStore.readFocusSessions()
            .where((f) => f.habitId == habit.id)
            .map((f) => f.toMap())
            .toList(),
      };

  static bool _hasContent(List<Habit> habits) =>
      habits.isNotEmpty ||
      LocalStore.readNotes().isNotEmpty ||
      LocalStore.readTodos().isNotEmpty ||
      LocalStore.readFocusSessions().isNotEmpty ||
      // plus:
      LocalStore.readWeightEntries().isNotEmpty ||
      LocalStore.readNutritionTargets().isNotEmpty ||
      LocalStore.readFoods().isNotEmpty ||
      LocalStore.readMeals().isNotEmpty ||
      LocalStore.readFoodLogDays().isNotEmpty ||
      LocalStore.readWaterEntries().isNotEmpty ||
      // plus: phase 3 wallet
      LocalStore.readWalletTransactions().isNotEmpty ||
      LocalStore.readWalletCategoryPrefs().isNotEmpty ||
      LocalStore.readWalletSettings() != null ||
      // plus: phase 4 coach
      LocalStore.readCoachProviders().isNotEmpty ||
      LocalStore.readCoachSettings() != null ||
      // plus: phase 4 coach (lane U)
      LocalStore.readCoachMessages().isNotEmpty ||
      LocalStore.readCoachReports().isNotEmpty ||
      // plus: coach conversations (multi-chat follow-up)
      LocalStore.readCoachConversations().isNotEmpty ||
      // plus: phase-calendar
      LocalStore.readCalendarSettings() != null ||
      LocalStore.readClassSchedules().isNotEmpty ||
      LocalStore.readPlusProfile() != null;

  static Future<void> safetyCopy() async {
    try {
      final habits = LocalStore.readHabits().values.toList();
      if (!_hasContent(habits)) return;
      final dir = await defaultBackupDir();
      if (dir == null) return;
      if (!dir.existsSync()) await dir.create(recursive: true);
      final stamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
      final target = '${dir.path}/streak_safety_$stamp.zip';
      await _settle(File('$target.part'), target, (part) async {
        await BackupArchive.pack(_payload(habits), part.path);
      });
      _prune(dir, 'streak_safety_', '.zip', _kSafetyKeep);
    } catch (e) {
      debugPrint('Safety copy failed: $e');
    }
  }

  static Future<Directory?> defaultBackupDir() async {
    final root = Platform.isAndroid
        ? await getExternalStorageDirectory()
        : await appDataDir();
    if (root == null) return null;
    return Directory('${root.path}/backups');
  }

  static Future<bool> ensureStorageAccess() async {
    if (!Platform.isAndroid) return true;
    if (await Permission.manageExternalStorage.isGranted) return true;
    if (await Permission.storage.isGranted) return true;
    final manage = await Permission.manageExternalStorage.request();
    if (manage.isGranted) return true;
    final legacy = await Permission.storage.request();
    return legacy.isGranted;
  }

  static Future<String?> pickBackupFolder() async {
    final path = await FilePicker.platform.getDirectoryPath();
    if (path == null) return null;
    try {
      final probe = File('$path/.streak_write_test');
      await probe.writeAsString('ok');
      await probe.delete();
    } catch (_) {
      return '';
    }
    return path;
  }

  static Future<bool> runAutoIfDue() async {
    final every = LocalStore.setting('autoBackup', 0);
    if (every == 0) return false;
    final last = DateTime.tryParse(LocalStore.setting('autoBackupAt', ''));
    final due = last?.add(Duration(days: every == 1 ? 1 : 7));
    if (due != null && DateTime.now().isBefore(due)) return false;
    final path = await runAuto(
      folder: LocalStore.setting('autoBackupFolder', ''),
      readable: LocalStore.setting('readableCopy', true),
    );
    if (path == null) return false;
    await LocalStore.writeSetting(
      'autoBackupAt',
      DateTime.now().toIso8601String(),
    );
    return true;
  }

  static Future<String?> runAuto({
    String folder = '',
    bool readable = true,
    bool archive = true,
  }) async {
    try {
      final habits = LocalStore.readHabits().values.toList();
      if (!_hasContent(habits)) return null;
      final dir = folder.isEmpty ? await defaultBackupDir() : Directory(folder);
      if (dir == null) return null;
      if (!dir.existsSync()) await dir.create(recursive: true);

      final stamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
      final base = '${dir.path}/streak_backup_${stamp}_${LocalStore.deviceId}';
      final payload = _payload(habits);
      final json = await Isolate.run(
        () => const JsonEncoder.withIndent('  ').convert(payload),
      );
      await _settle(File('$base.json.part'), '$base.json', (part) async {
        await part.writeAsString(json, flush: true);
      });
      if (archive) {
        await _settle(File('$base.zip.part'), '$base.zip', (part) async {
          await BackupArchive.pack(payload, part.path);
        });
      }

      if (readable) {
        try {
          await VaultWriter.write(
            Directory('${dir.path}/$vaultFolder'),
            habits: habits,
            categories: LocalStore.readCategories(),
            notes: LocalStore.readNotes(),
            todos: LocalStore.readTodos(),
            focus: LocalStore.readFocusSessions(),
          );
        } catch (e) {
          debugPrint('Could not write the readable copy: $e');
        }
      }

      _prune(dir, 'streak_backup_', '.json', _kAutoBackupKeep);
      _prune(dir, 'streak_backup_', '.zip', _kAutoArchiveKeep);
      return '$base.json';
    } catch (e) {
      debugPrint('Automatic backup failed: $e');
      return null;
    }
  }

  static Future<void> _settle(
    File part,
    String target,
    Future<void> Function(File part) write,
  ) async {
    try {
      await write(part);
      await part.rename(target);
    } finally {
      if (part.existsSync()) part.deleteSync();
    }
  }

  static void _prune(Directory dir, String prefix, String extension, int keep) {
    const stampLength = 19;
    final plain = prefix.length + stampLength + extension.length;
    final own = '_${LocalStore.deviceId}$extension';
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) {
          final name = f.uri.pathSegments.last;
          return name.startsWith(prefix) &&
              name.endsWith(extension) &&
              (name.length == plain || name.endsWith(own));
        })
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    final days = <String>{};
    for (final (index, file) in files.indexed) {
      final name = file.uri.pathSegments.last;
      final day = name.substring(prefix.length, prefix.length + 10);
      final daily = days.length < keep && days.add(day);
      if (index < keep || daily) continue;
      try {
        file.deleteSync();
      } catch (_) {}
    }
  }

  static Future<bool> export(
    List<Habit> habits, {
    Rect? origin,
    Habit? only,
  }) async {
    final stamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    final name = only == null
        ? 'streak_backup_$stamp.zip'
        : 'streak_habit_$stamp.zip';
    final dir = await Directory.systemTemp.createTemp('streak_backup');
    final zip = '${dir.path}/$name';
    await BackupArchive.pack(
      only == null ? _payload(habits) : _habitPayload(only),
      zip,
    );

    if (!isMobile) {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save your Streak backup',
        fileName: name,
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (path == null) return false;
      await File(zip).copy(path);
      return true;
    }

    final result = await Share.shareXFiles(
      [XFile(zip, mimeType: 'application/zip')],
      subject: 'Streak backup',
      sharePositionOrigin: origin,
    );
    return result.status == ShareResultStatus.success ||
        result.status == ShareResultStatus.dismissed;
  }

  static Future<BackupData> read() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select a Streak backup file',
      type: FileType.any,
    );
    if (result == null || result.files.isEmpty) {
      throw Exception('No file selected');
    }

    final path = result.files.single.path;
    if (path == null) throw Exception('Could not read the selected file');
    final List<int> head;
    try {
      head = await _head(path);
    } catch (e) {
      debugPrint('Could not read $path: $e');
      throw Exception('That file could not be read');
    }
    if (ImportService.looksLikeZip(head)) {
      final json = await BackupArchive.unpack(path, (await appDataDir()).path);
      if (json != null) return parse(json);
    }
    if (ImportService.looksLikeZip(head) ||
        ImportService.looksLikeSqlite(head)) {
      throw Exception(
        'That is an export from another app, not a Streak backup. '
        'Use "Import from another app" for it.',
      );
    }

    return parse(
      const Utf8Decoder(allowMalformed: true)
          .convert(await File(path).readAsBytes()),
    );
  }

  static Future<List<int>> _head(String path) async {
    final file = await File(path).open();
    try {
      return await file.read(16);
    } finally {
      await file.close();
    }
  }

  static BackupData parse(String raw) {
    dynamic decoded;
    try {
      decoded = json.decode(raw);
    } catch (_) {
      throw Exception('That file is not a valid backup');
    }

    final List<dynamic> entries;
    final Map<String, dynamic> root;
    if (decoded is List) {
      entries = decoded;
      root = const {};
    } else if (decoded is Map && decoded['habits'] is List) {
      entries = decoded['habits'] as List;
      root = Map<String, dynamic>.from(decoded);
    } else {
      throw Exception('Unrecognised backup format');
    }

    var skipped = 0;
    List<T> collect<T>(Object? source, T Function(Map<String, dynamic>) build) {
      if (source is! List) return <T>[];
      final out = <T>[];
      for (final raw in source) {
        if (raw is! Map) {
          skipped++;
          continue;
        }
        try {
          out.add(build(Map<String, dynamic>.from(raw)));
        } catch (_) {
          skipped++;
        }
      }
      return out;
    }

    final habits = collect(entries, Habit.fromMap);
    // plus: the profile is a single record, not a list — parse it tolerantly
    // like the list collectors (bad record → counted as skipped, not fatal).
    // Hoisted so a skipped profile still lands in the skipped count.
    PlusProfile? plusProfile;
    if (root['plusProfile'] is Map) {
      try {
        plusProfile = PlusProfile.fromMap(
            Map<String, dynamic>.from(root['plusProfile'] as Map));
      } catch (_) {
        skipped++;
      }
    }
    // plus: hoisted so skipped records still land in the skipped count —
    // the constructor reads `skipped` before these args would evaluate.
    final weightEntries = collect(root['weightEntries'], WeightEntry.fromMap);
    final nutritionTargets =
        collect(root['nutritionTargets'], NutritionTarget.fromMap);
    // plus: phase 2 nutrition — absent keys in old backups parse as empty.
    final foods = collect(root['plusFoods'], FoodItem.fromMap);
    final meals = collect(root['plusMeals'], MealEntry.fromMap);
    final foodLogDays = collect(root['plusFoodLogDays'], FoodLogDay.fromMap);
    final waterEntries = collect(root['plusWater'], WaterEntry.fromMap);
    // plus: phase 3 wallet — absent keys in old backups parse as empty.
    final walletTransactions =
        collect(root['plusWalletTxns'], WalletTransaction.fromMap);
    final walletCategoryPrefs =
        collect(root['plusWalletCatPrefs'], WalletCategoryPref.fromMap);
    WalletSettings? walletSettings;
    if (root['plusWalletSettings'] is Map) {
      try {
        walletSettings = WalletSettings.fromMap(
            Map<String, dynamic>.from(root['plusWalletSettings'] as Map));
      } catch (_) {
        skipped++;
      }
    }
    // plus: phase 4 coach — absent keys in old backups parse as empty.
    final coachProviders =
        collect(root['plusCoachProviders'], CoachProvider.fromMap);
    CoachSettings? coachSettings;
    if (root['plusCoachSettings'] is Map) {
      try {
        coachSettings = CoachSettings.fromMap(
            Map<String, dynamic>.from(root['plusCoachSettings'] as Map));
      } catch (_) {
        skipped++;
      }
    }
    // plus: phase 4 coach (lane U) — absent keys in old backups parse
    // as empty.
    final coachMessages =
        collect(root['plusCoachMessages'], CoachChatMessage.fromMap);
    final coachReports =
        collect(root['plusCoachReports'], CoachReport.fromMap);
    // plus: coach conversations (multi-chat follow-up) — absent keys in
    // old backups parse as empty.
    final coachConversations = collect(
        root['plusCoachConversations'], CoachConversation.fromMap);
    // plus: phase-calendar — settings is a single map like the profile;
    // class schedules collect tolerantly (bad rows count as skipped).
    Map<String, Object?>? calendarSettings;
    if (root['plusCalendarSettings'] is Map) {
      calendarSettings =
          Map<String, Object?>.from(root['plusCalendarSettings'] as Map);
    }
    // tryParse returns null on bad rows — the `!` throws inside collect's
    // try, so malformed schedules count as skipped like every other type.
    final classSchedules = collect(
        root['plusClassSchedules'], (m) => ClassSchedule.tryParse(m)!);
    final data = BackupData(
      habits: habits,
      notes: collect(root['notes'], HabitNote.fromMap),
      focus: collect(root['focus'], FocusSession.fromMap),
      todos: collect(root['todos'], Todo.fromMap),
      todoTags: collect(root['todoTags'], TodoTag.fromMap),
      categories: collect(root['categories'], Category.fromMap),
      skipped: skipped,
      exportedAt: DateTime.tryParse((root['exportedAt'] ?? '') as String),
      settings: root['settings'] is Map
          ? Map<String, Object?>.from(root['settings'] as Map)
          : const {},
      device: root['device'] is String ? root['device'] as String : '',
      changes: _stamps(root['changes']),
      deleted: _stamps(root['deleted']),
      cleared: _stamps(root['cleared']),
      days: _stamps(root['days']),
      // plus: absent keys in old backups parse as empty / null.
      plusProfile: plusProfile,
      weightEntries: weightEntries,
      nutritionTargets: nutritionTargets,
      // plus: phase 2 nutrition
      foods: foods,
      meals: meals,
      foodLogDays: foodLogDays,
      waterEntries: waterEntries,
      // plus: phase 3 wallet
      walletTransactions: walletTransactions,
      walletCategoryPrefs: walletCategoryPrefs,
      walletSettings: walletSettings,
      // plus: phase 4 coach
      coachProviders: coachProviders,
      coachSettings: coachSettings,
      // plus: phase 4 coach (lane U)
      coachMessages: coachMessages,
      coachReports: coachReports,
      // plus: coach conversations (multi-chat follow-up)
      coachConversations: coachConversations,
      // plus: phase-calendar — absent keys in old backups parse as
      // empty / null.
      calendarSettings: calendarSettings,
      classSchedules: classSchedules,
    );

    if (data.isEmpty && data.deleted.isEmpty) {
      throw Exception('No habits found in that file');
    }
    return data;
  }

  static Map<String, int> _stamps(Object? source) => source is Map
      ? {
          for (final entry in source.entries)
            if (entry.value is int) '${entry.key}': entry.value as int,
        }
      : const {};
}
