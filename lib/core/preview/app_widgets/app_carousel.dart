import 'dart:async';

import 'package:flutter/material.dart';

/// Moves an [AppCarousel] from actions: to a position, to the next or the
/// previous slide.
class AppCarouselController {
  void Function(int index)? _go;
  int Function()? _current;
  int Function()? _count;

  /// Position showing now (0 when the widget isn't on screen).
  int get index => _current?.call() ?? 0;

  void animateTo(int index) {
    final n = _count?.call() ?? 0;
    if (n > 0) _go?.call(index.clamp(0, n - 1));
  }

  void next() => animateTo(index + 1);

  void previous() => animateTo(index - 1);
}

/// Slides the user swipes through, with dots and optional auto play
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppCarousel extends StatefulWidget {
  const AppCarousel({
    super.key,
    required this.children,
    this.controller,
    this.height = 180,
    this.viewportFraction = 1,
    this.itemSpacing = 0,
    this.initialPage = 0,
    this.autoPlay = false,
    this.autoPlayIntervalMs = 3000,
    this.showIndicators = true,
    this.indicatorSize = 8,
    this.indicatorColor,
    this.activeIndicatorColor,
    this.onChanged,
    this.onPageSelected,
  });

  final List<Widget> children;

  /// Lets actions change the slide.
  final AppCarouselController? controller;
  final double height;

  /// Part of the width each slide takes (below 1 shows the neighbours).
  final double viewportFraction;
  final double itemSpacing;
  final int initialPage;
  final bool autoPlay;
  final int autoPlayIntervalMs;
  final bool showIndicators;
  final double indicatorSize;
  final Color? indicatorColor;
  final Color? activeIndicatorColor;

  /// Keeps the current slide in the page (widget state).
  final ValueChanged<int>? onChanged;

  /// Actions to run when the slide changes.
  final Future<void> Function(int index)? onPageSelected;

  @override
  State<AppCarousel> createState() => _AppCarouselState();
}

class _AppCarouselState extends State<AppCarousel> {
  late PageController _controller = _newController();
  late int _page = widget.initialPage;
  Timer? _timer;

  PageController _newController() => PageController(
    initialPage: widget.initialPage,
    viewportFraction: widget.viewportFraction.clamp(0.1, 1.0),
  );

  @override
  void initState() {
    super.initState();
    _attach();
    _schedule();
  }

  @override
  void didUpdateWidget(AppCarousel old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _detach(old.controller);
      _attach();
    }
    if (old.viewportFraction != widget.viewportFraction) {
      _controller.dispose();
      _controller = _newController();
    }
    if (old.autoPlay != widget.autoPlay || old.autoPlayIntervalMs != widget.autoPlayIntervalMs) {
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (!widget.autoPlay || widget.autoPlayIntervalMs <= 0) return;
    _timer = Timer.periodic(Duration(milliseconds: widget.autoPlayIntervalMs), (_) {
      final n = widget.children.length;
      if (n < 2 || !_controller.hasClients) return;
      _controller.animateToPage(
        (_page + 1) % n,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    });
  }

  void _attach() {
    final c = widget.controller;
    if (c == null) return;
    c._current = () => _page;
    c._count = () => widget.children.length;
    c._go = (i) {
      if (!_controller.hasClients) return;
      _controller.animateToPage(
        i,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    };
  }

  void _detach(AppCarouselController? c) {
    c?._go = null;
    c?._current = null;
    c?._count = null;
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = widget.children.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: widget.height,
          child: PageView(
            controller: _controller,
            onPageChanged: (i) {
              setState(() => _page = i);
              widget.onChanged?.call(i);
              widget.onPageSelected?.call(i);
            },
            children: [
              for (final c in widget.children)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.itemSpacing / 2),
                  child: c,
                ),
            ],
          ),
        ),
        if (widget.showIndicators && n > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < n; i++)
                  Container(
                    width: widget.indicatorSize,
                    height: widget.indicatorSize,
                    margin: EdgeInsets.symmetric(horizontal: widget.indicatorSize / 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _page.clamp(0, n - 1)
                          ? widget.activeIndicatorColor ?? scheme.primary
                          : widget.indicatorColor ?? scheme.outlineVariant,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
