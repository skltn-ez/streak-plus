import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_page.dart';
import 'package:streak/core/express/express_type.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/minimal/minimal_kit.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_stats.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';
import 'package:streak/features/settings/state/settings_controller.dart';

/// Body-profile editor (Goals → Profile). Saves through
/// [FuelController.saveProfile]; the unit stays whatever the profile already
/// has ('kg' when no profile exists yet).
class ProfileFormPage extends StatefulWidget {
  const ProfileFormPage({super.key});

  @override
  State<ProfileFormPage> createState() => _ProfileFormPageState();
}

class _ProfileFormPageState extends State<ProfileFormPage> {
  late final PlusProfile? _existing;
  String? _sex;
  DateTime? _birth;
  String? _activity;
  final _height = TextEditingController();
  final _goalWeight = TextEditingController();
  bool _sexMissing = false;
  bool _birthMissing = false;
  bool _heightMissing = false;
  bool _heightInvalid = false;
  bool _activityMissing = false;
  bool _goalInvalid = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _existing = context.read<FuelController>().profile;
    final p = _existing;
    _sex = p?.sex;
    _birth = p?.birthDate == null ? null : DateTime.tryParse(p!.birthDate!);
    _activity = p?.activityKey;
    _height.text = p?.heightCm == null
        ? ''
        : (p!.heightCm! == p.heightCm!.roundToDouble()
              ? p.heightCm!.toInt().toString()
              : p.heightCm!.toString());
    _goalWeight.text = p?.targetWeightKg == null
        ? ''
        : fuelWeightInput(p!.targetWeightKg!, p.weightUnit);
  }

  @override
  void dispose() {
    _height.dispose();
    _goalWeight.dispose();
    super.dispose();
  }

  Future<void> _pickBirth() async {
    final today = AppClock.today();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birth ?? DateTime(1990),
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (picked != null) {
      setState(() {
        _birth = picked;
        _birthMissing = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final heightText = _height.text.trim();
    final height = double.tryParse(heightText.replaceAll(',', '.'));
    final unit = _existing?.weightUnit ?? PlusProfile.weightUnitKg;
    final goalText = _goalWeight.text.trim();
    double? goalKg;
    var goalBad = false;
    if (goalText.isNotEmpty) {
      final raw = double.tryParse(goalText.replaceAll(',', '.'));
      if (raw == null || raw <= 0) {
        goalBad = true;
      } else {
        final kg = unit == PlusProfile.weightUnitLb ? lbToKg(raw) : raw;
        if (kg < 20 || kg > 500) {
          goalBad = true;
        } else {
          goalKg = kg;
        }
      }
    }
    final heightMissing = heightText.isEmpty;
    final heightBad =
        !heightMissing && (height == null || height <= 0 || height > 300);
    setState(() {
      _sexMissing = _sex == null;
      _birthMissing = _birth == null;
      _heightMissing = heightMissing;
      _heightInvalid = heightBad;
      _activityMissing = _activity == null;
      _goalInvalid = goalBad;
      _saving = true;
    });
    if (_sexMissing ||
        _birthMissing ||
        _heightMissing ||
        _heightInvalid ||
        _activityMissing ||
        _goalInvalid) {
      setState(() => _saving = false);
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await context.read<FuelController>().saveProfile(
      PlusProfile(
        sex: _sex,
        birthDate: fuelDayKey(_birth!),
        heightCm: height,
        activityKey: _activity,
        targetWeightKg: goalKg,
        weightUnit: unit,
        updatedAt: now,
      ),
    );
    if (!mounted) return;
    AppSnackbar.success(context, context.l10n.plus_profile_saved);
    AppNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.watch<SettingsController>();
    final minimal = settings.isMinimalStyle;
    final express = settings.isExpressStyle;
    final unit = _existing?.weightUnit ?? PlusProfile.weightUnitKg;
    final locale = Localizations.localeOf(context).toString();

    return Scaffold(
      appBar: express
          ? expressBar()
          : AppBar(
              toolbarHeight: minimal ? 52 : null,
              title: minimal ? null : Text(l10n.plus_profile_edit),
              leading: minimal && Navigator.of(context).canPop()
                  ? IconButton(
                      icon: const Icon(LucideIcons.arrowLeft),
                      onPressed: () => AppNavigator.pop(),
                    )
                  : null,
            ),
      body: ScrollTopFade(
        child: ListView(
          padding: context.pagePadding(20, 10, 20, 40),
          children: [
            if (minimal)
              MinimalTitle(title: l10n.plus_profile_title)
            else if (express)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.plus_profile_title,
                      style: ExpressType.headline.at(24, weight: 850),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  l10n.plus_profile_title,
                  style: sheetTitleStyle(context, size: 22),
                ),
              ),

            // ---- Sex ----------------------------------------------------
            FuelFieldLabel(l10n.plus_sex),
            Row(
              children: [
                Expanded(
                  child: _ChoicePill(
                    label: l10n.plus_sex_male,
                    selected: _sex == PlusProfile.sexMale,
                    onTap: () => setState(() {
                      _sex = PlusProfile.sexMale;
                      _sexMissing = false;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ChoicePill(
                    label: l10n.plus_sex_female,
                    selected: _sex == PlusProfile.sexFemale,
                    onTap: () => setState(() {
                      _sex = PlusProfile.sexFemale;
                      _sexMissing = false;
                    }),
                  ),
                ),
              ],
            ),
            if (_sexMissing) _FieldError(l10n.plus_required_field),
            const SizedBox(height: 16),

            // ---- Birth date ----------------------------------------------
            FuelFieldLabel(l10n.plus_birth_date),
            FuelPickField(
              icon: LucideIcons.calendarDays,
              label: l10n.plus_birth_date,
              value: _birth == null
                  ? '—'
                  : '${fuelDayText(fuelDayKey(_birth!), locale)}'
                        '${fuelAge(fuelDayKey(_birth!)) != null ? ' · ${l10n.plus_age(fuelAge(fuelDayKey(_birth!))!)}' : ''}',
              onTap: _pickBirth,
            ),
            if (_birthMissing) _FieldError(l10n.plus_required_field),
            const SizedBox(height: 16),

            // ---- Height --------------------------------------------------
            FuelFieldLabel(l10n.plus_height),
            Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _height,
                    hint: '170',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  l10n.plus_height_unit,
                  style: sheetBodyStyle(context, color: context.tokens.muted),
                ),
              ],
            ),
            if (_heightMissing) _FieldError(l10n.plus_required_field),
            if (_heightInvalid) _FieldError(l10n.plus_invalid_number),
            const SizedBox(height: 16),

            // ---- Activity -------------------------------------------------
            FuelFieldLabel(l10n.plus_activity),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final key in PlusProfile.activityKeys)
                  _ChoicePill(
                    label: fuelActivityLabel(context, key),
                    selected: _activity == key,
                    onTap: () => setState(() {
                      _activity = key;
                      _activityMissing = false;
                    }),
                  ),
              ],
            ),
            if (_activityMissing) _FieldError(l10n.plus_required_field),
            const SizedBox(height: 16),

            // ---- Goal weight (optional) -----------------------------------
            FuelFieldLabel(
              l10n.plus_goal_weight,
              trailing: Text(
                '${l10n.plus_goal_weight_hint} · ${fuelUnitLabel(context, unit)}',
                style: sheetLabelStyle(context, size: 11),
              ),
            ),
            AppTextField(
              controller: _goalWeight,
              hint: l10n.plus_goal_weight_hint,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            if (_goalInvalid) _FieldError(l10n.plus_invalid_number),
            const SizedBox(height: 24),

            FuelButton(
              label: l10n.save,
              icon: LucideIcons.check,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sheetOptionStyle(
              context,
              selected: selected,
              color: selected ? scheme.onPrimary : context.tokens.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4),
      child: Text(
        text,
        style: sheetBodyStyle(context, size: 12, color: context.tokens.danger),
      ),
    );
  }
}
