import 'package:flutter/material.dart';

/// Moves an [AppTabBar] from actions: to a position, to the next or the
/// previous tab.
class AppTabBarController {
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

/// Tabs with one content per tab (written by Flutteryx; edit it in the
/// Flutteryx panel). [tabs] are the titles, [children] the contents.
class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    required this.tabs,
    required this.children,
    this.controller,
    this.initialIndex = 0,
    this.height,
    this.scrollable = false,
    this.fontSize = 14,
    this.indicatorWeight = 2,
    this.labelColor,
    this.unselectedLabelColor,
    this.indicatorColor,
    this.backgroundColor,
    this.onChanged,
    this.onTabSelected,
  });

  final List<String> tabs;
  final List<Widget> children;

  /// Lets actions open another tab.
  final AppTabBarController? controller;
  final int initialIndex;

  /// Height of the content; without it the content fills the space left
  /// (or takes its own height where there is no limit).
  final double? height;

  /// Tabs that scroll sideways when they don't fit.
  final bool scrollable;
  final double fontSize;
  final double indicatorWeight;
  final Color? labelColor;
  final Color? unselectedLabelColor;
  final Color? indicatorColor;
  final Color? backgroundColor;

  /// Keeps the open tab in the page (widget state).
  final ValueChanged<int>? onChanged;

  /// Actions to run when another tab opens.
  final Future<void> Function(int index)? onTabSelected;

  @override
  State<AppTabBar> createState() => _AppTabBarState();
}

class _AppTabBarState extends State<AppTabBar> with TickerProviderStateMixin {
  late TabController _controller;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _controller = _newController();
    _index = _controller.index;
    _attach();
  }

  void _attach() {
    final c = widget.controller;
    if (c == null) return;
    c._current = () => _index;
    c._count = () => _count;
    c._go = (i) => _controller.animateTo(i);
  }

  void _detach(AppTabBarController? c) {
    c?._go = null;
    c?._current = null;
    c?._count = null;
  }

  int get _count => widget.tabs.length;

  TabController _newController() {
    final last = _count < 1 ? 0 : _count - 1;
    return TabController(
      length: _count,
      vsync: this,
      initialIndex: widget.initialIndex.clamp(0, last),
    )..addListener(_changed);
  }

  void _changed() {
    if (_controller.index == _index) return;
    setState(() => _index = _controller.index);
    widget.onChanged?.call(_index);
    widget.onTabSelected?.call(_index);
  }

  @override
  void didUpdateWidget(AppTabBar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _detach(old.controller);
      _attach();
    }
    if (old.tabs.length != _count) {
      _controller.dispose();
      _controller = _newController();
      _index = _controller.index;
    }
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _controller.dispose();
    super.dispose();
  }

  Widget _content(int i) => i < widget.children.length ? widget.children[i] : const SizedBox();

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox();
    final bar = Material(
      color: widget.backgroundColor ?? Colors.transparent,
      child: TabBar(
        controller: _controller,
        isScrollable: widget.scrollable,
        labelColor: widget.labelColor,
        unselectedLabelColor: widget.unselectedLabelColor,
        indicatorColor: widget.indicatorColor,
        indicatorWeight: widget.indicatorWeight,
        labelStyle: TextStyle(fontSize: widget.fontSize, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontSize: widget.fontSize),
        tabs: [for (final t in widget.tabs) Tab(text: t)],
      ),
    );
    final view = TabBarView(
      controller: _controller,
      children: [for (var i = 0; i < _count; i++) _content(i)],
    );
    return LayoutBuilder(
      builder: (context, box) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar,
          if (widget.height != null)
            SizedBox(height: widget.height, child: view)
          else if (box.hasBoundedHeight)
            Expanded(child: view)
          else
            // No height limit (inside a scrolling column): only the open tab.
            _content(_index),
        ],
      ),
    );
  }
}
