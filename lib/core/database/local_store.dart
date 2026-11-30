import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:streak/core/database/data_location.dart';
import 'package:streak/core/utils/app_dirs.dart';
import 'package:streak/features/habits/data/category.dart';
import 'package:streak/features/habits/data/habit.dart';
import 'package:streak/features/focus/data/focus_session.dart';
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
// plus: phase 4 coach
import 'package:streak/features/coach/data/coach_provider.dart';
import 'package:streak/features/coach/data/coach_settings.dart';
// plus: phase 4 coach (lane U)
import 'package:streak/features/coach/data/coach_conversation.dart';
import 'package:streak/features/coach/data/coach_message.dart';
import 'package:streak/features/coach/data/coach_report.dart';
// plus: phase-calendar
import 'package:streak/features/calendar/data/class_schedule.dart';

class LocalStore {
  const LocalStore._();

  static const _habitsBox = 'habits';
  static const _settingsBox = 'settings';
  static const _categoriesBox = 'categories';
  static const _notesBox = 'notes';
  static const _focusBox = 'focus';
  static const _todosBox = 'todos';
  static const _todoTagsBox = 'todo_tags';
  // plus:
  static const _plusProfileBox = 'plus_profile';
  static const _plusWeightsBox = 'plus_weights';
  static const _plusTargetsBox = 'plus_targets';
  // plus: phase 2 nutrition boxes
  static const _plusFoodsBox = 'plus_foods';
  static const _plusMealsBox = 'plus_meals';
  static const _plusFoodLogDaysBox = 'plus_food_log_days';
  static const _plusWaterBox = 'plus_water';
  // plus: phase 3 wallet boxes
  static const _plusWalletTxnsBox = 'plus_wallet_txns';
  static const _plusWalletCatPrefsBox = 'plus_wallet_cat_prefs';
  static const _plusWalletSettingsBox = 'plus_wallet_settings';
  // plus: phase 4 coach boxes (Lane U adds plus_coach_messages/reports)
  static const _plusCoachProvidersBox = 'plus_coach_providers';
  static const _plusCoachSettingsBox = 'plus_coach_settings';
  // plus: phase 4 coach (lane U) — chat history + briefing cache
  static const _plusCoachMessagesBox = 'plus_coach_messages';
  static const _plusCoachReportsBox = 'plus_coach_reports';
  // plus: coach conversations (multi-chat follow-up)
  static const _plusCoachConversationsBox = 'plus_coach_conversations';
  // plus: phase-calendar boxes
  static const _plusCalendarSettingsBox = 'plus_calendar_settings';
  static const _plusClassSchedulesBox = 'plus_class_schedules';
  // plus: phase-calendar — the settings record is a singleton keyed like
  // the other plus settings rows.
  static const calendarSettingsRecordId = 'settings';
  static const _plusProfileKey = 'profile';
  static const _changesKey = 'syncChanges';
  static const _deletedKey = 'syncDeleted';
  static const _clearedKey = 'syncCleared';
  static const _daysKey = 'syncDays';
  static const _deviceKey = 'deviceId';
  static const _quietZone = #streakQuiet;
  static const _forgetAfter = Duration(days: 120);

  static late Box _habits;
  static late Box _settings;
  static late Box _categories;
  static late Box _notes;
  static late Box _focus;
  static late Box _todos;
  static late Box _todoTags;
  // plus:
  static late Box _plusProfile;
  static late Box _plusWeights;
  static late Box _plusTargets;
  // plus: phase 2 nutrition boxes
  static late Box _plusFoods;
  static late Box _plusMeals;
  static late Box _plusFoodLogDays;
  static late Box _plusWater;
  // plus: phase 3 wallet boxes
  static late Box _plusWalletTxns;
  static late Box _plusWalletCatPrefs;
  static late Box _plusWalletSettings;
  // plus: phase 4 coach boxes
  static late Box _plusCoachProviders;
  static late Box _plusCoachSettings;
  // plus: phase 4 coach (lane U)
  static late Box _plusCoachMessages;
  static late Box _plusCoachReports;
  // plus: coach conversations (multi-chat follow-up)
  static late Box _plusCoachConversations;
  // plus: phase-calendar boxes
  static late Box _plusCalendarSettings;
  static late Box _plusClassSchedules;

  static int _writing = 0;
  static String _habitsStamp = '';
  static String _todosStamp = '';

  static bool get isWriting => _writing > 0;

  static void Function()? onChanged;
  static Map<String, int>? _changes;
  static Map<String, int>? _deleted;
  static Map<String, int>? _cleared;
  static Map<String, int>? _days;
  static Completer<void>? _idle;

  static Map<String, int> _stamps(String key) => {
        for (final entry in settingMap(key).entries)
          if (entry.value is int) entry.key: entry.value as int,
      };

  static Map<String, int> get changes => _changes ??= _stamps(_changesKey);

  static Map<String, int> get deleted => _deleted ??= _forgetOld(_stamps(_deletedKey));

  static Map<String, int> get cleared => _cleared ??= _stamps(_clearedKey);

  static Map<String, int> get days => _days ??= _forgetOld(_stamps(_daysKey));

  static Map<String, int> _forgetOld(Map<String, int> marks) {
    final limit = DateTime.now().subtract(_forgetAfter).millisecondsSinceEpoch;
    return marks..removeWhere((_, at) => at < limit);
  }

  static int? changedAt(String id) => changes[id];

  static int? deletedAt(String id) => deleted[id];

  static int? clearedAt(String id) => cleared[id];

  static bool get _tracking => setting('autoBackupFolder', '').isNotEmpty;

  static bool get _quiet => Zone.current[_quietZone] == true;

  static Future<void> stampChange(String id, int at) async {
    changes[id] = at;
    await _settings.put(_changesKey, Map<String, int>.of(changes));
    if (deleted.remove(id) != null) {
      await _settings.put(_deletedKey, Map<String, int>.of(deleted));
    }
  }

