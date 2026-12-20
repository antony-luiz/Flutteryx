import 'package:flutter/material.dart';

/// A number with − and + buttons (written by Flutteryx; edit it in the
/// Flutteryx panel).
class AppCountController extends StatefulWidget {
  const AppCountController({
    super.key,
    this.initialValue = 0,
    this.min = 0,
    this.max = 99,
    this.step = 1,
    this.width = 140,
    this.height = 44,
    this.iconSize = 22,
    this.fontSize = 18,
    this.iconColor,
    this.disabledColor,
    this.textColor,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1,
    this.borderRadius = 8,
    this.onChanged,
    this.onCountChanged,
  });

  final int initialValue;
  final int min;
  final int max;
  final int step;
  final double width;
  final double height;
  final double iconSize;
  final double fontSize;
  final Color? iconColor;
  final Color? disabledColor;
  final Color? textColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final double borderRadius;

  /// Keeps the number in the page (widget state).
  final ValueChanged<int>? onChanged;

  /// Actions to run when the number changes.
  final Future<void> Function(int count)? onCountChanged;

  @override
  State<AppCountController> createState() => _AppCountControllerState();
}

class _AppCountControllerState extends State<AppCountController> {
  late int _value = widget.initialValue.clamp(widget.min, widget.max);

  @override
  void didUpdateWidget(AppCountController old) {
    super.didUpdateWidget(old);
    if (old.initialValue != widget.initialValue) {
      _value = widget.initialValue.clamp(widget.min, widget.max);
    }
  }

  void _add(int by) {
    final v = (_value + by).clamp(widget.min, widget.max);
    if (v == _value) return;
    setState(() => _value = v);
    widget.onChanged?.call(v);
    widget.onCountChanged?.call(v);
  }

  Widget _button(IconData icon, int by, bool enabled) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: enabled ? () => _add(by) : null,
      child: SizedBox(
        width: widget.height,
        height: widget.height,
        child: Icon(
          icon,
          size: widget.iconSize,
          color: enabled
              ? widget.iconColor ?? theme.colorScheme.primary
              : widget.disabledColor ?? theme.disabledColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = widget.borderColor ?? theme.dividerColor;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Material(
        color: widget.backgroundColor ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          side: widget.borderWidth <= 0
              ? BorderSide.none
              : BorderSide(color: border, width: widget.borderWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            _button(Icons.remove_rounded, -widget.step, _value > widget.min),
            Expanded(
              child: Text(
                '$_value',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: widget.fontSize,
                  fontWeight: FontWeight.w600,
                  color: widget.textColor ?? theme.colorScheme.onSurface,
                ),
              ),
            ),
            _button(Icons.add_rounded, widget.step, _value < widget.max),
          ],
        ),
      ),
    );
  }
}
