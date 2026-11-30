import 'package:flutter/material.dart';

// plus: shared swipeable segment pager — a PageView synced with a tab's
// segmented control. Swiping the content switches segments, the control's
// thumb tracks the finger through [fraction], and tapping a segment animates
// (or jumps instantly under reduce-motion) to it. Inner horizontal scrollers
// keep their own gestures: a nested horizontal ListView wins the drag arena
// over the pager, so charts, week strips and chip rows still scroll.
class SegmentPager extends StatefulWidget {
  const SegmentPager({
    super.key,
    required this.children,
    required this.headerBuilder,
    this.initialIndex = 0,
  });

  /// One page per segment, in selector order.
  final List<Widget> children;

  /// Builds the header above the pages (title + segmented control).
  /// [index] is the rounded page, [fraction] the continuous page position
  /// for thumb tracking, and [onSelect] switches pages.
  final Widget Function(
    BuildContext context,
    int index,
    double fraction,
    ValueChanged<int> onSelect,
  ) headerBuilder;

  final int initialIndex;

  @override
  State<SegmentPager> createState() => _SegmentPagerState();
}

class _SegmentPagerState extends State<SegmentPager> {
  late final PageController _controller;
  late int _index;
  late double _fraction;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.children.length - 1);
    _fraction = _index.toDouble();
    _controller = PageController(initialPage: _index);
    _controller.addListener(_sync);
  }

  int get _count => widget.children.length;

  void _sync() {
    if (!_controller.hasClients) return;
    final page = (_controller.page ?? _index.toDouble())
        .clamp(0.0, (_count - 1).toDouble());
    final index = page.round().clamp(0, _count - 1);
    if (index == _index && (page - _fraction).abs() < 0.0005) return;
    setState(() {
      _index = index;
      _fraction = page;
    });
  }

  void _select(int i) {
    if (i < 0 || i >= _count) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(i);
    } else {
      _controller.animateToPage(
        i,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didUpdateWidget(SegmentPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.children.length == oldWidget.children.length) return;
    final last = widget.children.length - 1;
    if (_index > last && _controller.hasClients) {
      _index = last;
      _fraction = last.toDouble();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_controller.hasClients) _controller.jumpToPage(last);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        widget.headerBuilder(context, _index, _fraction, _select),
        Expanded(
          child: PageView(
            controller: _controller,
            children: [
              for (final child in widget.children)
                _KeepAlivePage(child: child),
            ],
          ),
        ),
      ],
    );
  }
}

// Keeps each segment's state (scroll offset, draft text) alive like the
// IndexedStack these pages replace, so swiping back does not reset a form.
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
