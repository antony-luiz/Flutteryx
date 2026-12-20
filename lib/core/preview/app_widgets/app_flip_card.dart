import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A card with a front and a back that turns over when tapped
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppFlipCard extends StatefulWidget {
  const AppFlipCard({
    super.key,
    required this.front,
    required this.back,
    this.horizontal = true,
    this.flipOnTap = true,
    this.showBack = false,
    this.durationMs = 400,
    this.onChanged,
    this.onFlipped,
  });

  final Widget front;
  final Widget back;

  /// Turns sideways; off turns top to bottom.
  final bool horizontal;
  final bool flipOnTap;

  /// Starts with the back showing.
  final bool showBack;
  final int durationMs;

  /// Keeps "back is showing" in the page (widget state).
  final ValueChanged<bool>? onChanged;

  /// Actions to run when the card turns.
  final Future<void> Function(bool showingBack)? onFlipped;

  @override
  State<AppFlipCard> createState() => _AppFlipCardState();
}

class _AppFlipCardState extends State<AppFlipCard> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.durationMs),
    value: widget.showBack ? 1 : 0,
  );

  @override
  void didUpdateWidget(AppFlipCard old) {
    super.didUpdateWidget(old);
    _turn.duration = Duration(milliseconds: widget.durationMs);
    if (old.showBack != widget.showBack) {
      _turn.value = widget.showBack ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  void _flip() {
    final toBack = _turn.value < 0.5;
    toBack ? _turn.forward() : _turn.reverse();
    widget.onChanged?.call(toBack);
    widget.onFlipped?.call(toBack);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.flipOnTap ? _flip : null,
    child: AnimatedBuilder(
      animation: _turn,
      builder: (context, _) {
        final back = _turn.value >= 0.5;
        final angle = (back ? _turn.value - 1 : _turn.value) * math.pi;
        final m = Matrix4.identity()..setEntry(3, 2, 0.001);
        widget.horizontal ? m.rotateY(angle) : m.rotateX(angle);
        return Transform(
          alignment: Alignment.center,
          transform: m,
          child: back ? widget.back : widget.front,
        );
      },
    ),
  );
}
