import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/routing/app_navigator.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/metabolism.dart';
import 'package:streak/features/fuel/data/nutrition_target.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/pages/profile_form_page.dart';
import 'package:streak/features/fuel/pages/weight_page.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';

/// Goals segment of the Fuel tab: body profile, metabolism estimate and
/// append-only daily nutrition targets.
class GoalsPage extends StatelessWidget {
  const GoalsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final fuel = context.watch<FuelController>();
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final estimate = fuel.metabolism;
    final suggestion = fuel.suggestedTargets;
    final current = fuel.currentTarget;
    final targets = fuel.targets;

    return ScrollTopFade(
      child: ListView(
        padding: context.pagePadding(20, 10, 20, 40),
        children: [
          // ---- Profile -------------------------------------------------
          SectionLabel(l10n.plus_profile_title),
          _ProfileCard(profile: fuel.profile),
          const SizedBox(height: 22),

          // ---- Estimate ------------------------------------------------
          if (estimate != null && suggestion != null) ...[
            _EstimateCard(
              estimate: estimate,
              suggestion: suggestion,
              unit: fuel.weightUnit,
            ),
            const SizedBox(height: 22),
          ] else ...[
            // plus: name the first missing estimate input and offer to fix it.
            _EstimateHint(fuel: fuel),
            const SizedBox(height: 22),
          ],

          // ---- Targets -------------------------------------------------
          SectionLabel(l10n.plus_targets_title),
          if (current == null)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 14),
              child: Text(
                l10n.plus_targets_empty,
                style: sheetBodyStyle(context, color: context.tokens.muted),
              ),
            )
          else
            _CurrentTargetCard(target: current, locale: locale),
          const SizedBox(height: 12),
          FuelButton(
            label: l10n.plus_targets_add,
            icon: LucideIcons.plus,
            tonal: true,
            onPressed: () async {
              final saved = await showFuelSheet<bool>(
                context,
                const _TargetSheet(),
              );
              if (saved == true && context.mounted) {
                AppSnackbar.success(context, context.l10n.plus_targets_saved);
              }
            },
          ),
          if (targets.isNotEmpty) ...[
            const SizedBox(height: 22),
            SectionLabel(l10n.plus_targets_history),
            FuelCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = targets.length - 1; i >= 0; i--) ...[
                    if (i != targets.length - 1)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: context.colors.outlineVariant.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    _TargetTile(
                      target: targets[i],
                      locale: locale,
                      isCurrent: current != null && targets[i].id == current.id,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Estimate hint — names the first missing input instead of a generic message
// ---------------------------------------------------------------------------

class _EstimateHint extends StatelessWidget {
  const _EstimateHint({required this.fuel});

  final FuelController fuel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = fuel.profile;

    // plus: first missing input wins; the list order matches the profile form.
    final (message, actionLabel, icon, onTap) = switch (profile) {
      null => (
          l10n.plus_profile_empty,
          l10n.plus_profile_setup,
          LucideIcons.user,
          () => AppNavigator.push<bool>(const ProfileFormPage()),
        ),
      _ => _profileHint(context, l10n, profile),
    };

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.info, size: 16, color: context.tokens.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: sheetBodyStyle(context, color: context.tokens.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FuelButton(
            label: actionLabel,
            icon: icon,
            tonal: true,
            onPressed: onTap,
          ),
        ],
      ),
    );
  }

  (String, String, IconData, VoidCallback) _profileHint(
    BuildContext context,
    AppLocalizations l10n,
    PlusProfile profile,
  ) {
    void openProfile() =>
        AppNavigator.push<bool>(const ProfileFormPage());
    void openWeight() => openWeightSheet(context);

    if (profile.sex == null) {
      return (l10n.plus_estimate_missing_sex, l10n.plus_estimate_complete,
          LucideIcons.user, openProfile);
    }
    if (profile.birthDate == null) {
      return (l10n.plus_estimate_missing_birth, l10n.plus_estimate_complete,
          LucideIcons.user, openProfile);
    }
    if (profile.heightCm == null) {
      return (l10n.plus_estimate_missing_height, l10n.plus_estimate_complete,
          LucideIcons.user, openProfile);
    }
    if (profile.activityKey == null ||
        !PlusProfile.activityKeys.contains(profile.activityKey)) {
      return (l10n.plus_estimate_missing_activity, l10n.plus_estimate_complete,
          LucideIcons.user, openProfile);
    }
    // plus: complete profile but no weigh-in yet — weight is an estimate input.
    return (l10n.plus_estimate_missing_weight, l10n.plus_weight_add,
        LucideIcons.scale, openWeight);
  }
}

// ---------------------------------------------------------------------------
// Profile card
// ---------------------------------------------------------------------------

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.profile});

  final PlusProfile? profile;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final p = profile;
    final unit = p?.weightUnit ?? PlusProfile.weightUnitKg;

    final rows = <(String, String)>[
      if (p?.sex != null) (l10n.plus_sex, fuelSexLabel(context, p!.sex)),
      if (p?.birthDate != null) ...[
        (
          l10n.plus_birth_date,
          '${fuelDayText(p!.birthDate!, locale)}'
              '${fuelAge(p.birthDate) != null ? ' · ${l10n.plus_age(fuelAge(p.birthDate)!)}' : ''}',
        ),
      ],
      if (p?.heightCm != null)
        (l10n.plus_height, '${p!.heightCm!.round()} ${l10n.plus_height_unit}'),
      if (p?.activityKey != null)
        (l10n.plus_activity, fuelActivityLabel(context, p!.activityKey)),
      if (p?.targetWeightKg != null)
        (
          l10n.plus_goal_weight,
          fuelWeightText(p!.targetWeightKg!, unit, l10n),
        ),
    ];

    return FuelCard(
      onTap: () => AppNavigator.push<bool>(const ProfileFormPage()),
      child: rows.isEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.plus_profile_empty, style: sheetBodyStyle(context)),
                const SizedBox(height: 12),
                _EditButton(label: l10n.plus_profile_edit),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 110,
                          child: Text(
                            label,
                            style: sheetLabelStyle(context),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            value,
                            style: sheetOptionStyle(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                _EditButton(label: l10n.plus_profile_edit),
              ],
            ),
    );
  }
}

