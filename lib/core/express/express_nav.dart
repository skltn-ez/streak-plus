import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:streak/app/theme/app_tokens.dart';
import 'package:streak/core/express/express_motion.dart';
import 'package:streak/core/express/express_type.dart';
import 'package:streak/core/express/express_shapes.dart';

class ExpressNavItem {
  const ExpressNavItem({
    required this.icon,
    required this.label,
    this.iconOnly = false,
  });

  final IconData icon;
  final String label;
  final bool iconOnly;
}

class ExpressNavBar extends StatefulWidget {
  const ExpressNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
    this.onPreviewStart,
    this.onPreview,
    this.onPreviewEnd,
    this.onPreviewCancel,
  });

  final List<ExpressNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  /// plus: slide-to-preview callbacks — same contract as ClassicNavBar.
  final VoidCallback? onPreviewStart;
  final ValueChanged<int>? onPreview;
  final VoidCallback? onPreviewEnd;
  final VoidCallback? onPreviewCancel;

  @override
  State<ExpressNavBar> createState() => _ExpressNavBarState();
}

class _ExpressNavBarState extends State<ExpressNavBar> {
  // plus: slide-to-preview state. During a drag every pill is icon-only
  // (51px), so the finger position maps to a fractional tab index that
  // drives a continuous highlight across the pills.
  static const _pad = 7.0;
  static const _iconPill = 51.0;
  static const _escape = 48.0;

  bool _previewing = false;
  int _previewStart = 0;
  int _lastPreview = -1;
  bool _offBar = false;
  double _fraction = 0;

  bool get _previewEnabled => widget.onPreview != null;

  @override
  void didUpdateWidget(ExpressNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_previewing) _fraction = widget.index.toDouble();
  }

  void _beginPreview() {
    if (!_previewEnabled || _previewing) return;
    _previewing = true;
    _previewStart = widget.index;
    _lastPreview = widget.index;
    _offBar = false;
    _fraction = widget.index.toDouble();
    widget.onPreviewStart?.call();
  }

  void _previewAt(Offset local) {
    if (!_previewing) return;
    _fraction = ((local.dx - _pad) / _iconPill)
        .clamp(0.0, widget.items.length - 1.0);
    final target = _fraction.round();
    if (target != _lastPreview) {
      _lastPreview = target;
      HapticFeedback.selectionClick();
      widget.onPreview?.call(target);
    }
    setState(() {});
  }

  void _trackEscape(Offset local) {
    _offBar = local.dy < -_escape;
  }

  void _endPreview() {
    if (!_previewing) return;
    _previewing = false;
    final cancelled = _offBar;
    _offBar = false;
    _lastPreview = -1;
    _fraction = (cancelled ? _previewStart : _fraction.round()).toDouble();
    setState(() {});
    if (cancelled) {
      widget.onPreviewCancel?.call();
    } else {
      widget.onPreviewEnd?.call();
    }
  }

  void _hDragStart(DragStartDetails details) {
    _beginPreview();
    _previewAt(details.localPosition);
  }

  void _hDragUpdate(DragUpdateDetails details) {
    _trackEscape(details.localPosition);
    _previewAt(details.localPosition);
  }

  void _hDragEnd(DragEndDetails _) => _endPreview();
  void _hDragCancel() => _endPreview();

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        HorizontalDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
          HorizontalDragGestureRecognizer.new,
          (drag) => drag
            ..onStart = _hDragStart
            ..onUpdate = _hDragUpdate
            ..onEnd = _hDragEnd
            ..onCancel = _hDragCancel,
        ),
      },
      child: Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          scheme.primary.withValues(alpha: dark ? 0.22 : 0.16),
          dark ? scheme.surface : Colors.white,
        ),
        borderRadius: BorderRadius.circular(34),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.42 : 0.14),
            blurRadius: 26,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          // plus: labels collapse during a preview so every pill is the
          // same 51px slot and the finger maps cleanly to a tab index.
          final labeled = !_previewing &&
              widget.index >= 0 &&
              widget.index < widget.items.length &&
              !widget.items[widget.index].iconOnly &&
              _widthWithLabel(context, widget.items[widget.index].label) <=
                  box.maxWidth;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.items.length; i++)
                _NavPill(
                  item: widget.items[i],
                  selected: i == widget.index,
                  labeled: labeled,
                  near: _previewing
                      ? (1 - (_fraction - i).abs()).clamp(0.0, 1.0)
                      : (i == widget.index ? 1.0 : 0.0),
                  instant: _previewing,
                  onTap: () => widget.onSelect(i),
                ),
            ],
          );
        },
      ),
      ),
    );
  }

  double _widthWithLabel(BuildContext context, String label) {
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: ExpressType.headline.at(14, weight: 800),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final shown = text.width.clamp(0.0, 92.0);
    return widget.items.length * 51 + 6 + 9 + shown;
  }
}

