import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/extensions/date_extensions.dart';
import 'package:streak/core/extensions/inset_extensions.dart';
import 'package:streak/core/i18n/l10n.dart';
import 'package:streak/core/utils/app_snackbar.dart';
import 'package:streak/core/widgets/app_confirm_dialog.dart';
import 'package:streak/core/widgets/app_empty_state.dart';
import 'package:streak/core/widgets/app_text_field.dart';
import 'package:streak/core/widgets/section_label.dart';
import 'package:streak/core/widgets/segmented_selector.dart';
import 'package:streak/core/widgets/sheet_type.dart';
import 'package:streak/core/widgets/top_fade.dart';
import 'package:streak/features/fuel/data/fuel_dates.dart';
import 'package:streak/features/fuel/data/profile.dart';
import 'package:streak/features/fuel/data/weight_entry.dart';
import 'package:streak/features/fuel/data/weight_stats.dart';
import 'package:streak/features/fuel/state/fuel_controller.dart';
import 'package:streak/features/fuel/widgets/fuel_kit.dart';

/// Weight segment of the Fuel tab: stat cards, log/edit sheet, kg/lb unit
/// toggle, 90-day trend chart and the weigh-in list.
class WeightPage extends StatelessWidget {
  const WeightPage({super.key});

  @override
  Widget build(BuildContext context) {
    final fuel = context.watch<FuelController>();
    final l10n = context.l10n;
    final unit = fuel.weightUnit;
    final weights = fuel.weights;
    final series = fuel.chartSeries;
    final locale = Localizations.localeOf(context).toString();

    return ScrollTopFade(
      child: ListView(
        padding: context.pagePadding(20, 10, 20, 40),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FuelButton(
                  label: l10n.plus_weight_add,
                  icon: LucideIcons.plus,
                  onPressed: () => openWeightSheet(context),
                ),
              ),
              if (fuel.hasProfile) ...[
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Tooltip(
                    message: l10n.plus_weight_unit,
                    // plus: shared segmented control (compact inline variant)
                    child: SegmentedSelector(
                      labels: [l10n.plus_weight_kg, l10n.plus_weight_lb],
                      index: unit == PlusProfile.weightUnitLb ? 1 : 0,
                      onChanged: (i) => fuel.setWeightUnit(
                        i == 1
                            ? PlusProfile.weightUnitLb
                            : PlusProfile.weightUnitKg,
                      ),
                      expand: false,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          if (weights.isEmpty)
            AppEmptyState(
              icon: LucideIcons.scale,
              title: l10n.plus_weight_empty_title,
              message: l10n.plus_weight_empty_sub,
            )
          else ...[
            _StatsRow(fuel: fuel, unit: unit),
            const SizedBox(height: 14),
            if (series.isNotEmpty) ...[
              FuelCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.plus_weight_trend,
                      style: sheetHeadingStyle(context),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 180,
                      child: _WeightChart(
                        series: series,
                        average: fuel.average7d,
                        unit: unit,
                        locale: locale,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            SectionLabel(l10n.plus_weight_value),
            FuelCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = weights.length - 1; i >= 0; i--) ...[
                    if (i != weights.length - 1)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: context.colors.outlineVariant.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    _WeightTile(
                      entry: weights[i],
                      unit: unit,
                      locale: locale,
                      onTap: () =>
                          openWeightSheet(context, editing: weights[i]),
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

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.fuel, required this.unit});

  final FuelController fuel;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final latest = fuel.latestWeight;
    return Row(
      children: [
        Expanded(
          child: _StatTile(
            label: l10n.plus_weight_latest,
            value: latest == null
                ? '—'
                : fuelWeightText(latest.weightKg, unit, l10n),
            icon: LucideIcons.scale,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _StatTile(
            label: l10n.plus_weight_avg_7d,
            value: fuel.average7d == null
                ? '—'
                : fuelWeightText(fuel.average7d!, unit, l10n),
            icon: LucideIcons.chartLine,
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    return FuelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: context.tokens.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sheetLabelStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sheetFigureStyle(context, size: 24, color: scheme.onSurface),
          ),
        ],
      ),
    );
  }
}

class _WeightTile extends StatelessWidget {
  const _WeightTile({
    required this.entry,
    required this.unit,
    required this.locale,
    required this.onTap,
  });

  final WeightEntry entry;
  final String unit;
  final String locale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.tokens.muted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fuelDayTextWithWeekday(entry.localDate, locale),
                      style: sheetOptionStyle(context),
                    ),
                    if (entry.note.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        entry.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sheetBodyStyle(
                          context,
                          size: 12.5,
                          color: muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Text(
                fuelWeightText(entry.weightKg, unit, l10n),
                style: sheetFigureStyle(context, size: 17),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: l10n.edit,
                icon: Icon(LucideIcons.pencil, size: 17, color: muted),
                visualDensity: VisualDensity.compact,
                onPressed: onTap,
              ),
              IconButton(
                tooltip: l10n.delete,
                icon: Icon(LucideIcons.trash2, size: 17, color: muted),
                visualDensity: VisualDensity.compact,
                onPressed: () => _confirmDelete(context, entry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WeightEntry entry) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.plus_weight_delete,
      message: l10n.plus_weight_delete_confirm,
      confirmLabel: l10n.delete,
      icon: LucideIcons.trash2,
    );
    if (confirmed != true || !context.mounted) return;
    await context.read<FuelController>().removeWeight(entry.id);
    if (context.mounted) {
      AppSnackbar.success(context, context.l10n.plus_weight_deleted);
    }
  }
}

// ---------------------------------------------------------------------------
// Trend chart
// ---------------------------------------------------------------------------

class _WeightChart extends StatelessWidget {
  const _WeightChart({
    required this.series,
    required this.average,
    required this.unit,
    required this.locale,
  });

  /// (day 'YYYY-MM-DD', kg) spots, ascending, logged days only.
  final List<({String day, double kg})> series;
  final double? average;
  final String unit;
  final String locale;

  @override
  Widget build(BuildContext context) {
    if (series.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final color = context.colors.primary;
    final values = [
      for (final spot in series)
        unit == PlusProfile.weightUnitLb ? kgToLb(spot.kg) : spot.kg,
    ];
    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final pad = ((maxV - minV).abs() * 0.15).clamp(0.4, 4.0);
    final avg = average == null
        ? null
        : (unit == PlusProfile.weightUnitLb ? kgToLb(average!) : average!);
    final n = series.length;
    // X axis = real calendar days so gaps between weigh-ins stay visible.
    final offsets = [
      for (final spot in series) fuelDayDate(spot.day).epochDay,
    ];
    final x0 = offsets.first;
    final span = offsets.last - x0;
    final interval = span <= 1 ? 1 : (span / 5).ceil();
    final dayMs = Duration.millisecondsPerDay;

    String valueLabel(double v) {
      final rounded = (v * 10).round() / 10;
      final s = rounded == rounded.roundToDouble()
          ? rounded.toInt().toString()
          : rounded.toString();
      return '$s ${unit == PlusProfile.weightUnitLb ? l10n.plus_weight_lb : l10n.plus_weight_kg}';
    }

    return LineChart(
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      LineChartData(
        minX: 0,
        maxX: span > 0 ? span.toDouble() : 1,
        minY: (minV - pad).clamp(0, double.infinity),
        maxY: maxV + pad,
        clipData: const FlClipData.all(),
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: span > 0,
              reservedSize: 26,
              interval: interval.toDouble(),
              getTitlesWidget: (value, meta) {
                final offset = value.round();
                if (offset % interval != 0) return const SizedBox.shrink();
                final day = DateTime.fromMillisecondsSinceEpoch(
                  (x0 + offset) * dayMs,
                  isUtc: true,
                );
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    DateFormat.MMMd(locale).format(day),
                    style: sheetLabelStyle(context, size: 10.5),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          getTouchedSpotIndicator: (bar, indexes) => [
            for (final _ in indexes)
              TouchedSpotIndicatorData(
                FlLine(
                  color: color.withValues(alpha: 0.5),
                  strokeWidth: 1,
                ),
                FlDotData(
                  getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                    radius: 5,
                    color: color,
                    strokeWidth: 2,
                    strokeColor: context.colors.surface,
                  ),
                ),
              ),
          ],
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) =>
                context.colors.inverseSurface.withValues(alpha: 0.92),
            tooltipRoundedRadius: 10,
            getTooltipItems: (spots) => [
              for (final spot in spots)
                LineTooltipItem(
                  '${valueLabel(spot.y)}\n'
                  '${fuelDayText(series[spot.spotIndex.toInt()].day, locale)}',
                  TextStyle(
                    color: context.colors.onInverseSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
        extraLinesData: avg == null
            ? null
            : ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: avg,
                    color: context.tokens.muted.withValues(alpha: 0.6),
                    strokeWidth: 1,
                    dashArray: const [4, 4],
                    label: HorizontalLineLabel(
                      show: true,
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.only(bottom: 2, right: 2),
                      style: sheetLabelStyle(context, size: 10.5),
                      labelResolver: (_) =>
                          '${l10n.plus_weight_avg_7d} ${valueLabel(avg)}',
                    ),
                  ),
                ],
              ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < n; i++)
                FlSpot((offsets[i] - x0).toDouble(), values[i]),
            ],
            isCurved: true,
            curveSmoothness: 0.25,
            preventCurveOverShooting: true,
            gradient: LinearGradient(
              colors: [color.withValues(alpha: 0.5), color],
            ),
            barWidth: 3,
            isStrokeCapRound: true,
            isStrokeJoinRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0.22),
                  color.withValues(alpha: 0.01),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Log / edit sheet
// ---------------------------------------------------------------------------

// plus: public so the Goals estimate hint can open the same sheet.
Future<void> openWeightSheet(
  BuildContext context, {
  WeightEntry? editing,
}) async {
  final saved = await showFuelSheet<bool>(
    context,
    _WeightSheet(editing: editing),
  );
  if (saved == true && context.mounted) {
    AppSnackbar.success(context, context.l10n.plus_weight_saved);
  }
}

class _WeightSheet extends StatefulWidget {
  const _WeightSheet({this.editing});

  final WeightEntry? editing;

  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
  late final TextEditingController _value;
  late final TextEditingController _note;
  late DateTime _day;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final fuel = context.read<FuelController>();
    final unit = fuel.weightUnit;
    final entry = widget.editing;
    _value = TextEditingController(
      text: entry == null ? '' : fuelWeightInput(entry.weightKg, unit),
    );
    _note = TextEditingController(text: entry?.note ?? '');
    if (entry == null) {
      _day = AppClock.today();
    } else {
      final day = fuelDayDate(entry.localDate);
      final today = AppClock.today();
      _day = day.isAfter(today) ? today : day;
    }
  }

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final today = AppClock.today();
    final first = DateTime(2000);
    final picked = await showDatePicker(
      context: context,
      initialDate: _day.isAfter(today) ? today : _day,
      firstDate: first,
      lastDate: today,
    );
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final fuel = context.read<FuelController>();
    final unit = fuel.weightUnit;
    final kg = fuelKgFromInput(_value.text, unit);
    if (kg == null) {
      setState(() => _error = context.l10n.plus_weight_invalid);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final entry = widget.editing;
    final localDate = fuelDayKey(_day);
    if (entry == null) {
      await fuel.addWeight(
        weightKg: kg,
        localDate: localDate,
        note: _note.text,
      );
    } else {
      await fuel.updateWeight(
        entry.copyWith(
          localDate: localDate,
          weightKg: kg,
          note: _note.text.trim(),
        ),
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fuel = context.watch<FuelController>();
    final unit = fuel.weightUnit;
    final locale = Localizations.localeOf(context).toString();

    return FuelSheetScaffold(
      title: widget.editing == null ? l10n.plus_weight_add : l10n.edit,
      icon: LucideIcons.scale,
      saveLabel: l10n.save,
      onSave: _save,
      header: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.info, size: 15, color: context.tokens.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.plus_weight_guide,
              style: sheetBodyStyle(
                context,
                size: 12.5,
                color: context.tokens.muted,
              ),
            ),
          ),
        ],
      ),
      children: [
        FuelFieldLabel(
          l10n.plus_weight_value,
          trailing: fuel.hasProfile
              ? SegmentedSelector(
                  labels: [l10n.plus_weight_kg, l10n.plus_weight_lb],
                  index: unit == PlusProfile.weightUnitLb ? 1 : 0,
                  onChanged: (i) => fuel.setWeightUnit(
                    i == 1
                        ? PlusProfile.weightUnitLb
                        : PlusProfile.weightUnitKg,
                  ),
                  expand: false,
                )
              : null,
        ),
        AppTextField(
          controller: _value,
          hint: '0.0 ${fuelUnitLabel(context, unit)}',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: widget.editing == null,
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: sheetBodyStyle(
              context,
              size: 12.5,
              color: context.tokens.danger,
            ),
          ),
        ],
        const SizedBox(height: 16),
        FuelPickField(
          icon: LucideIcons.calendarDays,
          label: l10n.plus_weight_date,
          value: fuelDayText(fuelDayKey(_day), locale),
          onTap: _pickDay,
        ),
        const SizedBox(height: 16),
        FuelFieldLabel(l10n.plus_weight_note),
        AppTextField(
          controller: _note,
          hint: l10n.plus_weight_note,
          maxLines: 2,
        ),
      ],
    );
  }
}
