import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shrinks a little while pressed and springs back, the touch feel of game
/// and app buttons (written by Flutteryx; edit it in the Flutteryx panel).
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    this.scale = 0.95,
    this.durationMs = 140,
    this.vibrate = false,
    this.disabled = false,
    this.onTap,
  });

  final Widget child;

  /// Size while pressed (0.95 = 95%).
  final double scale;
  final int durationMs;

  /// A light vibration on touch (phones).
  final bool vibrate;

  /// No effect and no tap, shown faded.
  final bool disabled;

  /// Actions to run on tap.
  final Future<void> Function()? onTap;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final on = !widget.disabled;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: on ? (_) => _set(true) : null,
      onTapCancel: on ? () => _set(false) : null,
      onTapUp: on ? (_) => _set(false) : null,
      onTap: on
          ? () {
              if (widget.vibrate) HapticFeedback.lightImpact();
              widget.onTap?.call();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: widget.durationMs),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: on ? 1 : 0.4,
          duration: const Duration(milliseconds: 200),
          child: widget.child,
        ),
      ),
    );
  }
}