  static Future<void> stampDeleted(String id, int at) async {
    deleted[id] = at;
    changes.remove(id);
    await _settings.put(_deletedKey, Map<String, int>.of(deleted));
    await _settings.put(_changesKey, Map<String, int>.of(changes));
  }

  static Future<void> stampCleared(Iterable<String> ids, int at) async {
    for (final id in ids) {
      cleared[id] = at;
    }
    await _settings.put(_clearedKey, Map<String, int>.of(cleared));
  }

  static Future<void> stampDays(Map<String, int> marks) async {
    if (marks.isEmpty) return;
    days.addAll(marks);
    await _settings.put(_daysKey, Map<String, int>.of(days));
  }

  static Future<void> _touchDays(Habit habit) async {
    if (_quiet || !_tracking) return;
    final before = LocalStore.habit(habit.id)?.completions ?? const {};
    final now = DateTime.now().millisecondsSinceEpoch;
    await stampDays({
      for (final day in {...before.keys, ...habit.completions.keys})
        if (jsonEncode(before[day]?.toMap()) !=
            jsonEncode(habit.completions[day]?.toMap()))
          '${habit.id}|$day': now,
    });
  }

  static Future<void> _touch(Iterable<String> ids) async {
    if (_quiet) return;
    if (_tracking) {
      final now = DateTime.now().millisecondsSinceEpoch;
      var revived = false;
      for (final id in ids) {
        changes[id] = now;
        revived = deleted.remove(id) != null || revived;
      }
      await _settings.put(_changesKey, Map<String, int>.of(changes));
      if (revived) await _settings.put(_deletedKey, Map<String, int>.of(deleted));
    }
    onChanged?.call();
  }

