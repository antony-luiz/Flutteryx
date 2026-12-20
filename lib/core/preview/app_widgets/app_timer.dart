import 'dart:async';

import 'package:flutter/material.dart';

/// Starts, stops and resets an [AppTimer] from actions.
class AppTimerController extends ChangeNotifier {
  bool _running = false;
  int _resets = 0;

  bool get isRunning => _running;
  int get resets => _resets;

  void start() {
    if (_running) return;
    _running = true;
    notifyListeners();
  }

  void stop() {
    if (!_running) return;
    _running = false;
    notifyListeners();
  }

  /// Back to the initial time (keeps running if it was).
  void reset() {
    _resets++;
    notifyListeners();
  }
}

/// A count down or count up clock (written by Flutteryx; edit it in the
/// Flutteryx panel). [onEnded] runs when a count down reaches zero.
class AppTimer extends StatefulWidget {
  const AppTimer({
    super.key,
    this.controller,
    this.initialTimeMs = 60000,
    this.countDown = true,
    this.autoStart = true,
    this.showHours = false,
    this.showMinutes = true,
    this.showMilliseconds = false,
    this.fontSize = 28,
    this.fontWeight = FontWeight.w600,
    this.textColor,
    this.onChanged,
    this.onEnded,
  });

  final AppTimerController? controller;

  /// Where the clock starts, in milliseconds.
  final int initialTimeMs;

  /// Counts down to zero; off counts up from the initial time.
  final bool countDown;
  final bool autoStart;
  final bool showHours;
  final bool showMinutes;
  final bool showMilliseconds;
  final double fontSize;
  final FontWeight fontWeight;
  final Color? textColor;

  /// Keeps the time (milliseconds) in the page (widget state).
  final ValueChanged<int>? onChanged;

  /// Actions to run when the count down ends.
  final Future<void> Function()? onEnded;

  /// `01:05` for 65000 ms (hours, minutes and milliseconds are optional).
  static String format(
    int ms, {
    bool hours = false,
    bool minutes = true,
    bool milliseconds = false,
  }) {
    String two(int v) => v.toString().padLeft(2, '0');
    final total = ms < 0 ? 0 : ms;
    final h = total ~/ 3600000;
    final m = hours ? (total ~/ 60000) % 60 : total ~/ 60000;
    final s = minutes || hours ? (total ~/ 1000) % 60 : total ~/ 1000;
    return [if (hours) two(h), if (minutes || hours) two(m), two(s)].join(':') +
        (milliseconds ? '.${two((total % 1000) ~/ 10)}' : '');
  }

  @override
  State<AppTimer> createState() => _AppTimerState();
}

class _AppTimerState extends State<AppTimer> {
  late int _ms = widget.initialTimeMs;
  late final AppTimerController _own = AppTimerController();
  Timer? _ticker;
  int _resets = 0;
  DateTime? _last;

  AppTimerController get _controller => widget.controller ?? _own;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_sync);
    _resets = _controller.resets;
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.start();
      });
    }
  }

  @override
  void didUpdateWidget(AppTimer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own).removeListener(_sync);
      _controller.addListener(_sync);
    }
    if (old.initialTimeMs != widget.initialTimeMs && !_controller.isRunning) {
      _ms = widget.initialTimeMs;
    }
  }

  void _sync() {
    if (_controller.resets != _resets) {
      _resets = _controller.resets;
      _set(widget.initialTimeMs);
    }
    if (_controller.isRunning && _ticker == null) {
      _last = DateTime.now();
      _ticker = Timer.periodic(
        Duration(milliseconds: widget.showMilliseconds ? 50 : 200),
        (_) => _tick(),
      );
    } else if (!_controller.isRunning) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  String _text(int ms) => AppTimer.format(
    ms,
    hours: widget.showHours,
    minutes: widget.showMinutes,
    milliseconds: widget.showMilliseconds,
  );

  void _set(int ms) {
    if (!mounted) return;
    // The page is told only when what is shown changes (once a second
    // without hundredths), not on every tick.
    final shown = _text(ms) != _text(_ms) || ms == 0;
    setState(() => _ms = ms);
    if (shown) widget.onChanged?.call(ms);
  }

  void _tick() {
    final now = DateTime.now();
    final passed = now.difference(_last ?? now).inMilliseconds;
    _last = now;
    if (!widget.countDown) return _set(_ms + passed);
    final left = _ms - passed;
    if (left > 0) return _set(left);
    _set(0);
    _controller.stop();
    widget.onEnded?.call();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller.removeListener(_sync);
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    _text(_ms),
    style: TextStyle(
      fontSize: widget.fontSize,
      fontWeight: widget.fontWeight,
      color: widget.textColor,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}