class _NavPill extends StatelessWidget {
  const _NavPill({
    required this.item,
    required this.selected,
    required this.labeled,
    required this.near,
    required this.instant,
    required this.onTap,
  });

  final ExpressNavItem item;
  final bool selected;
  final bool labeled;

  /// plus: 0..1 highlight driven by the drag finger position while
  /// previewing; equals selected?1:0 otherwise.
  final double near;

  /// plus: zero-duration transitions while a preview drag is in flight.
  final bool instant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final tint = Color.lerp(scheme.onSurface, scheme.onPrimary, near)!;
    final duration = instant ? Duration.zero : Express.normal;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          onTap();
        },
        child: AnimatedContainer(
          duration: duration,
          curve: Express.bouncy,
          height: 48,
          padding: EdgeInsets.symmetric(horizontal: selected && labeled ? 18 : 15),
          decoration: BoxDecoration(
            color: Color.lerp(Colors.transparent, scheme.primary, near),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: lerpDouble(1, 1.06, near)!,
                duration: duration,
                curve: Express.bouncy,
                child: Icon(item.icon, size: 21, color: tint),
              ),
              ClipRect(
                child: AnimatedSize(
                  duration: duration,
                  curve: Express.emphasized,
                  child: selected && labeled
                      ? Padding(
                          padding: const EdgeInsets.only(left: 9),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 92),
                            child: Text(
                              item.label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: ExpressType.headline.at(
                                14,
                                weight: 800,
                                color: tint,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ExpressNavRail extends StatelessWidget {
  const ExpressNavRail({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
    required this.brand,
    this.compact = false,
  });

  static const width = 224.0;

  final List<ExpressNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;
  final Widget brand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: compact ? 80 : width,
      child: SafeArea(
        right: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(compact ? 12 : 16, 24, compact ? 12 : 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              brand,
              const SizedBox(height: 28),
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _RailPill(
                    item: items[i],
                    selected: i == index,
                    compact: compact,
                    onTap: () => onSelect(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailPill extends StatefulWidget {
  const _RailPill({
    required this.item,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final ExpressNavItem item;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_RailPill> createState() => _RailPillState();
}

class _RailPillState extends State<_RailPill> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    final scheme = context.colors;
    final tint = selected ? scheme.onPrimary : context.tokens.muted;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          widget.onTap();
        },
        child: AnimatedContainer(
          duration: Express.normal,
          curve: Express.bouncy,
          padding: EdgeInsets.all(widget.compact ? 8 : 12),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary
                : scheme.primary.withValues(alpha: _hover ? 0.16 : 0.06),
            borderRadius: BorderRadius.circular(selected ? 24 : 14),
          ),
          child: Tooltip(
            message: widget.compact ? item.label : '',
            child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: Express.normal,
                curve: Express.bouncy,
                width: 30,
                height: 30,
                decoration: ShapeDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : Colors.transparent,
                  shape: ExpressBorder(
                    shape: selected
                        ? ExpressShape.cookie
                        : ExpressShape.squircle,
                  ),
                ),
                child: Icon(item.icon, size: 17, color: tint),
              ),
              if (!widget.compact) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ExpressType.headline.at(14, weight: 800, color: tint),
                  ),
                ),
              ],
            ],
          ),
          ),
        ),
        ),
      ),
    );
  }
}
