import 'package:flutter/material.dart';
import 'package:streak/app/theme/app_tokens.dart';

// plus: full-width segmented control styled like Today's Week/Month/Year
// switcher; shared by HomePage (heatmap modes) and PlanPage (segments).
class ViewSelector extends StatelessWidget {
  const ViewSelector({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.fraction,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  /// plus: live page position from a SegmentPager; when set the thumb
  /// tracks it directly instead of animating to [index] on its own.
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final count = labels.length;
    // plus: pager-driven fraction positions the thumb continuously.
    final pos = (fraction ?? index.toDouble()).clamp(
      0.0,
      (count - 1).toDouble(),
    );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              alignment: Alignment(
                count <= 1 ? 0 : -1 + 2 * pos / (count - 1),
                0,
              ),
              duration: fraction == null
                  ? const Duration(milliseconds: 380)
                  : Duration.zero,
              curve: Curves.easeOutBack,
              child: FractionallySizedBox(
                widthFactor: 1 / count,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.3),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < count; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 220),
                          style: DefaultTextStyle.of(context).style.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: i == index
                                ? scheme.onPrimary
                                : context.tokens.muted,
                          ),
                          child: Text(labels[i], textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
