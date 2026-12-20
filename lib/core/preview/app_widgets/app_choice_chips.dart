import 'package:flutter/material.dart';

/// Options shown as chips; one or several can be picked
/// (written by Flutteryx; edit it in the Flutteryx panel).
class AppChoiceChips extends StatefulWidget {
  const AppChoiceChips({
    super.key,
    required this.options,
    this.initialValues = const [],
    this.multiSelect = false,
    this.spacing = 8,
    this.runSpacing = 8,
    this.fontSize = 13,
    this.borderRadius = 16,
    this.horizontalPadding = 12,
    this.verticalPadding = 8,
    this.selectedColor,
    this.unselectedColor,
    this.selectedTextColor,
    this.textColor,
    this.borderColor,
    this.onChanged,
    this.onSelected,
  });

  final List<String> options;
  final List<String> initialValues;
  final bool multiSelect;
  final double spacing;
  final double runSpacing;
  final double fontSize;
  final double borderRadius;
  final double horizontalPadding;
  final double verticalPadding;
  final Color? selectedColor;
  final Color? unselectedColor;
  final Color? selectedTextColor;
  final Color? textColor;
  final Color? borderColor;

  /// Keeps the picked options in the page (widget state).
  final ValueChanged<List<String>>? onChanged;

  /// Actions to run when the picked options change.
  final Future<void> Function(List<String> values)? onSelected;

  @override
  State<AppChoiceChips> createState() => _AppChoiceChipsState();
}

class _AppChoiceChipsState extends State<AppChoiceChips> {
  late List<String> _picked = [...widget.initialValues];

  void _tap(String option) {
    final next = widget.multiSelect
        ? (_picked.contains(option)
              ? _picked.where((x) => x != option).toList()
              : [..._picked, option])
        : (_picked.contains(option) ? <String>[] : [option]);
    setState(() => _picked = next);
    widget.onChanged?.call(next);
    widget.onSelected?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: widget.spacing,
      runSpacing: widget.runSpacing,
      children: [
        for (final option in widget.options)
          Builder(
            builder: (context) {
              final on = _picked.contains(option);
              return Material(
                color: on
                    ? widget.selectedColor ?? scheme.primary
                    : widget.unselectedColor ?? Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  side: on
                      ? BorderSide.none
                      : BorderSide(color: widget.borderColor ?? Theme.of(context).dividerColor),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _tap(option),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.horizontalPadding,
                      vertical: widget.verticalPadding,
                    ),
                    child: Text(
                      option,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        color: on
                            ? widget.selectedTextColor ?? scheme.onPrimary
                            : widget.textColor ?? scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
