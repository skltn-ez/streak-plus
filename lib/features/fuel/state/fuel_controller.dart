import 'package:flutter/foundation.dart';
import 'package:streak/core/database/local_store.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/metabolism.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/features/fuel/data/weight_stats.dart' as stats;
import 'package:uuid/uuid.dart';

/// Owns the Streak+ Fuel data: body profile, weight log and append-only
/// nutrition targets (docs/plus/phase-1.md). Loads all three `plus_*`
/// stores once, exposes them sorted plus derived getters, and writes
/// mutations through [LocalStore] so folder sync and backups see the
/// change stamps.
class FuelController extends ChangeNotifier {
  FuelController() {
    _profile = LocalStore.readPlusProfile();
    _weights = LocalStore.readWeightEntries()..sort(_weightOrder);
    _targets = LocalStore.readNutritionTargets()..sort(_targetOrder);
  }

  static const _ids = Uuid();

  PlusProfile? _profile;
  late List<WeightEntry> _weights;
  late List<NutritionTarget> _targets;

  // ---- raw state ------------------------------------------------------

  /// The saved profile, or null when the user has not set one up yet.
  PlusProfile? get profile => _profile;

  /// All weigh-ins, ascending by `localDate` then `createdAt`.
  List<WeightEntry> get weights => List.unmodifiable(_weights);

  /// All target rows, ascending by `effectiveFrom` then `createdAt`.
  List<NutritionTarget> get targets => List.unmodifiable(_targets);

  bool get hasProfile => _profile != null;

  /// True when every metabolism input is present.
  bool get profileComplete => _profile?.isComplete ?? false;

  /// Display/input unit from the profile ('kg' when no profile exists).
  String get weightUnit => _profile?.weightUnit ?? PlusProfile.weightUnitKg;

  // ---- derived weight stats -------------------------------------------

  /// Most recent weigh-in by (localDate, createdAt), or null.
  WeightEntry? get latestWeight => _weights.isEmpty ? null : _weights.last;

  /// Mean of each day's entries ('YYYY-MM-DD' → kg).
  Map<String, double> get dailyWeights => stats.dailyRepresentativeWeights(_weights);

  /// Trailing 7-day average over logged days only; null when nothing in
  /// the window was logged.
  double? get average7d =>
      stats.averageForLastDays(dailyWeights, 7, today: AppClock.today());

  /// Daily representative weights for the last 90 days, ascending,
  /// logged days only.
  List<({String day, double kg})> get chartSeries =>
      stats.chartSeries(dailyWeights, days: 90, today: AppClock.today());

  // ---- targets ---------------------------------------------------------

  /// The target row that applies on [localDate] ('YYYY-MM-DD'), or null.
  /// Rows effective in the future are invisible; ties resolve per
  /// `resolveNutritionTarget` (latest effectiveFrom, then createdAt).
  NutritionTarget? currentTargetFor(String localDate) =>
      resolveNutritionTarget(_targets, localDate);

  /// The target applying today.
  NutritionTarget? get currentTarget =>
      currentTargetFor(fuelDayKey(AppClock.today()));

  // ---- metabolism ------------------------------------------------------

  /// BMR/TDEE estimate, or null unless the profile is complete *and* at
  /// least one weigh-in exists (weight is an input). Always an estimate —
  /// the UI labels it as such.
  MetabolismEstimate? get metabolism {
    final profile = _profile;
    final weight = latestWeight;
    if (profile == null || weight == null) return null;
    return estimateMetabolism(profile, weightKg: weight.weightKg);
  }

  /// Suggested targets from [metabolism]; null under the same conditions.
  /// A suggestion only — nothing is saved until the user confirms.
  SuggestedTargets? get suggestedTargets {
    final estimate = metabolism;
    return estimate == null ? null : suggestTargets(estimate);
  }

  // ---- mutations --------------------------------------------------------

  /// Reloads all three stores (e.g. after a folder-sync pull).
  void reload() {
    _profile = LocalStore.readPlusProfile();
    _weights = LocalStore.readWeightEntries()..sort(_weightOrder);
    _targets = LocalStore.readNutritionTargets()..sort(_targetOrder);
    notifyListeners();
  }

  /// Saves the profile. [profile.updatedAt] should be set by the caller;
  /// pass a fresh [PlusProfile] built from the edited fields.
  Future<void> saveProfile(PlusProfile profile) async {
    _profile = profile;
    notifyListeners();
    await LocalStore.writePlusProfile(profile);
  }

  /// Removes the profile entirely (weight log and targets are kept).
  Future<void> clearProfile() async {
    _profile = null;
    notifyListeners();
    await LocalStore.removePlusProfile();
  }

  /// Convenience: updates only the display unit on the existing profile.
  /// Does nothing when no profile exists yet.
  Future<void> setWeightUnit(String unit) async {
    final profile = _profile;
    if (profile == null || profile.weightUnit == unit) return;
    await saveProfile(
      profile.copyWith(
        weightUnit: unit,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// Logs a weigh-in. [weightKg] must already be kilograms — convert from
  /// lb in the UI when `weightUnit == 'lb'`. [localDate] defaults to today
  /// and is stored as given (never derived later).
  Future<WeightEntry> addWeight({
    required double weightKg,
    String? localDate,
    String note = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = WeightEntry(
      id: _ids.v4(),
      localDate: localDate ?? fuelDayKey(AppClock.today()),
      weightKg: weightKg,
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _weights.add(entry);
    _weights.sort(_weightOrder);
    notifyListeners();
    await LocalStore.writeWeightEntry(entry);
    return entry;
  }

  /// Replaces an existing weigh-in (same id; bumps `updatedAt`).
  Future<void> updateWeight(WeightEntry entry) async {
    final index = _weights.indexWhere((w) => w.id == entry.id);
    if (index < 0) return;
    final updated = WeightEntry(
      id: entry.id,
      localDate: entry.localDate,
      weightKg: entry.weightKg,
      note: entry.note,
      createdAt: entry.createdAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _weights[index] = updated;
    _weights.sort(_weightOrder);
    notifyListeners();
    await LocalStore.writeWeightEntry(updated);
  }

  Future<void> removeWeight(String id) async {
    final before = _weights.length;
    _weights.removeWhere((w) => w.id == id);
    if (_weights.length == before) return;
    notifyListeners();
    await LocalStore.removeWeightEntry(id);
  }

  /// Appends a nutrition target row effective from [effectiveFrom]
  /// ('YYYY-MM-DD'). Rows are never edited — a correction is a new row.
  Future<NutritionTarget> addTarget({
    required String effectiveFrom,
    required int calories,
    required int proteinG,
    required int carbsG,
    required int fatG,
  }) async {
    final target = NutritionTarget(
      id: _ids.v4(),
      effectiveFrom: effectiveFrom,
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _targets.add(target);
    _targets.sort(_targetOrder);
    notifyListeners();
    await LocalStore.writeNutritionTarget(target);
    return target;
  }

  // ---- ordering ---------------------------------------------------------

  // 'YYYY-MM-DD' keys sort chronologically as plain strings.
  static int _weightOrder(WeightEntry a, WeightEntry b) {
    final byDay = a.localDate.compareTo(b.localDate);
    if (byDay != 0) return byDay;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }

  static int _targetOrder(NutritionTarget a, NutritionTarget b) {
    final byDay = a.effectiveFrom.compareTo(b.effectiveFrom);
    if (byDay != 0) return byDay;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
  }
}
