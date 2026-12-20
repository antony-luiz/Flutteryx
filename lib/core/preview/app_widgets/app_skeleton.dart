import 'package:flutter/material.dart';

/// A grey shape with a moving shine, shown where content is still loading
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppSkeleton extends StatefulWidget {
  const AppSkeleton({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = 8,
    this.circle = false,
    this.animate = true,
    this.baseColor,
    this.highlightColor,
  });

  final double? width;
  final double height;
  final double borderRadius;

  /// A circle (avatar) instead of a rounded bar.
  final bool circle;
  final bool animate;
  final Color? baseColor;
  final Color? highlightColor;

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _shine.repeat();
  }

  @override
  void didUpdateWidget(AppSkeleton old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_shine.isAnimating) _shine.repeat();
    if (!widget.animate && _shine.isAnimating) _shine.stop();
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = widget.baseColor ?? scheme.surfaceContainerHighest;
    final high = widget.highlightColor ?? scheme.surface;
    return AnimatedBuilder(
      animation: _shine,
      builder: (context, _) {
        final x = -1.5 + 3 * _shine.value;
        return Container(
          width: widget.circle ? widget.height : widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.circle ? null : BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(x - 1, 0),
              end: Alignment(x + 1, 0),
              colors: [base, high, base],
            ),
          ),
        );
      },
    );
  }
}