  static Future<void> _removed(Iterable<String> ids) async {
    if (_quiet || ids.isEmpty) return;
    if (_tracking) {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in ids) {
        deleted[id] = now;
        changes.remove(id);
      }
      await _settings.put(_deletedKey, Map<String, int>.of(deleted));
      await _settings.put(_changesKey, Map<String, int>.of(changes));
    }
    onChanged?.call();
  }

  static Future<T> quietly<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {_quietZone: true});

  static Future<void> idle() async {
    // plus: loop — a finishing write can chain into another one, so wait
    // until the count is really zero, not just once.
    while (_writing > 0) {
      await (_idle ??= Completer<void>()).future;
    }
  }

  // plus: test stability — every mutating box call is counted here so
  // tests can await LocalStore.idle() before Hive.close() and no write
  // ever lands on a closed box (docs/plus/TEST-STABILITY.md).
  static void _trackWrite(Future<dynamic> pending) {
    _writing++;
    // plus: the callback must run on the root zone — a write started
    // inside a widget test's FakeAsync would otherwise hold its
    // completion hostage until the next pump and idle() would never
    // see the count reach zero.
    Zone.root.run(() {
      unawaited(
        pending.then(
          (_) => _writeDone(),
          onError: (_) => _writeDone(),
        ),
      );
    });
  }

  static void _writeDone() {
    _writing--;
    if (_writing == 0) {
      _idle?.complete();
      _idle = null;
    }
  }

  static Future<Box> _open(String name) async =>
      _TrackedBox<dynamic>(await Hive.openBox(name));

  // plus: test stability — background jobs (widget sync timers) check
  // this before touching the boxes, so work that outlives a test's
  // Hive.close() skips quietly instead of throwing on a closed box.
  // Every box is checked: init() opens them one at a time, so a single
  // box can be open while a later one still points at its closed
  // predecessor.
  static bool get boxesOpen {
    try {
      return _habits.isOpen &&
          _settings.isOpen &&
          _categories.isOpen &&
          _notes.isOpen &&
          _focus.isOpen &&
          _todos.isOpen &&
          _todoTags.isOpen &&
          _plusProfile.isOpen &&
          _plusWeights.isOpen &&
          _plusTargets.isOpen &&
          _plusFoods.isOpen &&
          _plusMeals.isOpen &&
          _plusFoodLogDays.isOpen &&
          _plusWater.isOpen &&
          _plusWalletTxns.isOpen &&
          _plusWalletCatPrefs.isOpen &&
          _plusWalletSettings.isOpen &&
          _plusCoachProviders.isOpen &&
          _plusCoachSettings.isOpen &&
          _plusCoachMessages.isOpen &&
          _plusCoachReports.isOpen &&
          _plusCoachConversations.isOpen &&
          _plusCalendarSettings.isOpen &&
          _plusClassSchedules.isOpen;
    } catch (_) {
      return false;
    }
  }

  static String get deviceId {
    final saved = setting(_deviceKey, '');
    if (saved.isNotEmpty) return saved;
    final random = Random.secure();
    final made = List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join();
    _settings.put(_deviceKey, made);
    return made;
  }

  static Future<T> guardWrites<T>(Future<T> Function() action) async {
    _writing++;
    try {
      return await action();
    } finally {
      _writeDone();
    }
  }

  static Future<void> init() async {
    if (isMobile) {
      await Hive.initFlutter();
    } else {
      Hive.init((await appDataDir()).path);
    }
    _habits = await _open(_habitsBox);
    _habitsStamp = _stampOf(_habits);
    _settings = await _open(_settingsBox);
    _changes = null;
    _deleted = null;
    _cleared = null;
    _days = null;
    _categories = await _open(_categoriesBox);
    _notes = await _open(_notesBox);
    _focus = await _open(_focusBox);
    _todos = await _open(_todosBox);
    _todosStamp = _stampOf(_todos);
    _todoTags = await _open(_todoTagsBox);
    // plus:
    _plusProfile = await _open(_plusProfileBox);
    _plusWeights = await _open(_plusWeightsBox);
    _plusTargets = await _open(_plusTargetsBox);
    // plus: phase 2 nutrition boxes
    _plusFoods = await _open(_plusFoodsBox);
    _plusMeals = await _open(_plusMealsBox);
    _plusFoodLogDays = await _open(_plusFoodLogDaysBox);
    _plusWater = await _open(_plusWaterBox);
    // plus: phase 3 wallet boxes
    _plusWalletTxns = await _open(_plusWalletTxnsBox);
    _plusWalletCatPrefs = await _open(_plusWalletCatPrefsBox);
    _plusWalletSettings = await _open(_plusWalletSettingsBox);
    // plus: phase 4 coach boxes
    _plusCoachProviders = await _open(_plusCoachProvidersBox);
    _plusCoachSettings = await _open(_plusCoachSettingsBox);
    // plus: phase 4 coach (lane U)
    _plusCoachMessages = await _open(_plusCoachMessagesBox);
    _plusCoachReports = await _open(_plusCoachReportsBox);
    // plus: coach conversations (multi-chat follow-up)
    _plusCoachConversations =
        await _open(_plusCoachConversationsBox);
    // plus: phase-calendar boxes
    _plusCalendarSettings = await _open(_plusCalendarSettingsBox);
    _plusClassSchedules = await _open(_plusClassSchedulesBox);
    final movedFrom = DataLocation.rewriteFrom;
    if (movedFrom != null) await _followMove(movedFrom);
    // plus: fold pre-conversations single-thread history into one
    // conversation — idempotent, safe to run on every start.
    await migrateCoachConversations();
  }

  static Future<void> _followMove(String from) async {
    final to = (await appDataDir()).path;
    for (final box in [
      _habits,
      _settings,
      _categories,
      _notes,
      _focus,
      _todos,
      _todoTags,
      // plus:
      _plusProfile,
      _plusWeights,
      _plusTargets,
      // plus: phase 2 nutrition boxes
      _plusFoods,
      _plusMeals,
      _plusFoodLogDays,
      _plusWater,
      // plus: phase 3 wallet boxes
      _plusWalletTxns,
      _plusWalletCatPrefs,
      _plusWalletSettings,
      // plus: phase 4 coach boxes
      _plusCoachProviders,
      _plusCoachSettings,
      // plus: phase 4 coach (lane U)
      _plusCoachMessages,
      _plusCoachReports,
      // plus: coach conversations (multi-chat follow-up)
      _plusCoachConversations,
      // plus: phase-calendar boxes
      _plusCalendarSettings,
      _plusClassSchedules,
    ]) {
      for (final key in box.keys.toList()) {
        final value = box.get(key);
        final moved = DataLocation.rewrite(value, from, to);
        if (!identical(moved, value)) await box.put(key, moved);
      }
      await box.flush();
    }
    DataLocation.finish();
  }

  static List<Todo> readTodos() {
    final result = <Todo>[];
    for (final raw in _todos.values) {
      try {
        result.add(Todo.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable to-do: $e');
      }
    }
    return result;
  }

  static Future<void> writeTodo(Todo todo) async {
    await _todos.put(todo.id, todo.toMap());
    _todosStamp = _stampOf(_todos);
    await _touch([todo.id]);
  }

  static Todo? todo(String id) {
    try {
      final raw = _todos.get(id);
      return raw is Map ? Todo.fromMap(Map<String, dynamic>.from(raw)) : null;
    } catch (_) {
      return null;
    }
  }

  static bool get todosChangedElsewhere {
    final stamp = _stampOf(_todos);
    return stamp.isEmpty || stamp != _todosStamp;
  }

  static Future<void> reloadTodos() async {
    if (_writing > 0) return;
    if (_todos.isOpen) await _todos.close();
    _todos = await _open(_todosBox);
    _todosStamp = _stampOf(_todos);
  }

  static Future<void> writeTodos(Iterable<Todo> todos) async {
    await _todos.putAll({for (final todo in todos) todo.id: todo.toMap()});
    await _touch(todos.map((todo) => todo.id));
  }

  static Future<void> removeTodo(String id) async {
    await _todos.delete(id);
    await _removed([id]);
  }

  static Future<void> removeTodos(Iterable<String> ids) async {
    await _todos.deleteAll(ids);
    await _removed(ids);
  }

  static List<TodoTag> readTodoTags() {
    final result = <TodoTag>[];
    for (final raw in _todoTags.values) {
      try {
        result.add(TodoTag.fromJson(raw as String));
      } catch (e) {
        debugPrint('Skipped an unreadable tag: $e');
      }
    }
    return result;
  }

  static Future<void> writeTodoTag(TodoTag tag) async {
    await _todoTags.put(tag.id, tag.toJson());
    await _touch([tag.id]);
  }

  static TodoTag? todoTag(String id) {
    try {
      final raw = _todoTags.get(id);
      return raw is String ? TodoTag.fromJson(raw) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> removeTodoTag(String id) async {
    await _todoTags.delete(id);
    await _removed([id]);
  }

  // plus: Fuel data — profile singleton, weight log, append-only targets.
  // Mirrors the todos accessors: tolerant readers, _touch on writes,
  // _removed on deletes so folder sync sees every change.

  static PlusProfile? readPlusProfile() {
    try {
      final raw = _plusProfile.get(_plusProfileKey);
      return raw is Map
          ? PlusProfile.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (e) {
      debugPrint('Skipped an unreadable profile: $e');
      return null;
    }
  }

  static Future<void> writePlusProfile(PlusProfile profile) async {
    await _plusProfile.put(_plusProfileKey, profile.toMap());
    await _touch([_plusProfileKey]);
  }

  static Future<void> removePlusProfile() async {
    await _plusProfile.delete(_plusProfileKey);
    await _removed([_plusProfileKey]);
  }

  static List<WeightEntry> readWeightEntries() {
    final result = <WeightEntry>[];
    for (final raw in _plusWeights.values) {
      try {
        result.add(WeightEntry.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable weight entry: $e');
      }
    }
    return result;
  }

  static WeightEntry? weightEntry(String id) {
    try {
      final raw = _plusWeights.get(id);
      return raw is Map
          ? WeightEntry.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeWeightEntry(WeightEntry entry) async {
    await _plusWeights.put(entry.id, entry.toMap());
    await _touch([entry.id]);
  }

  static Future<void> writeWeightEntries(Iterable<WeightEntry> entries) async {
    await _plusWeights.putAll({for (final e in entries) e.id: e.toMap()});
    await _touch(entries.map((e) => e.id));
  }

  static Future<void> removeWeightEntry(String id) async {
    await _plusWeights.delete(id);
    await _removed([id]);
  }

  static Future<void> removeWeightEntries(Iterable<String> ids) async {
    await _plusWeights.deleteAll(ids);
    await _removed(ids);
  }

  static List<NutritionTarget> readNutritionTargets() {
    final result = <NutritionTarget>[];
    for (final raw in _plusTargets.values) {
      try {
        result.add(
            NutritionTarget.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable nutrition target: $e');
      }
    }
    return result;
  }

  static NutritionTarget? nutritionTarget(String id) {
    try {
      final raw = _plusTargets.get(id);
      return raw is Map
          ? NutritionTarget.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeNutritionTarget(NutritionTarget target) async {
    await _plusTargets.put(target.id, target.toMap());
    await _touch([target.id]);
  }

  static Future<void> writeNutritionTargets(
      Iterable<NutritionTarget> targets) async {
    await _plusTargets.putAll({for (final t in targets) t.id: t.toMap()});
    await _touch(targets.map((t) => t.id));
  }

  // Targets are append-only in phase 1; removal exists only so folder sync
  // deletions propagate if a `_removed` stamp ever arrives for one.
  static Future<void> removeNutritionTarget(String id) async {
    await _plusTargets.delete(id);
    await _removed([id]);
  }

  static Future<void> removeNutritionTargets(Iterable<String> ids) async {
    await _plusTargets.deleteAll(ids);
    await _removed(ids);
  }

  // plus: phase 2 nutrition — foods/recipes, logged meals (snapshots),
  // day-complete marks and water entries. Same contract as above:
  // tolerant readers, _touch on writes, _removed on deletes.

  static List<FoodItem> readFoods() {
    final result = <FoodItem>[];
    for (final raw in _plusFoods.values) {
      try {
        result.add(FoodItem.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable food: $e');
      }
    }
    return result;
  }

  static FoodItem? food(String id) {
    try {
      final raw = _plusFoods.get(id);
      return raw is Map
          ? FoodItem.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeFood(FoodItem food) async {
    await _plusFoods.put(food.id, food.toMap());
    await _touch([food.id]);
  }

  static Future<void> writeFoods(Iterable<FoodItem> foods) async {
    await _plusFoods.putAll({for (final f in foods) f.id: f.toMap()});
    await _touch(foods.map((f) => f.id));
  }

  static Future<void> removeFood(String id) async {
    await _plusFoods.delete(id);
    await _removed([id]);
  }

  static Future<void> removeFoods(Iterable<String> ids) async {
    await _plusFoods.deleteAll(ids);
    await _removed(ids);
  }

  static List<MealEntry> readMeals() {
    final result = <MealEntry>[];
    for (final raw in _plusMeals.values) {
      try {
        result.add(MealEntry.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable meal: $e');
      }
    }
    return result;
  }

  static MealEntry? meal(String id) {
    try {
      final raw = _plusMeals.get(id);
      return raw is Map
          ? MealEntry.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeMeal(MealEntry meal) async {
    await _plusMeals.put(meal.id, meal.toMap());
    await _touch([meal.id]);
  }

  static Future<void> writeMeals(Iterable<MealEntry> meals) async {
    await _plusMeals.putAll({for (final m in meals) m.id: m.toMap()});
    await _touch(meals.map((m) => m.id));
  }

  static Future<void> removeMeal(String id) async {
    await _plusMeals.delete(id);
    await _removed([id]);
  }

  static Future<void> removeMeals(Iterable<String> ids) async {
    await _plusMeals.deleteAll(ids);
    await _removed(ids);
  }

  // FoodLogDay rows are keyed by localDate — the key IS the record id for
  // sync purposes, so change/deletion stamps use the day key.
  static List<FoodLogDay> readFoodLogDays() {
    final result = <FoodLogDay>[];
    for (final raw in _plusFoodLogDays.values) {
      try {
        result.add(
            FoodLogDay.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable food log day: $e');
      }
    }
    return result;
  }

  static FoodLogDay? foodLogDay(String localDate) {
    try {
      final raw = _plusFoodLogDays.get(localDate);
      return raw is Map
          ? FoodLogDay.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeFoodLogDay(FoodLogDay day) async {
    await _plusFoodLogDays.put(day.localDate, day.toMap());
    await _touch([day.localDate]);
  }

  static Future<void> writeFoodLogDays(Iterable<FoodLogDay> days) async {
    await _plusFoodLogDays
        .putAll({for (final d in days) d.localDate: d.toMap()});
    await _touch(days.map((d) => d.localDate));
  }

  static Future<void> removeFoodLogDay(String localDate) async {
    await _plusFoodLogDays.delete(localDate);
    await _removed([localDate]);
  }

  static Future<void> removeFoodLogDays(Iterable<String> localDates) async {
    await _plusFoodLogDays.deleteAll(localDates);
    await _removed(localDates);
  }

  static List<WaterEntry> readWaterEntries() {
    final result = <WaterEntry>[];
    for (final raw in _plusWater.values) {
      try {
        result.add(WaterEntry.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable water entry: $e');
      }
    }
    return result;
  }

  static WaterEntry? waterEntry(String id) {
    try {
      final raw = _plusWater.get(id);
      return raw is Map
          ? WaterEntry.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeWaterEntry(WaterEntry entry) async {
    await _plusWater.put(entry.id, entry.toMap());
    await _touch([entry.id]);
  }

  static Future<void> writeWaterEntries(Iterable<WaterEntry> entries) async {
    await _plusWater.putAll({for (final e in entries) e.id: e.toMap()});
    await _touch(entries.map((e) => e.id));
  }

  static Future<void> removeWaterEntry(String id) async {
    await _plusWater.delete(id);
    await _removed([id]);
  }

  static Future<void> removeWaterEntries(Iterable<String> ids) async {
    await _plusWater.deleteAll(ids);
    await _removed(ids);
  }

  // plus: phase 3 wallet — transactions, per-category prefs and the
  // single settings record. Same contract: tolerant readers, _touch on
  // writes, _removed on deletes so folder sync sees every change.

  static List<WalletTransaction> readWalletTransactions() {
    final result = <WalletTransaction>[];
    for (final raw in _plusWalletTxns.values) {
      try {
        result.add(
            WalletTransaction.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable wallet transaction: $e');
      }
    }
    return result;
  }

  static WalletTransaction? walletTransaction(String id) {
    try {
      final raw = _plusWalletTxns.get(id);
      return raw is Map
          ? WalletTransaction.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeWalletTransaction(WalletTransaction txn) async {
    await _plusWalletTxns.put(txn.id, txn.toMap());
    await _touch([txn.id]);
  }

  static Future<void> writeWalletTransactions(
      Iterable<WalletTransaction> txns) async {
    await _plusWalletTxns.putAll({for (final t in txns) t.id: t.toMap()});
    await _touch(txns.map((t) => t.id));
  }

  static Future<void> removeWalletTransaction(String id) async {
    await _plusWalletTxns.delete(id);
    await _removed([id]);
  }

  static Future<void> removeWalletTransactions(Iterable<String> ids) async {
    await _plusWalletTxns.deleteAll(ids);
    await _removed(ids);
  }

  static List<WalletCategoryPref> readWalletCategoryPrefs() {
    final result = <WalletCategoryPref>[];
    for (final raw in _plusWalletCatPrefs.values) {
      try {
        result.add(WalletCategoryPref.fromMap(
            Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable wallet category pref: $e');
      }
    }
    return result;
  }

  static WalletCategoryPref? walletCategoryPref(String id) {
    try {
      final raw = _plusWalletCatPrefs.get(id);
      return raw is Map
          ? WalletCategoryPref.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeWalletCategoryPref(WalletCategoryPref pref) async {
    await _plusWalletCatPrefs.put(pref.id, pref.toMap());
    await _touch([pref.id]);
  }

  static Future<void> writeWalletCategoryPrefs(
      Iterable<WalletCategoryPref> prefs) async {
    await _plusWalletCatPrefs
        .putAll({for (final p in prefs) p.id: p.toMap()});
    await _touch(prefs.map((p) => p.id));
  }

  static Future<void> removeWalletCategoryPref(String id) async {
    await _plusWalletCatPrefs.delete(id);
    await _removed([id]);
  }

  static Future<void> removeWalletCategoryPrefs(Iterable<String> ids) async {
    await _plusWalletCatPrefs.deleteAll(ids);
    await _removed(ids);
  }

  // The settings record is a singleton keyed walletSettingsRecordId —
  // synced like the profile (last-writer-wins by updatedAt).
  static WalletSettings? readWalletSettings() {
    try {
      final raw = _plusWalletSettings.get(walletSettingsRecordId);
      return raw is Map
          ? WalletSettings.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (e) {
      debugPrint('Skipped an unreadable wallet settings: $e');
      return null;
    }
  }

  static Future<void> writeWalletSettings(WalletSettings settings) async {
    await _plusWalletSettings.put(walletSettingsRecordId, settings.toMap());
    await _touch([walletSettingsRecordId]);
  }

  static Future<void> removeWalletSettings() async {
    await _plusWalletSettings.delete(walletSettingsRecordId);
    await _removed([walletSettingsRecordId]);
  }

  // plus: phase 4 coach — provider records (API keys never touch Hive;
  // they live in SecureKeyStore) and the single coach settings row.
  // Same contract: tolerant readers, _touch on writes, _removed on
  // deletes so folder sync sees every change.

  static List<CoachProvider> readCoachProviders() {
    final result = <CoachProvider>[];
    for (final raw in _plusCoachProviders.values) {
      try {
        result.add(CoachProvider.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable coach provider: $e');
      }
    }
    return result;
  }

  static CoachProvider? coachProvider(String id) {
    try {
      final raw = _plusCoachProviders.get(id);
      return raw is Map
          ? CoachProvider.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeCoachProvider(CoachProvider provider) async {
    await _plusCoachProviders.put(provider.id, provider.toMap());
    await _touch([provider.id]);
  }

  static Future<void> writeCoachProviders(
      Iterable<CoachProvider> providers) async {
    await _plusCoachProviders
        .putAll({for (final p in providers) p.id: p.toMap()});
    await _touch(providers.map((p) => p.id));
  }

  static Future<void> removeCoachProvider(String id) async {
    await _plusCoachProviders.delete(id);
    await _removed([id]);
  }

  static Future<void> removeCoachProviders(Iterable<String> ids) async {
    await _plusCoachProviders.deleteAll(ids);
    await _removed(ids);
  }

  // The settings record is a singleton keyed coachSettingsRecordId —
  // synced last-writer-wins by updatedAt like wallet_settings.
  static CoachSettings? readCoachSettings() {
    try {
      final raw = _plusCoachSettings.get(coachSettingsRecordId);
      return raw is Map
          ? CoachSettings.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (e) {
      debugPrint('Skipped an unreadable coach settings: $e');
      return null;
    }
  }

  static Future<void> writeCoachSettings(CoachSettings settings) async {
    await _plusCoachSettings.put(coachSettingsRecordId, settings.toMap());
    await _touch([coachSettingsRecordId]);
  }

  static Future<void> removeCoachSettings() async {
    await _plusCoachSettings.delete(coachSettingsRecordId);
    await _removed([coachSettingsRecordId]);
  }

  // plus: phase 4 coach (lane U) — chat messages and briefing reports,
  // keyed by record id. Same contract: tolerant readers, _touch on
  // writes, _removed on deletes so folder sync sees every change.

  static List<CoachChatMessage> readCoachMessages() {
    final result = <CoachChatMessage>[];
    for (final raw in _plusCoachMessages.values) {
      try {
        result.add(CoachChatMessage.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable coach message: $e');
      }
    }
    return result;
  }

  static CoachChatMessage? coachMessage(String id) {
    try {
      final raw = _plusCoachMessages.get(id);
      return raw is Map
          ? CoachChatMessage.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeCoachMessage(CoachChatMessage message) async {
    await _plusCoachMessages.put(message.id, message.toMap());
    await _touch([message.id]);
  }

  static Future<void> writeCoachMessages(
      Iterable<CoachChatMessage> messages) async {
    await _plusCoachMessages
        .putAll({for (final m in messages) m.id: m.toMap()});
    await _touch(messages.map((m) => m.id));
  }

  static Future<void> removeCoachMessage(String id) async {
    await _plusCoachMessages.delete(id);
    await _removed([id]);
  }

  static Future<void> removeCoachMessages(Iterable<String> ids) async {
    await _plusCoachMessages.deleteAll(ids);
    await _removed(ids);
  }

  static List<CoachReport> readCoachReports() {
    final result = <CoachReport>[];
    for (final raw in _plusCoachReports.values) {
      try {
        result.add(CoachReport.fromMap(Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable coach report: $e');
      }
    }
    return result;
  }

  static CoachReport? coachReport(String id) {
    try {
      final raw = _plusCoachReports.get(id);
      return raw is Map
          ? CoachReport.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeCoachReport(CoachReport report) async {
    await _plusCoachReports.put(report.id, report.toMap());
    await _touch([report.id]);
  }

  static Future<void> writeCoachReports(Iterable<CoachReport> reports) async {
    await _plusCoachReports.putAll({for (final r in reports) r.id: r.toMap()});
    await _touch(reports.map((r) => r.id));
  }

  static Future<void> removeCoachReport(String id) async {
    await _plusCoachReports.delete(id);
    await _removed([id]);
  }

  static Future<void> removeCoachReports(Iterable<String> ids) async {
    await _plusCoachReports.deleteAll(ids);
    await _removed(ids);
  }

  // plus: coach conversations (multi-chat follow-up) — same contract:
  // tolerant readers, _touch on writes, _removed on deletes.

  static List<CoachConversation> readCoachConversations() {
    final result = <CoachConversation>[];
    for (final raw in _plusCoachConversations.values) {
      try {
        result.add(CoachConversation.fromMap(
            Map<String, dynamic>.from(raw as Map)));
      } catch (e) {
        debugPrint('Skipped an unreadable coach conversation: $e');
      }
    }
    return result;
  }

  static CoachConversation? coachConversation(String id) {
    try {
      final raw = _plusCoachConversations.get(id);
      return raw is Map
          ? CoachConversation.fromMap(Map<String, dynamic>.from(raw))
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeCoachConversation(
      CoachConversation conversation) async {
    await _plusCoachConversations
        .put(conversation.id, conversation.toMap());
    await _touch([conversation.id]);
  }

  static Future<void> writeCoachConversations(
      Iterable<CoachConversation> conversations) async {
    await _plusCoachConversations.putAll(
        {for (final c in conversations) c.id: c.toMap()});
    await _touch(conversations.map((c) => c.id));
  }

  static Future<void> removeCoachConversation(String id) async {
    await _plusCoachConversations.delete(id);
    await _removed([id]);
  }

  static Future<void> removeCoachConversations(Iterable<String> ids) async {
    await _plusCoachConversations.deleteAll(ids);
    await _removed(ids);
  }

  // plus: phase-calendar — the settings singleton (enabled flag,
  // selected calendar ids, Uni calendar id) stored as one untyped map
  // keyed calendarSettingsRecordId, and class schedules keyed by class
  // id. Same contract: tolerant readers, _touch on writes, _removed on
  // deletes so folder sync sees every change.

  static Map<String, dynamic>? readCalendarSettings() {
    try {
      final raw = _plusCalendarSettings.get(calendarSettingsRecordId);
      return raw is Map ? Map<String, dynamic>.from(raw) : null;
    } catch (e) {
      debugPrint('Skipped an unreadable calendar settings: $e');
      return null;
    }
  }

  static Future<void> writeCalendarSettings(
      Map<String, dynamic> settings) async {
    await _plusCalendarSettings
        .put(calendarSettingsRecordId, Map<String, dynamic>.from(settings));
    await _touch([calendarSettingsRecordId]);
  }

  static Future<void> removeCalendarSettings() async {
    await _plusCalendarSettings.delete(calendarSettingsRecordId);
    await _removed([calendarSettingsRecordId]);
  }

  static List<ClassSchedule> readClassSchedules() {
    final result = <ClassSchedule>[];
    for (final raw in _plusClassSchedules.values) {
      final parsed = ClassSchedule.tryParse(raw);
      if (parsed != null) {
        result.add(parsed);
      } else {
        debugPrint('Skipped an unreadable class schedule: $raw');
      }
    }
    return result;
  }

  static ClassSchedule? classSchedule(String id) {
    try {
      final raw = _plusClassSchedules.get(id);
      return ClassSchedule.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeClassSchedule(ClassSchedule cls) async {
    await _plusClassSchedules.put(cls.id, cls.toMap());
    await _touch([cls.id]);
  }

  static Future<void> writeClassSchedules(Iterable<ClassSchedule> classes) async {
    await _plusClassSchedules
        .putAll({for (final c in classes) c.id: c.toMap()});
    await _touch(classes.map((c) => c.id));
  }

  static Future<void> removeClassSchedule(String id) async {
    await _plusClassSchedules.delete(id);
    await _removed([id]);
  }

  /// plus: folds pre-conversations history into conversations. Rows
  /// written before `conversationId` existed get assigned: all orphan
  /// messages join ONE migrated conversation titled from the first user
  /// message; messages pointing at a conversation id with no record get
  /// a record synthesized the same way (sync can deliver messages before
  /// their conversation). Idempotent — safe on every start and after
  /// folder-sync merges.
  static Future<void> migrateCoachConversations() async {
    final messages = readCoachMessages();
    final orphans = [
      for (final m in messages)
        if (m.conversationId.isEmpty) m,
    ];
    final known = {
      for (final c in readCoachConversations()) c.id,
    };
    final missing = <String>{
      for (final m in messages)
        if (m.conversationId.isNotEmpty && !known.contains(m.conversationId))
          m.conversationId,
    };

    if (orphans.isEmpty && missing.isEmpty) return;

    Future<CoachConversation> synthesize(
        Iterable<CoachChatMessage> group) async {
      final sorted = group.toList()
        ..sort((a, b) {
          final byTime = a.createdAtMs.compareTo(b.createdAtMs);
          return byTime != 0 ? byTime : a.id.compareTo(b.id);
        });
      final firstUser = sorted.firstWhere(
        (m) => m.isUser,
        orElse: () => sorted.first,
      );
      final newest = sorted.last;
      final conversation = CoachConversation.create(
        title: CoachConversation.titleFromMessage(firstUser.content),
        createdAtMs: sorted.first.createdAtMs,
        updatedAtMs: newest.createdAtMs,
      );
      await writeCoachConversation(conversation);
      return conversation;
    }

    String? migratedId;
    if (orphans.isNotEmpty) {
      final conversation = await synthesize(orphans);
      migratedId = conversation.id;
      await writeCoachMessages([
        for (final m in orphans) m.copyWith(conversationId: migratedId),
      ]);
    }
    for (final convId in missing) {
      final group = [
        for (final m in messages)
          if (m.conversationId == convId) m,
      ];
      await synthesize(group);
    }
  }

  static List<FocusSession> readFocusSessions() {
    final result = <FocusSession>[];
    for (final raw in _focus.values) {
      result.add(FocusSession.fromMap(Map<String, dynamic>.from(raw as Map)));
    }
    return result;
  }

  static Future<void> writeFocusSession(FocusSession session) async {
    await _focus.put(session.id, session.toMap());
    await _touch([session.id]);
  }

  static FocusSession? focusSession(String id) {
    try {
      final raw = _focus.get(id);
      return raw is Map ? FocusSession.fromMap(Map<String, dynamic>.from(raw)) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> removeFocusSessions(Iterable<String> ids) async {
    for (final id in ids) {
      await _focus.delete(id);
    }
    await _removed(ids);
  }

  static Future<void> removeFocusFor(String habitId) async {
    final ids = readFocusSessions()
        .where((s) => s.habitId == habitId)
        .map((s) => s.id)
        .toList();
    for (final id in ids) {
      await _focus.delete(id);
    }
    await _removed(ids);
  }

  static List<HabitNote> readNotes() {
    final result = <HabitNote>[];
    for (final raw in _notes.values) {
      result.add(HabitNote.fromMap(Map<String, dynamic>.from(raw as Map)));
    }
    return result;
  }

  static Future<void> writeNote(HabitNote note) async {
    await _notes.put(note.id, note.toMap());
    await _touch([note.id]);
  }

  static HabitNote? note(String id) {
    try {
      final raw = _notes.get(id);
      return raw is Map ? HabitNote.fromMap(Map<String, dynamic>.from(raw)) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> removeNote(String id) async {
    await _notes.delete(id);
    await _removed([id]);
  }

  static Future<void> removeNotesFor(String habitId) async {
    final ids = readNotes()
        .where((n) => n.habitId == habitId)
        .map((n) => n.id)
        .toList();
    for (final id in ids) {
      await _notes.delete(id);
    }
    await _removed(ids);
  }

  static Map<String, Habit> readHabits() {
    final result = <String, Habit>{};
    for (final raw in _habits.values) {
      try {
        final habit = Habit.fromJson(raw as String);
        result[habit.id] = habit;
      } catch (e) {
        debugPrint('Skipped an unreadable habit: $e');
      }
    }
    return result;
  }

  static Habit? habit(String id) {
    try {
      final raw = _habits.get(id);
      return raw is String ? Habit.fromJson(raw) : null;
    } catch (_) {
      return null;
    }
  }

  static String? habitName(String id) => habit(id)?.name;

  static Future<void> writeHabit(Habit habit) async {
    await _touchDays(habit);
    await _habits.put(habit.id, habit.toJson());
    _habitsStamp = _stampOf(_habits);
    await _touch([habit.id]);
  }

  static String _stampOf(Box box) {
    final path = box.path;
    if (path == null) return '';
    try {
      final stat = File(path).statSync();
      return '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
    } catch (_) {
      return '';
    }
  }

  static bool get habitsChangedElsewhere {
    final stamp = _stampOf(_habits);
    return stamp.isEmpty || stamp != _habitsStamp;
  }

  static Future<void> removeHabit(String id) async {
    await _habits.delete(id);
    await _removed([id]);
  }

  static Future<void> reloadHabits() async {
    if (_writing > 0) return;
    if (_habits.isOpen) await _habits.close();
    _habits = await _open(_habitsBox);
    _habitsStamp = _stampOf(_habits);
  }

  static List<Category> readCategories() {
    final result = <Category>[];
    for (final raw in _categories.values) {
      try {
        result.add(Category.fromJson(raw as String));
      } catch (e) {
        debugPrint('Skipped an unreadable category: $e');
      }
    }
    return result;
  }

  static Future<void> writeCategory(Category category) =>
      _categories.put(category.id, category.toJson());

  static Future<void> removeCategory(String id) => _categories.delete(id);

  static String categoryKey(String name) => name.trim().toLowerCase();

  static Future<void> mergeCategory(Category category) async {
    final key = categoryKey(category.name);
    final taken = readCategories()
        .any((c) => c.id != category.id && categoryKey(c.name) == key);
    if (!taken) await writeCategory(category);
  }

  static Future<List<Category>> readCategoriesOnce() async {
    final kept = <String, Category>{};
    final all = readCategories()
      ..sort((a, b) {
        final byOrder = a.order.compareTo(b.order);
        return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
      });
    for (final category in all) {
      final key = categoryKey(category.name);
      if (kept.containsKey(key)) {
        await removeCategory(category.id);
      } else {
        kept[key] = category;
      }
    }
    return kept.values.toList();
  }

  static bool get hasCategories => _categories.isNotEmpty;

  static T setting<T>(String key, T fallback) {
    final value = _settings.get(key, defaultValue: fallback);
    return value is T ? value : fallback;
  }

  static Map<String, dynamic> settingMap(String key) {
    final value = _settings.get(key);
    return value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  }

  static Future<void> writeSetting(String key, Object value) =>
      _settings.put(key, value);

  static Future<void> clearProgress() async {
    final habits = readHabits().values.toList();
    for (final habit in habits) {
      await writeHabit(habit.copyWith(completions: const {}));
    }
    if (_tracking) {
      await stampCleared(
        habits.map((h) => h.id),
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    final gone = [..._notes.keys.cast<String>(), ..._focus.keys.cast<String>()];
    await _notes.clear();
    await _focus.clear();
    await _removed(gone);
  }

  static Future<void> wipeContent() async {
    await _habits.clear();
    await _notes.clear();
    await _focus.clear();
    await _todos.clear();
    await _todoTags.clear();
    // plus:
    await _plusProfile.clear();
    await _plusWeights.clear();
    await _plusTargets.clear();
    // plus: phase 2 nutrition boxes
    await _plusFoods.clear();
    await _plusMeals.clear();
    await _plusFoodLogDays.clear();
    await _plusWater.clear();
    // plus: phase 3 wallet boxes
    await _plusWalletTxns.clear();
    await _plusWalletCatPrefs.clear();
    await _plusWalletSettings.clear();
    // plus: phase 4 coach boxes
    await _plusCoachProviders.clear();
    await _plusCoachSettings.clear();
    // plus: phase 4 coach (lane U)
    await _plusCoachMessages.clear();
    await _plusCoachReports.clear();
    // plus: coach conversations (multi-chat follow-up)
    await _plusCoachConversations.clear();
    // plus: phase-calendar boxes
    await _plusCalendarSettings.clear();
    await _plusClassSchedules.clear();
    await _categories.clear();
  }

  static Future<void> wipeEverything() async {
    await _habits.clear();
    await _notes.clear();
    await _focus.clear();
    await _todos.clear();
    await _todoTags.clear();
    // plus:
    await _plusProfile.clear();
    await _plusWeights.clear();
    await _plusTargets.clear();
    // plus: phase 2 nutrition boxes
    await _plusFoods.clear();
    await _plusMeals.clear();
    await _plusFoodLogDays.clear();
    await _plusWater.clear();
    // plus: phase 3 wallet boxes
    await _plusWalletTxns.clear();
    await _plusWalletCatPrefs.clear();
    await _plusWalletSettings.clear();
    // plus: phase 4 coach boxes
    await _plusCoachProviders.clear();
    await _plusCoachSettings.clear();
    // plus: phase 4 coach (lane U)
    await _plusCoachMessages.clear();
    await _plusCoachReports.clear();
    // plus: coach conversations (multi-chat follow-up)
    await _plusCoachConversations.clear();
    // plus: phase-calendar boxes
    await _plusCalendarSettings.clear();
    await _plusClassSchedules.clear();
    await _categories.clear();
    await _settings.clear();
    _changes = null;
    _deleted = null;
    _cleared = null;
    _days = null;
  }
}

// plus: test stability — every box LocalStore opens is wrapped so each
// mutating call counts as an in-flight write. Tests await
// LocalStore.idle() before Hive.close(), which is what keeps a late
// write from ever hitting a closed box (docs/plus/TEST-STABILITY.md).
class _TrackedBox<E> implements Box<E> {
  _TrackedBox(this._inner);

  final Box<E> _inner;

  Future<T> _w<T>(Future<T> pending) {
    LocalStore._trackWrite(pending);
    return pending;
  }

  @override
  String get name => _inner.name;
  @override
  bool get isOpen => _inner.isOpen;
  @override
  String? get path => _inner.path;
  @override
  bool get lazy => _inner.lazy;
  @override
  Iterable<dynamic> get keys => _inner.keys;
  @override
  int get length => _inner.length;
  @override
  bool get isEmpty => _inner.isEmpty;
  @override
  bool get isNotEmpty => _inner.isNotEmpty;
  @override
  dynamic keyAt(int index) => _inner.keyAt(index);
  @override
  Stream<BoxEvent> watch({dynamic key}) => _inner.watch(key: key);
  @override
  bool containsKey(dynamic key) => _inner.containsKey(key);
  @override
  E? get(dynamic key, {E? defaultValue}) =>
      _inner.get(key, defaultValue: defaultValue);
  @override
  E? getAt(int index) => _inner.getAt(index);
  @override
  Map<dynamic, E> toMap() => _inner.toMap();
  @override
  Iterable<E> get values => _inner.values;
  @override
  Iterable<E> valuesBetween({dynamic startKey, dynamic endKey}) =>
      _inner.valuesBetween(startKey: startKey, endKey: endKey);

  @override
  Future<void> put(dynamic key, E value) => _w(_inner.put(key, value));
  @override
  Future<void> putAt(int index, E value) => _w(_inner.putAt(index, value));
  @override
  Future<void> putAll(Map<dynamic, E> entries) => _w(_inner.putAll(entries));
  @override
  Future<int> add(E value) => _w(_inner.add(value));
  @override
  Future<Iterable<int>> addAll(Iterable<E> values) => _w(_inner.addAll(values));
  @override
  Future<void> delete(dynamic key) => _w(_inner.delete(key));
  @override
  Future<void> deleteAt(int index) => _w(_inner.deleteAt(index));
  @override
  Future<void> deleteAll(Iterable<dynamic> keys) => _w(_inner.deleteAll(keys));
  @override
  Future<void> compact() => _w(_inner.compact());
  @override
  Future<int> clear() => _w(_inner.clear());
  @override
  Future<void> close() => _w(_inner.close());
  @override
  Future<void> deleteFromDisk() => _w(_inner.deleteFromDisk());
  @override
  Future<void> flush() => _w(_inner.flush());
}