class _EditButton extends StatelessWidget {
  const _EditButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    // plus: primaryContainer/onPrimaryContainer keeps ≥4.5:1 contrast.
    final scheme = context.colors;
    return InkWell(
      onTap: () => AppNavigator.push<bool>(const ProfileFormPage()),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.pencil,
              size: 15,
              color: scheme.onPrimaryContainer,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: sheetOptionStyle(
                context,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Estimate card
// ---------------------------------------------------------------------------

class _EstimateCard extends StatelessWidget {
  const _EstimateCard({
    required this.estimate,
    required this.suggestion,
    required this.unit,
  });

  final MetabolismEstimate estimate;
  final SuggestedTargets suggestion;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    final kcal = estimate.tdee.round();

    final recap = <String>[
      if (fuelSexLabel(context, estimate.sex).isNotEmpty)
        fuelSexLabel(context, estimate.sex),
      l10n.plus_age(estimate.age),
      '${estimate.heightCm.round()} ${l10n.plus_height_unit}',
      if (fuelActivityLabel(context, estimate.activityKey).isNotEmpty)
        fuelActivityLabel(context, estimate.activityKey),
      fuelWeightText(estimate.weightKg, unit, l10n),
    ].join(' · ');

    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.calculator,
                size: 18,
                color: context.colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.plus_estimate_title,
                  style: sheetHeadingStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$kcal ${l10n.plus_kcal}',
            style: sheetFigureStyle(context, size: 30),
          ),
          Text(l10n.plus_tdee, style: sheetLabelStyle(context)),
          const SizedBox(height: 10),
          _RecapRow(
            label: l10n.plus_bmr,
            value: '${estimate.bmr.round()} ${l10n.plus_kcal}',
          ),
          const SizedBox(height: 4),
          Text(recap, style: sheetBodyStyle(context, size: 12.5, color: muted)),
          const SizedBox(height: 10),
          Text(
            l10n.plus_estimate_note,
            style: sheetBodyStyle(context, size: 12, color: muted),
          ),
          const SizedBox(height: 14),
          FuelButton(
            label: l10n.plus_estimate_use,
            icon: LucideIcons.target,
            onPressed: () async {
              final saved = await showFuelSheet<bool>(
                context,
                _TargetSheet(prefill: suggestion),
              );
              if (saved == true && context.mounted) {
                AppSnackbar.success(context, context.l10n.plus_targets_saved);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _RecapRow extends StatelessWidget {
  const _RecapRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(label, style: sheetLabelStyle(context)),
        ),
        Expanded(child: Text(value, style: sheetOptionStyle(context))),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Current target + history tiles
// ---------------------------------------------------------------------------

class _CurrentTargetCard extends StatelessWidget {
  const _CurrentTargetCard({required this.target, required this.locale});

  final NutritionTarget target;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${target.calories} ${l10n.plus_kcal}',
                      style: sheetFigureStyle(context, size: 26),
                    ),
                    Text(l10n.plus_calories, style: sheetLabelStyle(context)),
                  ],
                ),
              ),
              _Macro(
                label: l10n.plus_protein,
                grams: target.proteinG,
                l10n: l10n,
              ),
              const SizedBox(width: 14),
              _Macro(label: l10n.plus_carbs, grams: target.carbsG, l10n: l10n),
              const SizedBox(width: 14),
              _Macro(label: l10n.plus_fat, grams: target.fatG, l10n: l10n),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${l10n.plus_target_effective_from}: '
            '${fuelDayText(target.effectiveFrom, locale)}',
            style: sheetBodyStyle(
              context,
              size: 12.5,
              color: context.tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _Macro extends StatelessWidget {
  const _Macro({
    required this.label,
    required this.grams,
    required this.l10n,
  });

  final String label;
  final int grams;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text('$grams ${l10n.plus_grams}', style: sheetOptionStyle(context)),
        Text(label, style: sheetLabelStyle(context, size: 11)),
      ],
    );
  }
}

class _TargetTile extends StatelessWidget {
  const _TargetTile({
    required this.target,
    required this.locale,
    required this.isCurrent,
  });

