import 'package:streak/features/fuel/data/fuel_dates.dart';

/// The single body-profile record stored in the `plus_profile` box under the
/// key `'profile'` (Streak+ phase 1, docs/plus/phase-1.md).
///
/// Every field except [weightUnit] and [updatedAt] may be null while the user
/// is still filling the profile in — an incomplete profile is not an error.
/// JSON shape:
/// `{sex, birthDate, heightCm, activityKey, targetWeightKg, weightUnit,
///   updatedAt}` with `sex` 'male'|'female', `birthDate` 'YYYY-MM-DD'|null,
/// `activityKey` one of the metabolism keys, `weightUnit` 'kg'|'lb' and
/// `updatedAt` epoch milliseconds.
class PlusProfile {
  const PlusProfile({
    this.sex,
    this.birthDate,
    this.heightCm,
    this.activityKey,
    this.targetWeightKg,
    this.weightUnit = weightUnitKg,
    required this.updatedAt,
  });

  static const weightUnitKg = 'kg';
  static const weightUnitLb = 'lb';

  static const sexMale = 'male';
  static const sexFemale = 'female';

  static const activitySedentary = 'sedentary';
  static const activityLight = 'light';
  static const activityModerate = 'moderate';
  static const activityVery = 'very';
  static const activityExtra = 'extra';

  static const activityKeys = {
    activitySedentary,
    activityLight,
    activityModerate,
    activityVery,
    activityExtra,
  };

  /// 'male' | 'female' | null while unset.
  final String? sex;

  /// 'YYYY-MM-DD' | null.
  final String? birthDate;

  /// Height in centimetres.
  final double? heightCm;

  /// One of [activityKeys] | null.
  final String? activityKey;

  /// Optional goal weight, always stored in kilograms.
  final double? targetWeightKg;

  /// 'kg' | 'lb' — display/input unit only; weights are stored in kg.
  final String weightUnit;

  /// Epoch milliseconds of the last edit; drives last-writer-wins merges.
  final int updatedAt;

  /// True when every input the metabolism estimate needs is present.
  bool get isComplete =>
      (sex == sexMale || sex == sexFemale) &&
      birthDate != null &&
      heightCm != null &&
      activityKey != null &&
      activityKeys.contains(activityKey);

  PlusProfile copyWith({
    String? sex,
    String? birthDate,
    double? heightCm,
    String? activityKey,
    double? targetWeightKg,
    String? weightUnit,
    int? updatedAt,
    bool clearBirthDate = false,
    bool clearHeightCm = false,
    bool clearActivityKey = false,
    bool clearTargetWeight = false,
    bool clearSex = false,
  }) =>
      PlusProfile(
        sex: clearSex ? null : (sex ?? this.sex),
        birthDate: clearBirthDate ? null : (birthDate ?? this.birthDate),
        heightCm: clearHeightCm ? null : (heightCm ?? this.heightCm),
        activityKey:
            clearActivityKey ? null : (activityKey ?? this.activityKey),
        targetWeightKg: clearTargetWeight
            ? null
            : (targetWeightKg ?? this.targetWeightKg),
        weightUnit: weightUnit ?? this.weightUnit,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'sex': sex,
        'birthDate': birthDate,
        'heightCm': heightCm,
        'activityKey': activityKey,
        'targetWeightKg': targetWeightKg,
        'weightUnit': weightUnit,
        'updatedAt': updatedAt,
      };

  factory PlusProfile.fromMap(Map<String, dynamic> map) {
    final birthDate = map['birthDate'] as String?;
    if (birthDate != null) requireFuelDayKey(birthDate); // throws on bad keys
    final sex = map['sex'] as String?;
    final activityKey = map['activityKey'] as String?;
    return PlusProfile(
      sex: sex == sexMale || sex == sexFemale ? sex : null,
      birthDate: birthDate,
      heightCm: (map['heightCm'] as num?)?.toDouble(),
      activityKey:
          activityKey != null && activityKeys.contains(activityKey)
              ? activityKey
              : null,
      targetWeightKg: (map['targetWeightKg'] as num?)?.toDouble(),
      weightUnit: map['weightUnit'] == weightUnitLb ? weightUnitLb : weightUnitKg,
      updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}
