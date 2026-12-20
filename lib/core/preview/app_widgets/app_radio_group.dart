import 'package:flutter/material.dart';

/// Options where only one can be picked (written by Flutteryx; edit it in
/// the Flutteryx panel).
class AppRadioGroup extends StatefulWidget {
  const AppRadioGroup({
    super.key,
    required this.options,
    this.initialValue,
    this.horizontal = false,
    this.spacing = 8,
    this.radioSize = 20,
    this.fontSize = 14,
    this.activeColor,
    this.inactiveColor,
    this.textColor,
    this.onChanged,
    this.onSelected,
  });

  final List<String> options;
  final String? initialValue;

  /// Options side by side instead of one under the other.
  final bool horizontal;
  final double spacing;
  final double radioSize;
  final double fontSize;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? textColor;

  /// Keeps the picked option in the page (widget state).
  final ValueChanged<String?>? onChanged;

  /// Actions to run when an option is picked.
  final Future<void> Function(String value)? onSelected;

  @override
  State<AppRadioGroup> createState() => _AppRadioGroupState();
}

class _AppRadioGroupState extends State<AppRadioGroup> {
  late String? _value = widget.initialValue;

  @override
  void didUpdateWidget(AppRadioGroup old) {
    super.didUpdateWidget(old);
    if (old.initialValue != widget.initialValue) {
      _value = widget.initialValue;
    }
  }

  Widget _option(String option) {
    final scheme = Theme.of(context).colorScheme;
    final on = option == _value;
    final color = on
        ? widget.activeColor ?? scheme.primary
        : widget.inactiveColor ?? scheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        setState(() => _value = option);
        widget.onChanged?.call(option);
        widget.onSelected?.call(option);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: widget.radioSize,
              height: widget.radioSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 2),
              ),
              child: on
                  ? Container(
                      width: widget.radioSize / 2,
                      height: widget.radioSize / 2,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                option,
                style: TextStyle(
                  fontSize: widget.fontSize,
                  color: widget.textColor ?? scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Wrap(
    direction: widget.horizontal ? Axis.horizontal : Axis.vertical,
    spacing: widget.spacing,
    runSpacing: widget.spacing,
    children: [for (final o in widget.options) _option(o)],
  );
}