  final NutritionTarget target;
  final String locale;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (isCurrent) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: context.colors.primary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fuelDayText(target.effectiveFrom, locale),
                  style: sheetOptionStyle(context),
                ),
                const SizedBox(height: 2),
                Text(
                  '${target.calories} ${l10n.plus_kcal} · '
                  '${l10n.plus_protein} ${target.proteinG}${l10n.plus_grams} · '
                  '${l10n.plus_carbs} ${target.carbsG}${l10n.plus_grams} · '
                  '${l10n.plus_fat} ${target.fatG}${l10n.plus_grams}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: sheetBodyStyle(context, size: 12, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Target editor sheet (manual + estimate prefill)
// ---------------------------------------------------------------------------

class _TargetSheet extends StatefulWidget {
  const _TargetSheet({this.prefill});

  final SuggestedTargets? prefill;

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  late final TextEditingController _calories;
  late final TextEditingController _protein;
  late final TextEditingController _carbs;
  late final TextEditingController _fat;
  late DateTime _effectiveFrom;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final prefill = widget.prefill;
    _calories = TextEditingController(text: '${prefill?.calories ?? ''}');
    _protein = TextEditingController(text: '${prefill?.proteinG ?? ''}');
    _carbs = TextEditingController(text: '${prefill?.carbsG ?? ''}');
    _fat = TextEditingController(text: '${prefill?.fatG ?? ''}');
    _effectiveFrom = AppClock.today();
  }

  @override
  void dispose() {
    _calories.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _effectiveFrom,
      firstDate: DateTime(2000),
      lastDate: AppClock.today().addDays(730),
    );
    if (picked != null) setState(() => _effectiveFrom = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final calories = _int(_calories);
    final protein = _int(_protein);
    final carbs = _int(_carbs);
    final fat = _int(_fat);
    final valid =
        calories != null &&
        protein != null &&
        carbs != null &&
        fat != null &&
        calories > 0 &&
        protein >= 0 &&
        carbs >= 0 &&
        fat >= 0;
    if (!valid) {
      setState(() => _error = context.l10n.plus_invalid_number);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    await context.read<FuelController>().addTarget(
      effectiveFrom: fuelDayKey(_effectiveFrom),
      calories: calories,
      proteinG: protein,
      carbsG: carbs,
      fatG: fat,
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();

    Widget numberField(String label, TextEditingController c) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FuelFieldLabel('$label (${l10n.plus_grams})'),
        AppTextField(
          controller: c,
          hint: '0',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 14),
      ],
    );

    return FuelSheetScaffold(
      title: l10n.plus_targets_add,
      icon: LucideIcons.target,
      saveLabel: l10n.save,
      onSave: _save,
      children: [
        FuelFieldLabel('${l10n.plus_calories} (${l10n.plus_kcal})'),
        AppTextField(
          controller: _calories,
          hint: '0',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 14),
        numberField(l10n.plus_protein, _protein),
        numberField(l10n.plus_carbs, _carbs),
        numberField(l10n.plus_fat, _fat),
        FuelPickField(
          icon: LucideIcons.calendarDays,
          label: l10n.plus_target_effective_from,
          value: fuelDayText(fuelDayKey(_effectiveFrom), locale),
          onTap: _pickDay,
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            style: sheetBodyStyle(
              context,
              size: 12.5,
              color: context.tokens.danger,
            ),
          ),
        ],
      ],
    );
  }
}
