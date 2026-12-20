import 'package:flutter/material.dart';

/// A row of stars to rate something (written by Flutteryx; edit it in the
/// Flutteryx panel). Tapping a star sets the rating and calls [onRated].
class AppRatingBar extends StatefulWidget {
  const AppRatingBar({
    super.key,
    this.initialRating = 3,
    this.itemCount = 5,
    this.itemSize = 32,
    this.spacing = 2,
    this.icon = Icons.star_rounded,
    this.color,
    this.unratedColor,
    this.allowHalf = false,
    this.readOnly = false,
    this.onChanged,
    this.onRated,
  });

  final double initialRating;
  final int itemCount;
  final double itemSize;
  final double spacing;
  final IconData icon;
  final Color? color;
  final Color? unratedColor;

  /// Tapping the left half of a star gives half a point.
  final bool allowHalf;
  final bool readOnly;

  /// Keeps the rating in the page (widget state).
  final ValueChanged<double>? onChanged;

  /// Actions to run when the rating changes.
  final Future<void> Function(double rating)? onRated;

  @override
  State<AppRatingBar> createState() => _AppRatingBarState();
}

class _AppRatingBarState extends State<AppRatingBar> {
  late double _value = widget.initialRating;

  @override
  void didUpdateWidget(AppRatingBar old) {
    super.didUpdateWidget(old);
    if (old.initialRating != widget.initialRating) {
      _value = widget.initialRating;
    }
  }

  void _set(double v) {
    setState(() => _value = v);
    widget.onChanged?.call(v);
    widget.onRated?.call(v);
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.color ?? Colors.amber;
    final off = widget.unratedColor ?? Theme.of(context).disabledColor;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < widget.itemCount; i++)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.spacing / 2),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: widget.readOnly
                  ? null
                  : (d) {
                      final half = widget.allowHalf && d.localPosition.dx < widget.itemSize / 2;
                      _set(i + (half ? 0.5 : 1));
                    },
              child: Stack(
                children: [
                  Icon(widget.icon, size: widget.itemSize, color: off),
                  if (_value > i)
                    ClipRect(
                      clipper: _Part(_value - i >= 1 ? 1 : 0.5),
                      child: Icon(widget.icon, size: widget.itemSize, color: on),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Part extends CustomClipper<Rect> {
  const _Part(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_Part old) => old.fraction != fraction;
}
